#!/usr/bin/env bash
# Read-only release guard for the android-kit apps and the other kits.
#
# It reads GitHub data only: the newest main commit, the latest release (or a
# selected release tag), its APK asset, and the main CI checks. It never builds
# anything and never writes to the repository.
#
# App mode checks:
#   - the release body names the built commit and the release tag targets it;
#   - the built commit is the newest commit on main;
#   - the release has an APK and the body has a non-empty asset name;
#   - the body size and SHA-256 match the attached APK asset;
#   - the main CI checks are not red.
#
# Kit mode checks:
#   - the release tag (for example v0.1.0) still targets the kit-check pin;
#   - the pin is in main history;
#   - the main CI checks are not red.
#
# Environment (or flags):
#   GUARD_MODE             app (default) or kit
#   GUARD_REPO             owner/name (required)
#   GUARD_TAG              optional release tag to check instead of newest
#   GUARD_EXPECTED_COMMIT  kit-check pin commit (kit mode, required)
#
# Requires GH_TOKEN, gh and jq.
set -euo pipefail

MODE="${GUARD_MODE:-app}"
REPO="${GUARD_REPO:-}"
TAG="${GUARD_TAG:-}"
EXPECTED="${GUARD_EXPECTED_COMMIT:-}"

usage() {
    cat <<'EOF'
usage: release-sync.sh --repo OWNER/NAME [--mode app|kit]
                       [--release-tag TAG] [--expected-commit SHA]
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --mode) MODE="${2:?--mode needs a value}"; shift 2 ;;
        --repo) REPO="${2:?--repo needs a value}"; shift 2 ;;
        --release-tag|--tag) TAG="${2:?--release-tag needs a value}"; shift 2 ;;
        --expected-commit) EXPECTED="${2:?--expected-commit needs a value}"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "release-sync: unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

problems=()
add_problem() { problems+=("$1"); }
die() { echo "::error::release-sync: $*" >&2; exit 2; }

