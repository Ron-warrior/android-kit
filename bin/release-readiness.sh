#!/usr/bin/env bash
# Check that an APK is safe to ship as a release.
#
#   release-readiness.sh --apk PATH --gradle-file FILE
#       (--expected-target-sdk N | --min-target-sdk N)
#       (--last-release-tag TAG | --last-version-code N [--last-version-name X] | --first-release)
#       [--expected-cert-sha256 HEX] [--allow-rebuild-current]
#       [--app NAME] [--summary-file PATH] [--github-output PATH]
#
# Checks:
#   1. signing certificate present and the APK verifies (through apk-verify.sh)
#   2. targetSdk in the Gradle file matches --expected-target-sdk and/or is at
#      least --min-target-sdk
#   3. versionCode is higher than the last release's versionCode. With
#      --allow-rebuild-current, an unchanged versionName/versionCode that
#      matches the last release is accepted as a rebuild, not a new release.
#   4. --expected-cert-sha256, when given, must match the APK signer
#
# Prints a short result. Appends a markdown block to --summary-file. Writes
# version_name, version_code, target_sdk, cert_sha256, last_version_code,
# new_release and result to --github-output (default $GITHUB_OUTPUT).
set -euo pipefail

APP=""
APK=""
GRADLE_FILE=""
EXPECTED_TARGET=""
MIN_TARGET=""
EXPECTED_CERT=""
LAST_TAG=""
LAST_CODE=""
LAST_NAME=""
FIRST_RELEASE=0
ALLOW_REBUILD=0
SUMMARY_FILE=""
GITHUB_OUTPUT_FILE="${GITHUB_OUTPUT:-}"

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

usage() {
    sed -n '2,20p' "$0" | sed -E 's/^# ?//'
}

fail() {
    echo "release-readiness: $*" >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        --app) APP=${2:?}; shift 2 ;;
        --apk) APK=${2:?}; shift 2 ;;
        --gradle-file) GRADLE_FILE=${2:?}; shift 2 ;;
        --expected-target-sdk) EXPECTED_TARGET=${2:?}; shift 2 ;;
        --min-target-sdk) MIN_TARGET=${2:?}; shift 2 ;;
        --expected-cert-sha256) EXPECTED_CERT=${2:?}; shift 2 ;;
        --last-release-tag) LAST_TAG=${2:?}; shift 2 ;;
        --last-version-code) LAST_CODE=${2:?}; shift 2 ;;
        --last-version-name) LAST_NAME=${2:?}; shift 2 ;;
        --first-release) FIRST_RELEASE=1; shift ;;
        --allow-rebuild-current) ALLOW_REBUILD=1; shift ;;
        --summary-file) SUMMARY_FILE=${2:?}; shift 2 ;;
        --github-output) GITHUB_OUTPUT_FILE=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

[ -n "$APK" ] || { usage >&2; fail "need --apk PATH"; }
[ -n "$GRADLE_FILE" ] || { usage >&2; fail "need --gradle-file FILE"; }
[ -f "$APK" ] || fail "no such APK: $APK"
[ -f "$GRADLE_FILE" ] || fail "no such Gradle file: $GRADLE_FILE"
case "$EXPECTED_TARGET$MIN_TARGET" in
    '') fail "need --expected-target-sdk N or --min-target-sdk N" ;;
esac

for value in "$EXPECTED_TARGET" "$MIN_TARGET"; do
    if [ -n "$value" ] && ! printf '%s' "$value" | grep -Eq '^[0-9]+$'; then
        fail "target SDK must be a number: $value"
    fi
done
for value in "$LAST_CODE"; do
    if [ -n "$value" ] && ! printf '%s' "$value" | grep -Eq '^[0-9]+$'; then
        fail "--last-version-code must be a number: $value"
    fi
done

if [ "$FIRST_RELEASE" -eq 1 ]; then
    sources=1
else
    sources=0
fi
[ -n "$LAST_TAG" ] && sources=$((sources + 1))
[ -n "$LAST_CODE" ] && sources=$((sources + 1))
[ "$sources" -eq 1 ] || fail "use exactly one of --last-release-tag, --last-version-code or --first-release"

CURRENT_NAME=$(bash "$HERE/version.sh" name "$GRADLE_FILE")
CURRENT_CODE=$(bash "$HERE/version.sh" code "$GRADLE_FILE")
case "$CURRENT_CODE" in
    ''|*[!0-9]*) fail "versionCode is not numeric: $CURRENT_CODE" ;;
esac

TARGET_LINE=$(grep -m1 -E '^[[:space:]]*targetSdk(Version)?[[:space:]]*(=[[:space:]]*)?[0-9]+' "$GRADLE_FILE" || true)
[ -n "$TARGET_LINE" ] || fail "no targetSdk in $GRADLE_FILE"
TARGET_SDK=$(printf '%s\n' "$TARGET_LINE" | grep -oE '[0-9]+' | head -n 1)
[ -n "$TARGET_SDK" ] || fail "could not read targetSdk from $GRADLE_FILE"

if [ -n "$EXPECTED_TARGET" ] && [ "$TARGET_SDK" != "$EXPECTED_TARGET" ]; then
    fail "targetSdk $TARGET_SDK does not match expected $EXPECTED_TARGET"
fi
if [ -n "$MIN_TARGET" ] && [ "$TARGET_SDK" -lt "$MIN_TARGET" ]; then
    fail "targetSdk $TARGET_SDK is below minimum $MIN_TARGET"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

PREV_CODE=""
PREV_NAME=""
PREV_LABEL=""
if [ "$FIRST_RELEASE" -eq 1 ]; then
    PREV_CODE=0
    PREV_LABEL="first release"
