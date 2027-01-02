#!/bin/sh
# Check a folder of app checkouts that pin android-kit.
#
#   tools/kit-doctor.sh <app-folder>
#   tools/kit-doctor.sh --check <app-folder>
#   tools/kit-doctor.sh --help
#
# Prints one table row per app checkout: app name, pinned android-kit version,
# newest android-kit version, behind/current, and whether the pin script and
# both kit callers agree. With --check, exits non-zero when any app is behind
# or its pin script and callers disagree.
set -eu

KIT=android-kit
REMOTE=${KIT_DOCTOR_REMOTE:-${KIT_UPGRADE_REMOTE:-https://github.com/Ron-warrior/android-kit.git}}

usage() {
    cat <<'EOF'
usage: tools/kit-doctor.sh [--check] <app-folder>

Check every app checkout in <app-folder> that pins android-kit. Each immediate
subfolder with scripts/android-kit.sh and scripts/kit-pin.sh is treated as an
app.

The table shows: app, pinned kit version, newest kit version, behind/current,
and whether the pin script and both kit callers agree.

Options:
  --check   exit non-zero when any app is behind or pin script and callers disagree
  -h, --help
            show this help and exit

The remote tag list defaults to https://github.com/Ron-warrior/android-kit.git.
Set KIT_DOCTOR_REMOTE (or KIT_UPGRADE_REMOTE) to override it.
EOF
}

die() { printf 'kit-doctor: %s\n' "$*" >&2; exit 1; }

check=0
folder=""
while [ $# -gt 0 ]; do
    case "$1" in
        --check) check=1 ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        -*) die "unknown option: $1 (try --help)" ;;
        *)
            if [ -z "$folder" ]; then
                folder=$1
            else
                usage >&2
                exit 2
            fi
            ;;
    esac
    shift
done
while [ $# -gt 0 ]; do
    if [ -z "$folder" ]; then
        folder=$1
    else
        usage >&2
        exit 2
    fi
    shift
done

[ -n "$folder" ] || { usage >&2; exit 2; }
[ -d "$folder" ] || die "app folder not found: $folder"
case "$folder" in
    */) folder=${folder%/} ;;
esac

raw=$(git ls-remote --tags --refs "$REMOTE" 'refs/tags/v*' 2>/dev/null) ||
    die "cannot list tags from $REMOTE"
tags=$(printf '%s\n' "$raw" |
    sed -n 's#.*refs/tags/##p' |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z]+)*$' |
    sort -V || true)
[ -n "$tags" ] || die "$KIT has no version tags at $REMOTE"
newest=$(printf '%s\n' "$tags" | tail -n 1)