[ -n "$REPO" ] || die "--repo OWNER/NAME is required"
[[ "$REPO" == */* ]] || die "--repo must be OWNER/NAME, got: $REPO"
[ "$MODE" = app ] || [ "$MODE" = kit ] || die "--mode must be app or kit"
command -v gh >/dev/null 2>&1 || die "gh is required"
command -v jq >/dev/null 2>&1 || die "jq is required"

OWNER="${REPO%%/*}"
NAME="${REPO#*/}"

compare_status() {
    local base=$1 tip=$2 out
    if [ "$base" = "$tip" ]; then
        echo identical
        return 0
    fi
    if ! out="$(gh api "repos/$REPO/compare/$base...$tip" --jq '.status' 2>/dev/null)"; then
        echo missing
        return 0
    fi
    printf '%s\n' "$out"
}

tag_target() {
    local tag=$1 encoded ref type sha
    encoded="$(jq -rn --arg t "$tag" '$t|@uri')"
    ref="$(gh api "repos/$REPO/git/ref/tags/$encoded" 2>/dev/null)" || return 1
    type="$(jq -r '.object.type // empty' <<<"$ref")"
    sha="$(jq -r '.object.sha // empty' <<<"$ref")"
    if [ "$type" = tag ]; then
        sha="$(gh api "repos/$REPO/git/tags/$sha" --jq '.object.sha' 2>/dev/null)" || return 1
    fi
    [ -n "$sha" ] || return 1
    printf '%s\n' "$sha"
}

# Read the newest main commit.
head_json="$(gh api "repos/$REPO/commits/main")" || die "cannot read main commit of $REPO"
HEAD_SHA="$(jq -r '.sha // empty' <<<"$head_json")"
[[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]] || die "main commit SHA missing for $REPO"

# Read the release (newest published release, or the selected tag).
if [ -n "$TAG" ]; then
    release_query='query($owner:String!,$name:String!,$tag:String!){ repository(owner:$owner,name:$name){ release(tagName:$tag){ tagName description isDraft isPrerelease createdAt publishedAt tag{target{oid}} releaseAssets(first:20){nodes{name size digest}} } } }'
    release_raw="$(gh api graphql -f query="$release_query" -f owner="$OWNER" -f name="$NAME" -f tag="$TAG")" ||
        die "cannot read release $TAG of $REPO"
    RELEASE="$(jq -c '.data.repository.release // empty' <<<"$release_raw")"
    [ -n "$RELEASE" ] || die "release with tag $TAG was not found in $REPO"
else
    release_query='query($owner:String!,$name:String!){ repository(owner:$owner,name:$name){ releases(first:10, orderBy:{field:CREATED_AT,direction:DESC}){ nodes{ tagName description isDraft isPrerelease createdAt publishedAt tag{target{oid}} releaseAssets(first:20){nodes{name size digest}} } } } }'
    release_raw="$(gh api graphql -f query="$release_query" -f owner="$OWNER" -f name="$NAME")" ||
        die "cannot read releases of $REPO"
    RELEASE="$(jq -c '[.data.repository.releases.nodes[]? | select(.isDraft | not)][0] // empty' <<<"$release_raw")"
    [ -n "$RELEASE" ] || die "no published release was found in $REPO"
fi

TAG_NAME="$(jq -r '.tagName // empty' <<<"$RELEASE")"
[ -n "$TAG_NAME" ] || die "release tag name is empty in $REPO"
BODY="$(jq -r '.description // ""' <<<"$RELEASE" | tr -d '\r')"

if ! TAG_TARGET="$(tag_target "$TAG_NAME")"; then
    add_problem "cannot resolve the commit for release tag $TAG_NAME"
    TAG_TARGET="${TAG_TARGET:-unknown}"
fi

# Main CI: ignore this guard's own check run when it reads the commit checks.
main_ci_ok() {
    local query raw ctxs count failed line
    query='query($owner:String!,$name:String!,$expression:String!){ repository(owner:$owner,name:$name){ object(expression:$expression){ ... on Commit { statusCheckRollup { state contexts(first:100){ nodes { ... on CheckRun { name conclusion status } ... on StatusContext { context state } } } } } } } }'
    if ! raw="$(gh api graphql -f query="$query" -f owner="$OWNER" -f name="$NAME" -f expression="$HEAD_SHA")"; then
        add_problem "cannot read main CI status for $REPO@$HEAD_SHA"
        return 0
    fi
    ctxs="$(jq -c '[.data.repository.object.statusCheckRollup.contexts.nodes[]? | select(((.name // .context // "") | test("release-sync"; "i")) | not)]' <<<"$raw")"
    count="$(jq 'length' <<<"$ctxs")"
    if [ "$count" -eq 0 ]; then
        add_problem "main CI has no checks on $HEAD_SHA"
        return 0
    fi
    failed="$(jq -r '.[] | . as $c | select(
        ((["FAILURE","CANCELLED","TIMED_OUT","ACTION_REQUIRED","STARTUP_FAILURE","STALE"] | index($c.conclusion // "")) != null) or
        ((["FAILURE","ERROR"] | index($c.state // "")) != null)
      ) | "\($c.name // $c.context)=\($c.conclusion // $c.state)"' <<<"$ctxs")"
    if [ -n "$failed" ]; then
        while IFS= read -r line; do
            [ -n "$line" ] && add_problem "main CI is red on $HEAD_SHA: $line"
        done <<<"$failed"
    fi
    return 0
}

SUMMARY=""
if [ "$MODE" = kit ]; then
    [[ "$EXPECTED" =~ ^[0-9a-f]{40}$ ]] || die "kit mode needs --expected-commit with a 40-character lowercase SHA"
    if [ "$TAG_TARGET" != "$EXPECTED" ]; then
        add_problem "release tag $TAG_NAME targets $TAG_TARGET, but kit-check pins $EXPECTED"
    fi
    pinned_status="$(compare_status "$EXPECTED" "$HEAD_SHA")"
    case "$pinned_status" in
        identical|ahead) ;;
        *) add_problem "kit-check pin $EXPECTED is not in main history (compare status: $pinned_status; newest main is $HEAD_SHA)" ;;
    esac
    main_ci_ok
    SUMMARY="repo=$REPO mode=kit newest_main=$HEAD_SHA tag=$TAG_NAME tag_target=$TAG_TARGET kit_check_pin=$EXPECTED compare=$pinned_status"
else
    BUILT_COMMIT=""
    re_built='Built from commit: `([0-9a-fA-F]{40})`'
    if [[ "$BODY" =~ $re_built ]]; then
        BUILT_COMMIT="${BASH_REMATCH[1],,}"
    fi
    BODY_ASSET=""
    re_asset='- Asset: `([^`]*)`'
    if [[ "$BODY" =~ $re_asset ]]; then
        BODY_ASSET="${BASH_REMATCH[1]}"
    fi
    BODY_SIZE=""
    re_size='- Size: ([0-9]+) bytes'
    if [[ "$BODY" =~ $re_size ]]; then
        BODY_SIZE="${BASH_REMATCH[1]}"
    fi
    BODY_SHA=""
    re_sha='- SHA-256: `([0-9a-fA-F]{64})`'
    if [[ "$BODY" =~ $re_sha ]]; then
        BODY_SHA="${BASH_REMATCH[1],,}"
    fi

    if [ -z "$BUILT_COMMIT" ]; then
        add_problem "release $TAG_NAME body does not name the built commit"
    elif [ "$BUILT_COMMIT" != "$HEAD_SHA" ]; then
        built_status="$(compare_status "$BUILT_COMMIT" "$HEAD_SHA")"
        add_problem "release $TAG_NAME was built from commit $BUILT_COMMIT, but newest main is $HEAD_SHA (compare status: $built_status)"
    fi
    if [ "$TAG_TARGET" != "$HEAD_SHA" ]; then
        add_problem "release tag $TAG_NAME targets commit $TAG_TARGET, but newest main is $HEAD_SHA"
    fi
    if [ -n "$BUILT_COMMIT" ] && [ "$TAG_TARGET" != "$BUILT_COMMIT" ]; then
        add_problem "release tag $TAG_NAME targets commit $TAG_TARGET, but the body names built commit $BUILT_COMMIT"
    fi
    if [ -z "$BODY_ASSET" ]; then
        add_problem "release $TAG_NAME body has an empty or missing Asset line"
    fi
    if [ -z "$BODY_SIZE" ]; then
        add_problem "release $TAG_NAME body has no Size line"
    fi
    if [ -z "$BODY_SHA" ]; then
        add_problem "release $TAG_NAME body has no SHA-256 line"
    fi

    mapfile -t APK_NAMES < <(jq -r '.releaseAssets.nodes[]? | select((.name // "") | endswith(".apk")) | .name' <<<"$RELEASE")
    APK_ASSET=""
    ASSET_NAME=""
    ASSET_SIZE=""
    ASSET_DIGEST=""
    if [ "${#APK_NAMES[@]}" -eq 0 ]; then
        add_problem "release $TAG_NAME has no APK asset"
    elif [ -n "$BODY_ASSET" ]; then
        APK_ASSET="$(jq -c --arg n "$BODY_ASSET" '[.releaseAssets.nodes[]? | select(.name == $n and (.name | endswith(".apk")))] | .[0] // empty' <<<"$RELEASE")"
        if [ -z "$APK_ASSET" ]; then
            add_problem "release body names asset \`$BODY_ASSET\`, but that APK is not attached to release $TAG_NAME"
        fi
    elif [ "${#APK_NAMES[@]}" -eq 1 ]; then
        APK_ASSET="$(jq -c --arg n "${APK_NAMES[0]}" '.releaseAssets.nodes[]? | select(.name == $n)' <<<"$RELEASE")"
    else
        add_problem "release $TAG_NAME body has no asset name and the release has ${#APK_NAMES[@]} APK assets"
    fi

    if [ -n "$APK_ASSET" ]; then
        ASSET_NAME="$(jq -r '.name // empty' <<<"$APK_ASSET")"
        ASSET_SIZE="$(jq -r '.size // empty' <<<"$APK_ASSET")"
        ASSET_DIGEST="$(jq -r '.digest // empty' <<<"$APK_ASSET")"
        if [ -n "$BODY_SIZE" ] && [ "$ASSET_SIZE" != "$BODY_SIZE" ]; then
            add_problem "release body size $BODY_SIZE bytes does not match asset $ASSET_NAME size $ASSET_SIZE bytes"
        fi
        actual_sha=""
        if [[ "$ASSET_DIGEST" =~ ^sha256:([0-9a-f]{64})$ ]]; then
            actual_sha="${BASH_REMATCH[1]}"
        else
            add_problem "asset $ASSET_NAME has no sha256 digest (got: ${ASSET_DIGEST:-none})"
        fi
        if [ -n "$BODY_SHA" ] && [ -n "$actual_sha" ] && [ "$actual_sha" != "$BODY_SHA" ]; then
            add_problem "release body SHA-256 $BODY_SHA does not match asset $ASSET_NAME SHA-256 $actual_sha"
        fi
    fi
    main_ci_ok
    SUMMARY="repo=$REPO mode=app newest_main=$HEAD_SHA release=$TAG_NAME built_commit=${BUILT_COMMIT:-none} tag_target=$TAG_TARGET asset=${ASSET_NAME:-none} size=${ASSET_SIZE:-none} sha256=${ASSET_DIGEST#sha256:}"
fi

if [ "${#problems[@]}" -gt 0 ]; then
    for p in "${problems[@]}"; do
        printf '::error::release-sync: %s\n' "$p" >&2
    done
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        {
            echo "## Release sync guard: FAIL — $REPO"
            echo ""
            for p in "${problems[@]}"; do echo "- $p"; done
        } >> "$GITHUB_STEP_SUMMARY"
    fi
    exit 1
fi

echo "release-sync ok: $SUMMARY"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
        echo "## Release sync guard: PASS — $REPO"
        echo ""
        echo "\`$SUMMARY\`"
    } >> "$GITHUB_STEP_SUMMARY"
fi
