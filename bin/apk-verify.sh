#!/usr/bin/env bash
# Verify an APK signature with apksigner and record its size and SHA-256.
#
#   apk-verify.sh --apk PATH [--expected-cert-sha256 HEX] [--summary-file PATH]
#
# Finds apksigner in the newest folder under
# ${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}/build-tools/*.
# Fails when apksigner is missing, verification fails, no signer certificate
# SHA-256 digest is printed, or --expected-cert-sha256 does not match.
# Colons and letter case are ignored when comparing digests.
# --summary-file appends a short markdown block (for $GITHUB_STEP_SUMMARY).
set -euo pipefail

APK=""
EXPECTED=""
SUMMARY_FILE=""

usage() {
    sed -n '2,11p' "$0" | sed -E 's/^# ?//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        --apk) APK=${2:?}; shift 2 ;;
        --expected-cert-sha256) EXPECTED=${2:?}; shift 2 ;;
        --summary-file) SUMMARY_FILE=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

[ -n "$APK" ] || { usage >&2; echo "need --apk PATH" >&2; exit 2; }
[ -f "$APK" ] || { echo "apk-verify: no such APK: $APK" >&2; exit 1; }

normalize_digest() {
    printf '%s' "$1" | tr -d '[:space:]:' | tr 'A-F' 'a-f'
}

is_sha256() {
    case "$1" in
        ''|*[!0-9a-f]*) return 1 ;;
    esac
    [ "${#1}" -eq 64 ]
}

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
shopt -s nullglob
bt_dirs=("$SDK"/build-tools/*)
shopt -u nullglob
if [ "${#bt_dirs[@]}" -eq 0 ]; then
    echo "apk-verify: no build-tools found under $SDK" >&2
    exit 1
fi
BT=$(printf '%s\n' "${bt_dirs[@]}" | sort -V | tail -n 1)
APKSIGNER="$BT/apksigner"
if [ ! -x "$APKSIGNER" ]; then
    echo "apk-verify: apksigner not found at $APKSIGNER" >&2
    exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if ! "$APKSIGNER" verify --verbose --print-certs "$APK" > "$tmp/apksigner.txt" 2>&1; then
    cat "$tmp/apksigner.txt" >&2
    echo "apk-verify: apksigner verify failed for $APK" >&2
    exit 1
fi
cat "$tmp/apksigner.txt"

digest_line=$(grep -Ei '(V2 Signer:|Signer #1 certificate SHA-256 digest:)' "$tmp/apksigner.txt" | grep -i 'SHA-256 digest:' | head -n 1 || true)
if [ -z "$digest_line" ]; then
    echo "apk-verify: no signer certificate SHA-256 digest in apksigner output" >&2
    exit 1
fi
digest_raw=$(printf '%s\n' "$digest_line" | sed -E 's/.*SHA-256 digest:[[:space:]]*//' | tr -d '[:space:]\r')
CERT_SHA256=$(normalize_digest "$digest_raw")
if ! is_sha256 "$CERT_SHA256"; then
    echo "apk-verify: invalid signer certificate SHA-256 digest: $digest_raw" >&2
    exit 1
fi

if [ -n "$EXPECTED" ]; then
    EXPECTED_NORM=$(normalize_digest "$EXPECTED")
    if ! is_sha256 "$EXPECTED_NORM"; then
        echo "apk-verify: --expected-cert-sha256 is not a SHA-256 digest: $EXPECTED" >&2
        exit 2
    fi
    if [ "$CERT_SHA256" != "$EXPECTED_NORM" ]; then
        echo "apk-verify: APK signer certificate mismatch: got $CERT_SHA256, expected $EXPECTED_NORM" >&2
        exit 1
    fi
fi

SIZE=$(stat -c %s "$APK")
SHA256=$(sha256sum "$APK" | awk '{print $1}')
echo "APK: $APK"
echo "size: $SIZE bytes"
echo "sha256: $SHA256"
echo "signer certificate sha256: $CERT_SHA256"

if [ -n "$SUMMARY_FILE" ]; then
    mkdir -p "$(dirname "$SUMMARY_FILE")"
    {
        echo "### APK artifact"
        echo ""
        echo "- APK: \`$(basename "$APK")\`"
        echo "- Size: ${SIZE} bytes"
        echo "- SHA-256: \`${SHA256}\`"
        echo "- Signer certificate SHA-256: \`${CERT_SHA256}\`"
        echo ""
    } >> "$SUMMARY_FILE"
fi