# Extract uses: refs for this kit from a workflow file.
caller_refs() {
    awk '
        /^[[:space:]]*uses:[[:space:]]*Ron-warrior\/android-kit\// {
            line = $0
            sub(/^[[:space:]]*uses:[[:space:]]*/, "", line)
            sub(/[[:space:]]*#.*$/, "", line)
            gsub(/["\047]/, "", line)
            gsub(/[[:space:]]/, "", line)
            n = split(line, parts, "@")
            if (n < 2 || parts[2] == "") {
                print "?"
            } else {
                print parts[2]
            }
        }
    ' "$1"
}

# Extract kit_ref / kit_commit input values from a workflow file.
caller_inputs() {
    awk '
        /^[[:space:]]*kit[_-](ref|commit)[[:space:]]*:/ {
            line = $0
            sub(/^[^:]*:[[:space:]]*/, "", line)
            sub(/[[:space:]]*#.*$/, "", line)
            gsub(/["\047]/, "", line)
            gsub(/[[:space:]]/, "", line)
            if (line != "") print line
        }
    ' "$1"
}

pinfile_value() {
    awk '
        /^(REF|ANDROID_KIT_REF|ANDROID_KIT_REV)[[:space:]]*=/ {
            line = $0
            sub(/^[^=]*=[[:space:]]*/, "", line)
            sub(/[[:space:]]*#.*$/, "", line)
            print line
            exit
        }
    ' "$1" | tr -d "\"'" | tr -d '[:space:]'
}

printf '%-20s %-10s %-10s %-8s %s\n' \
    "APP" "PINNED" "NEWEST" "STATUS" "AGREE"

found=0
failed=0
any_behind=0
any_disagree=0

for app_dir in "$folder"/*; do
    [ -d "$app_dir" ] || continue
    [ -f "$app_dir/scripts/android-kit.sh" ] || continue
    [ -f "$app_dir/scripts/kit-pin.sh" ] || continue
    found=$((found + 1))
    app=$(basename "$app_dir")

    pin=""
    script_out=""
    if script_out=$(bash "$app_dir/scripts/kit-pin.sh" "$KIT" 2>/dev/null); then
        pin=$(printf '%s\n' "$script_out" |
            awk -v k="$KIT" '$1 == k { print $2; exit }')
    fi
    if [ -z "$pin" ]; then
        if script_out=$(bash "$app_dir/scripts/kit-pin.sh" 2>/dev/null); then
            pin=$(printf '%s\n' "$script_out" |
                awk -v k="$KIT" '$1 == k { print $2; exit }')
        fi
    fi
    [ -n "$pin" ] || pin="?"

    pinfile=$(pinfile_value "$app_dir/scripts/android-kit.sh")

    if [ "$pin" = "$newest" ]; then
        status=current
    else
        status=behind
        any_behind=1
    fi

    agree=yes

    # Pin script must agree with the pin file in scripts/android-kit.sh.
    if [ "$pin" = "?" ] || [ -z "$pinfile" ] || [ "$pin" != "$pinfile" ]; then
        agree=no
    fi

    # Required Kit-check caller.
    kc="$app_dir/.github/workflows/kit-check.yml"
    if [ ! -f "$kc" ]; then
        agree=no
    else
        refs=$(caller_refs "$kc")
        inputs=$(caller_inputs "$kc")
        [ -n "$refs" ] || agree=no
        [ -n "$inputs" ] || agree=no
        for val in $refs $inputs; do
            [ "$val" = "$pin" ] || agree=no
        done
    fi

    # Required Release-sync caller.
    rs="$app_dir/.github/workflows/release-sync.yml"
    if [ ! -f "$rs" ]; then
        agree=no
    else
        refs=$(caller_refs "$rs")
        inputs=$(caller_inputs "$rs")
        [ -n "$refs" ] || agree=no
        [ -n "$inputs" ] || agree=no
        for val in $refs $inputs; do
            [ "$val" = "$pin" ] || agree=no
        done
    fi

    # Any other workflow that calls android-kit (for example the build caller).
    for wf in "$app_dir/.github/workflows"/*.yml "$app_dir/.github/workflows"/*.yaml; do
        [ -f "$wf" ] || continue
        [ "$wf" = "$kc" ] && continue
        [ "$wf" = "$rs" ] && continue
        grep -q 'Ron-warrior/android-kit/' "$wf" || continue
        refs=$(caller_refs "$wf")
        inputs=$(caller_inputs "$wf")
        [ -n "$refs" ] || agree=no
        if [ -n "$inputs" ]; then
            for val in $inputs; do
                [ "$val" = "$pin" ] || agree=no
            done
        fi
        for val in $refs; do
            [ "$val" = "$pin" ] || agree=no
        done
    done

    [ "$agree" = "yes" ] || any_disagree=1

    printf '%-20s %-10s %-10s %-8s %s\n' \
        "$app" "$pin" "$newest" "$status" "$agree"
done

[ "$found" -gt 0 ] || die "no app checkouts found in $folder"

if [ "$check" -eq 1 ] && { [ "$any_behind" -eq 1 ] || [ "$any_disagree" -eq 1 ]; }; then
    failed=1
fi

exit "$failed"