elif [ -n "$LAST_TAG" ]; then
    case "$LAST_TAG" in
        -*) fail "invalid --last-release-tag: $LAST_TAG" ;;
        *$'\n'*) fail "invalid --last-release-tag: $LAST_TAG" ;;
    esac
    ABS_GRADLE=$(realpath "$GRADLE_FILE")
    REPO_ROOT=$(git -C "$(dirname "$ABS_GRADLE")" rev-parse --show-toplevel 2>/dev/null || true)
    [ -n "$REPO_ROOT" ] || fail "--last-release-tag needs a git checkout containing $GRADLE_FILE"
    REL_GRADLE=$(realpath --relative-to="$REPO_ROOT" "$ABS_GRADLE")
    git -C "$REPO_ROOT" show "$LAST_TAG:$REL_GRADLE" > "$tmp/previous.gradle" 2>/dev/null \
        || fail "cannot read $REL_GRADLE from release tag $LAST_TAG"
    PREV_NAME=$(bash "$HERE/version.sh" name "$tmp/previous.gradle")
    PREV_CODE=$(bash "$HERE/version.sh" code "$tmp/previous.gradle")
    PREV_LABEL="release $LAST_TAG"
else
    PREV_CODE=$LAST_CODE
    PREV_NAME=$LAST_NAME
    PREV_LABEL="previous release"
fi

NEW_RELEASE=true
RESULT="ready"
if [ "$FIRST_RELEASE" -eq 1 ]; then
    [ "$CURRENT_CODE" -gt 0 ] || fail "versionCode must be greater than 0 for a first release"
elif [ "$CURRENT_CODE" -gt "$PREV_CODE" ]; then
    NEW_RELEASE=true
elif [ "$CURRENT_CODE" -eq "$PREV_CODE" ] && [ "$ALLOW_REBUILD" -eq 1 ] && [ -n "$PREV_NAME" ] && [ "$CURRENT_NAME" = "$PREV_NAME" ]; then
    NEW_RELEASE=false
    RESULT="ready (rebuild of $PREV_LABEL; publish skipped for an existing version)"
else
    fail "versionCode $CURRENT_CODE ($CURRENT_NAME) must be higher than $PREV_LABEL ($PREV_CODE${PREV_NAME:+ $PREV_NAME})"
fi

verify_args=(--apk "$APK")
if [ -n "$EXPECTED_CERT" ]; then
    verify_args+=(--expected-cert-sha256 "$EXPECTED_CERT")
fi
if ! bash "$HERE/apk-verify.sh" "${verify_args[@]}" > "$tmp/verify.txt" 2>&1; then
    cat "$tmp/verify.txt" >&2
    fail "APK verification failed for $APK"
fi
cat "$tmp/verify.txt"
CERT_SHA=$(sed -n 's/^signer certificate sha256: //p' "$tmp/verify.txt" | tail -n 1)
[ -n "$CERT_SHA" ] || fail "APK has no signer certificate"
printf '%s' "$CERT_SHA" | grep -Eq '^[0-9a-f]{64}$' || fail "invalid signer certificate digest: $CERT_SHA"
APK_SHA=$(sed -n 's/^sha256: //p' "$tmp/verify.txt" | tail -n 1)
APK_SIZE=$(sed -n 's/^size: \([0-9][0-9]*\) bytes$/\1/p' "$tmp/verify.txt" | tail -n 1)
[ -n "$APK_SHA" ] || fail "could not read APK SHA-256"
[ -n "$APK_SIZE" ] || fail "could not read APK size"

TITLE=${APP:-$(basename "$APK")}
echo "release readiness: OK"
echo "version: $CURRENT_NAME (versionCode $CURRENT_CODE)"
echo "target SDK: $TARGET_SDK"
echo "signing certificate: present ($CERT_SHA)"
echo "APK verified: yes"
echo "last release: $PREV_LABEL (versionCode ${PREV_CODE:-0})"
echo "new release: $NEW_RELEASE"
echo "result: $RESULT"

if [ -n "$SUMMARY_FILE" ]; then
    mkdir -p "$(dirname "$SUMMARY_FILE")"
    {
        echo "### Release readiness: ${TITLE}"
        echo ""
        echo "- Version: \`${CURRENT_NAME}\` (versionCode \`${CURRENT_CODE}\`)"
        echo "- Target SDK: \`${TARGET_SDK}\`"
        echo "- Signing certificate: present (\`${CERT_SHA}\`)"
        echo "- APK verified: yes"
        echo "- APK: \`$(basename "$APK")\` (${APK_SIZE} bytes, SHA-256 \`${APK_SHA}\`)"
        echo "- Last release: ${PREV_LABEL} (versionCode \`${PREV_CODE:-0}\`)"
        echo "- New release: \`${NEW_RELEASE}\`"
        echo "- Result: ${RESULT}"
        echo ""
    } >> "$SUMMARY_FILE"
fi

if [ -n "$GITHUB_OUTPUT_FILE" ]; then
    mkdir -p "$(dirname "$GITHUB_OUTPUT_FILE")"
    {
        echo "version_name=${CURRENT_NAME}"
        echo "version_code=${CURRENT_CODE}"
        echo "target_sdk=${TARGET_SDK}"
        echo "cert_sha256=${CERT_SHA}"
        echo "last_version_code=${PREV_CODE:-0}"
        echo "new_release=${NEW_RELEASE}"
        echo "result=${RESULT}"
    } >> "$GITHUB_OUTPUT_FILE"
fi
