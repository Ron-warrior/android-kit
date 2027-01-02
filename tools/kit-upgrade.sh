#!/bin/sh
# Upgrade an app repository to a new android-kit tag.
set -eu

KIT=android-kit
REMOTE=${KIT_UPGRADE_REMOTE:-https://github.com/Ron-warrior/android-kit.git}

usage() {
    cat <<'EOF'
usage: tools/kit-upgrade.sh [--check] <app-repo> [target-tag]

Upgrade an app repository that pins android-kit to target-tag (default: the
newest android-kit version tag).

Options:
  --check   change nothing; exit 0 only when the app already matches target-tag
  -h, --help
            show this help and exit

The tool updates the pin in scripts/android-kit.sh, any pin default in
scripts/kit-pin.sh, android-kit workflow caller refs, and the README Kits
line. It prints a unified diff and does not commit or push.
EOF
}

die() { printf 'kit-upgrade: %s\n' "$*" >&2; exit 1; }

is_tag() {
    printf '%s\n' "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z]+)*$'
}

check=0
app=
target=
while [ $# -gt 0 ]; do
    case "$1" in
        --check) check=1 ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        -*) die "unknown option: $1 (try --help)" ;;
        *)
            if [ -z "$app" ]; then
                app=$1
            elif [ -z "$target" ]; then
                target=$1
            else
                usage >&2
                exit 2
            fi
            ;;
    esac
    shift
done
while [ $# -gt 0 ]; do
    if [ -z "$app" ]; then
        app=$1
    elif [ -z "$target" ]; then
        target=$1
    else
        usage >&2
        exit 2
    fi
    shift
done

[ -n "$app" ] || { usage >&2; exit 2; }
[ -d "$app" ] || die "app repository folder not found: $app"
case "$app" in
    */) app=${app%/} ;;
esac

raw=$(git ls-remote --tags --refs "$REMOTE" 'refs/tags/v*') ||
    die "cannot list tags from $REMOTE"
tags=$(printf '%s\n' "$raw" | sed -n 's#.*refs/tags/##p' |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z]+)*$' | sort -V || true)
[ -n "$tags" ] || die "$KIT has no version tags at $REMOTE"

if [ -z "$target" ]; then
    target=$(printf '%s\n' "$tags" | tail -n 1)
fi

list_tags() {
    printf '%s\n' "$tags" | tr '\n' ' ' | sed 's/ $//'
}

if ! is_tag "$target"; then
    die "target $target is not a version tag; existing tags: $(list_tags)"
fi
if ! printf '%s\n' "$tags" | grep -qxF "$target"; then
    die "target tag $target does not exist in $REMOTE; existing tags: $(list_tags)"
fi

pinfile="$app/scripts/android-kit.sh"
pinscript="$app/scripts/kit-pin.sh"
[ -f "$pinfile" ] || die "missing pin file: $pinfile"
[ -f "$pinscript" ] || die "missing pin script: $pinscript"

