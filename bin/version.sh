#!/usr/bin/env bash
# Read, bump or check the version of an Android app that keeps versionName and
# versionCode in app/build.gradle or app/build.gradle.kts.
#
#   version.sh name  <gradle file>                 -> versionName (e.g. 0.3.5)
#   version.sh code  <gradle file>                 -> versionCode (e.g. 7)
#   version.sh bump  <patch|minor|major> <gradle file> [--cargo Cargo.toml] [--no-code] [--code N]
#   version.sh set   <x.y.z[.w]> <gradle file> [--cargo Cargo.toml] [--no-code] [--code N]
#   version.sh check <gradle file> [--cargo Cargo.toml]
#
# bump/set rewrite versionName in place, preserving indentation, `=` (Kotlin)
# or no `=` (Groovy) and the quote style. versionCode is incremented by one
# unless --no-code or --code N is given. With --cargo, the [package] version
# in that Cargo.toml is set to the new version too. stdout is only the
# resulting version, so scripts can do `v=$(version.sh bump patch app/build.gradle)`.
# check fails when the Cargo package version and versionName differ.
set -euo pipefail

usage() {
    echo "usage: version.sh name|code <gradle file>" >&2
    echo "       version.sh bump <patch|minor|major> <gradle file> [--cargo Cargo.toml] [--no-code] [--code N]" >&2
    echo "       version.sh set <x.y.z[.w]> <gradle file> [--cargo Cargo.toml] [--no-code] [--code N]" >&2
    echo "       version.sh check <gradle file> [--cargo Cargo.toml]" >&2
    exit 2
}

[ $# -ge 1 ] || usage
what=$1
shift

find_line() {
    local kind=$1 file=$2
    if [ "$kind" = name ]; then
        grep -m1 -E '^[[:space:]]*versionName[[:space:]]*=?[[:space:]]*["'"'"']' "$file" || true
    else
        grep -m1 -E '^[[:space:]]*versionCode[[:space:]]*=?[[:space:]]*[0-9]+' "$file" || true
    fi
}

read_name() {
    local file=$1 line
    [ -f "$file" ] || { echo "no such file: $file" >&2; exit 1; }
    line=$(find_line name "$file")
    [ -n "$line" ] || { echo "no versionName in $file" >&2; exit 1; }
    printf '%s\n' "$line" | sed -E 's/^[^"'"'"']*["'"'"']([^"'"'"']*)["'"'"'].*$/\1/'
}

read_code() {
    local file=$1 line
    [ -f "$file" ] || { echo "no such file: $file" >&2; exit 1; }
    line=$(find_line code "$file")
    [ -n "$line" ] || { echo "no versionCode in $file" >&2; exit 1; }
    printf '%s\n' "$line" | sed -E 's/[^0-9]//g'
}

# Replace the first versionName line in place, keeping every other byte.
write_name() {
    local file=$1 new=$2 tmp
    tmp=$(mktemp "${file}.XXXXXX")
    sed -E '0,/^([[:space:]]*versionName[[:space:]]*=?[[:space:]]*)(["'"'"'])[^"'"'"']*(["'"'"'])/s//\1\2'"$new"'\3/' "$file" > "$tmp"
    if cmp -s "$file" "$tmp"; then
        rm -f "$tmp"
        echo "no versionName in $file" >&2
        exit 1
    fi
    # Keep the original mode.
    chmod --reference="$file" "$tmp" 2>/dev/null || true
    mv "$tmp" "$file"
}

write_code() {
    local file=$1 new=$2 tmp
    tmp=$(mktemp "${file}.XXXXXX")
    sed -E '0,/^([[:space:]]*versionCode[[:space:]]*=?[[:space:]]*)[0-9]+/s//\1'"$new"'/' "$file" > "$tmp"
    if cmp -s "$file" "$tmp"; then
        rm -f "$tmp"
        echo "no versionCode in $file" >&2
        exit 1
    fi
    chmod --reference="$file" "$tmp" 2>/dev/null || true
    mv "$tmp" "$file"
}

read_cargo_version() {
    local file=$1 value
    [ -f "$file" ] || { echo "no such Cargo.toml: $file" >&2; exit 1; }
    value=$(awk '
        /^[[:space:]]*\[/ { section = $0 }
        section ~ /^[[:space:]]*\[package\][[:space:]]*$/ && !done && /^[[:space:]]*version[[:space:]]*=/ {
            sub(/^[^=]*=[[:space:]]*/, "")
            gsub(/^"|"[[:space:]]*(\r)?$/, "")
            print
            done = 1
        }' "$file")
    [ -n "$value" ] || { echo "no [package] version in $file" >&2; exit 1; }
    printf '%s\n' "$value"
}

write_cargo_version() {
    local file=$1 new=$2 tmp
    [ -f "$file" ] || { echo "no such Cargo.toml: $file" >&2; exit 1; }
    tmp=$(mktemp "${file}.XXXXXX")
    awk -v new="$new" '
        /^[[:space:]]*\[/ { section = $0 }
        section ~ /^[[:space:]]*\[package\][[:space:]]*$/ && !done && /^[[:space:]]*version[[:space:]]*=/ {
            sub(/"[^"]*"/, "\"" new "\"")
            done = 1
        }
        { print }
        END { if (!done) exit 3 }
    ' "$file" > "$tmp" || { rm -f "$tmp"; echo "no [package] version in $file" >&2; exit 1; }
    chmod --reference="$file" "$tmp" 2>/dev/null || true
    mv "$tmp" "$file"
}

# Parse options after the positional arguments.
CARGO=""
NO_CODE=0
CODE=""
GRADLE=""
VERSION_ARG=""
MODE=""

case "$what" in
    name|code)
        [ $# -eq 1 ] || usage
        [ -f "$1" ] || { echo "no such file: $1" >&2; exit 1; }
        if [ "$what" = name ]; then read_name "$1"; else read_code "$1"; fi
        exit 0
        ;;
    bump|set)
        MODE=$what
        [ $# -ge 2 ] || usage
        VERSION_ARG=$1
        GRADLE=$2
        shift 2
        ;;
    check)
        MODE=check
        [ $# -ge 1 ] || usage
        GRADLE=$1
        shift
        ;;
    -h|--help)
        usage
        ;;
    *)
        usage
        ;;
esac

while [ $# -gt 0 ]; do
    case "$1" in
        --cargo) CARGO=${2:?}; shift 2 ;;
        --no-code) NO_CODE=1; shift ;;
        --code) CODE=${2:?}; shift 2 ;;
        --cargo=*) CARGO=${1#--cargo=}; shift ;;
        --code=*) CODE=${1#--code=}; shift ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

if [ -n "$CODE" ]; then
    case "$CODE" in
        ''|*[!0-9]*) echo "--code needs a non-negative integer, got: $CODE" >&2; exit 2 ;;
    esac
    if [ "$NO_CODE" -eq 1 ]; then
        echo "--code and --no-code cannot be combined" >&2
        exit 2
    fi