old=$(awk '
    /^(REF|ANDROID_KIT_REF|ANDROID_KIT_REV)[[:space:]]*=/ {
        sub(/^[^=]*=[[:space:]]*/, "")
        sub(/[[:space:]]*#.*$/, "")
        print
        exit
    }
' "$pinfile" | tr -d "\"'")
old=$(printf '%s' "$old" | tr -d '[:space:]')
[ -n "$old" ] || die "could not find REF, ANDROID_KIT_REF or ANDROID_KIT_REV in $pinfile"

script_out=$(bash "$pinscript" "$KIT" 2>/dev/null) || script_out=
script_old=$(printf '%s\n' "$script_out" | awk -v k="$KIT" '$1 == k { print $2; exit }')
if [ -z "$script_old" ]; then
    script_out=$(bash "$pinscript" 2>/dev/null) ||
        die "pin script $pinscript failed"
    script_old=$(printf '%s\n' "$script_out" | awk -v k="$KIT" '$1 == k { print $2; exit }')
fi
[ -n "$script_old" ] || die "pin script $pinscript does not report $KIT <pin>"
[ "$script_old" = "$old" ] ||
    die "pin script reports $script_old but $pinfile has $old"

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/kit-upgrade.XXXXXX")
trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM
stage="$tmpdir/stage"
mkdir -p "$stage"
: > "$tmpdir/list"

# Append a staged file (stdin) under the given path relative to the app.
stage_put() {
    rel=$1
    mkdir -p "$stage/$(dirname "$rel")"
    cat > "$stage/$rel"
    printf '%s\n' "$rel" >> "$tmpdir/list"
}

# Literal old -> new replacement in awk.
AWK_REPL=$(cat <<'AWK'
function repl(line, old, new,   out, i) {
    out = ""
    while ((i = index(line, old)) > 0) {
        out = out substr(line, 1, i - 1) new
        line = substr(line, i + length(old))
    }
    return out line
}
AWK
)

# Pin file: replace the old pin only on the assignment lines.
awk -v old="$old" -v new="$target" "$AWK_REPL"'
/^(REF|ANDROID_KIT_REF|ANDROID_KIT_REV)[[:space:]]*=/ { $0 = repl($0, old, new) }
{ print }
' "$pinfile" > "$tmpdir/pin" || die "failed to rewrite $pinfile"
stage_put "scripts/android-kit.sh" < "$tmpdir/pin"
if [ "$old" != "$target" ] && cmp -s "$pinfile" "$stage/scripts/android-kit.sh"; then
    die "could not rewrite the pin in $pinfile"
fi

# Pin script default: replace a literal old pin if one is present.
if grep -qF "$old" "$pinscript"; then
    awk -v old="$old" -v new="$target" "$AWK_REPL"'
    { print repl($0, old, new) }
    ' "$pinscript" > "$tmpdir/pinscript" || die "failed to rewrite $pinscript"
else
    cp "$pinscript" "$tmpdir/pinscript"
fi
stage_put "scripts/kit-pin.sh" < "$tmpdir/pinscript"

# Workflow callers.
wfdir="$app/.github/workflows"
if [ -d "$wfdir" ]; then
    for wf in "$wfdir"/*.yml "$wfdir"/*.yaml; do
        [ -f "$wf" ] || continue
        rel=${wf#"$app"/}
        if grep -q "Ron-warrior/$KIT/" "$wf"; then
            awk -v old="$old" -v new="$target" -v kit="$KIT" "$AWK_REPL"'
            {
                line = $0
                if ($0 ~ /^[[:space:]]*uses:/ && index($0, "Ron-warrior/" kit "/") > 0 && index($0, old) > 0) {
                    line = repl(line, old, new)
                }
                if ($0 ~ /^[[:space:]]*kit[_-]ref:[[:space:]]*/ && index($0, old) > 0) {
                    line = repl(line, old, new)
                }
                print line
            }
            ' "$wf" > "$tmpdir/wf" || die "failed to rewrite $wf"
        else
            cp "$wf" "$tmpdir/wf"
        fi
        stage_put "$rel" < "$tmpdir/wf"
    done
fi

# README: rewrite inside sections whose heading mentions a kit.
readme="$app/README.md"
[ -f "$readme" ] || die "missing README: $readme"
readme_status=0
awk -v old="$old" -v new="$target" "$AWK_REPL"'
/^#{1,6}[[:space:]]/ {
    h = tolower($0)
    in_kit = (index(h, "kit") > 0)
    print
    next
}
{
    line = $0
    if (in_kit && index(line, old) > 0) {
        line = repl(line, old, new)
        changed = 1
    }
    if (in_kit && index(line, new) > 0) seen = 1
    print line
}
END {
    if (changed || seen) exit 0
    exit 3
}
' "$readme" > "$tmpdir/readme" || readme_status=$?
[ "$readme_status" -eq 0 ] ||
    die "could not find a README kit section with $KIT pin $old or $target"
stage_put "README.md" < "$tmpdir/readme"

# Compare staged files with the working tree.
changed=0
: > "$tmpdir/changed-list"
while IFS= read -r rel; do
    if ! cmp -s "$app/$rel" "$stage/$rel"; then
        changed=1
        printf '%s\n' "$rel" >> "$tmpdir/changed-list"
    fi
done < "$tmpdir/list"

if [ "$check" -eq 1 ]; then
    if [ "$old" = "$target" ] && [ "$changed" -eq 0 ]; then
        printf 'ok: %s pins %s %s (up to date)\n' "$app" "$KIT" "$target"
        exit 0
    fi
    printf 'behind: %s pins %s %s; target is %s\n' "$app" "$KIT" "$old" "$target" >&2
    if [ -s "$tmpdir/changed-list" ]; then
        while IFS= read -r rel; do
            printf '  behind: %s\n' "$rel" >&2
        done < "$tmpdir/changed-list"
    fi
    exit 1
fi

if [ "$changed" -eq 0 ]; then
    printf 'up to date: %s pins %s %s; nothing to change\n' "$app" "$KIT" "$target"
    exit 0
fi

while IFS= read -r rel; do
    printf 'diff --git a/%s b/%s\n' "$rel" "$rel"
    diff -u --label "a/$rel" --label "b/$rel" "$app/$rel" "$stage/$rel" || true
done < "$tmpdir/changed-list"

count=0
while IFS= read -r rel; do
    cat "$stage/$rel" > "$app/$rel"
    count=$((count + 1))
done < "$tmpdir/changed-list"
printf 'upgraded: %s %s %s -> %s (%d file(s))\n' "$app" "$KIT" "$old" "$target" "$count"