fi

[ -f "$GRADLE" ] || { echo "no such file: $GRADLE" >&2; exit 1; }

if [ "$MODE" = check ]; then
    name=$(read_name "$GRADLE")
    if [ -z "$CARGO" ]; then
        echo "$name"
        exit 0
    fi
    cargo_version=$(read_cargo_version "$CARGO")
    if [ "$cargo_version" != "$name" ]; then
        echo "version mismatch: Cargo.toml has $cargo_version, $GRADLE has $name" >&2
        exit 1
    fi
    echo "version $name matches $CARGO"
    exit 0
fi

if [ "$MODE" = bump ]; then
    case "$VERSION_ARG" in
        patch|minor|major) ;;
        *) echo "bump part must be patch, minor or major" >&2; exit 2 ;;
    esac
    old=$(read_name "$GRADLE")
    if ! printf '%s\n' "$old" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
        echo "versionName is not numeric major.minor.patch: $old" >&2
        exit 1
    fi
    IFS=. read -r major minor patch <<EOF
$old
EOF
    major=$((10#$major)); minor=$((10#$minor)); patch=$((10#$patch))
    case "$VERSION_ARG" in
        patch) patch=$((patch + 1)) ;;
        minor) minor=$((minor + 1)); patch=0 ;;
        major) major=$((major + 1)); minor=0; patch=0 ;;
    esac
    new="${major}.${minor}.${patch}"
else
    new=$VERSION_ARG
    if ! printf '%s\n' "$new" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?([-+][0-9A-Za-z.-]+)?$'; then
        echo "set needs a version like 1.2.3 or 1.2.3.4, got: $new" >&2
        exit 2
    fi
fi

old_code=$(read_code "$GRADLE")
write_name "$GRADLE" "$new"
if [ "$NO_CODE" -eq 0 ]; then
    if [ -n "$CODE" ]; then
        write_code "$GRADLE" "$((10#$CODE))"
    else
        write_code "$GRADLE" "$((10#$old_code + 1))"
    fi
fi
if [ -n "$CARGO" ]; then
    write_cargo_version "$CARGO" "$new"
fi
printf '%s\n' "$new"
