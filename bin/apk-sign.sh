#!/usr/bin/env sh
# Sign an unsigned release APK with apksigner, verify the signature, print the
# APK SHA-256 and check the APK versionName/versionCode against version.sh.
#
#   apk-sign.sh --apk PATH [--gradle-file FILE] [--prefix PREFIX]
#               [--out PATH] [--ks-type TYPE] [--install]
#
# Reads the keystore path, alias and passwords from environment variables
# named with PREFIX (default ANDROID, like apk-build.sh --keystore-env):
#   <PREFIX>_KEYSTORE_FILE      required, path to the JKS/PKCS12 keystore
#   <PREFIX>_KEY_ALIAS          required, key alias in the keystore
#   <PREFIX>_KEYSTORE_PASSWORD  required, keystore password
#   <PREFIX>_KEY_PASSWORD       optional, key password (default: store password)
# Values are handed to apksigner with env: references and are never printed.
#
# Steps: refuse an APK that already verifies; sign with apksigner into a temp
# file; verify the signature with apksigner verify --verbose --print-certs;
# read versionName/versionCode from the signed APK with aapt2 or aapt and
# compare them with bin/version.sh on --gradle-file (auto-detected when
# omitted); then write the signed APK (in place unless --out is given) and
# print size, SHA-256, signer certificate SHA-256 and version info.
# --install also runs `adb install -r` on the signed APK.
# --ks-type passes the keystore type to apksigner (for example JKS or PKCS12).
set -eu

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

APK=""
GRADLE_FILE=""
PREFIX="${APK_SIGN_PREFIX:-ANDROID}"
OUT=""
KS_TYPE=""
INSTALL=0

usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

fail() {
    echo "apk-sign: $*" >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        --apk) APK=${2:?}; shift 2 ;;
        --gradle-file|--version-file) GRADLE_FILE=${2:?}; shift 2 ;;
        --prefix|--keystore-env) PREFIX=${2:?}; shift 2 ;;
        --out) OUT=${2:?}; shift 2 ;;
        --ks-type) KS_TYPE=${2:?}; shift 2 ;;
        --install) INSTALL=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

[ -n "$APK" ] || { usage >&2; fail "need --apk PATH"; }
[ -f "$APK" ] || fail "no such APK: $APK"

PREFIX=$(printf '%s' "$PREFIX" | tr '[:lower:]' '[:upper:]')
case "$PREFIX" in
    ''|*[!A-Z0-9_]*) fail "--prefix must contain only letters, digits and underscore" ;;
esac

env_value() {
    eval "printf '%s' \"\${$1:-}\""
}

single_line() {
    [ "$(printf '%s\n' "$1" | wc -l)" -eq 1 ]
}

KEYSTORE_FILE=$(env_value "${PREFIX}_KEYSTORE_FILE")
STORE_PASSWORD=$(env_value "${PREFIX}_KEYSTORE_PASSWORD")
ALIAS=$(env_value "${PREFIX}_KEY_ALIAS")
KEY_PASSWORD=$(env_value "${PREFIX}_KEY_PASSWORD")
[ -n "$KS_TYPE" ] || KS_TYPE=$(env_value "${PREFIX}_KEYSTORE_TYPE")

[ -n "$KEYSTORE_FILE" ] || fail "${PREFIX}_KEYSTORE_FILE is not set"
[ -f "$KEYSTORE_FILE" ] || fail "no such keystore: $KEYSTORE_FILE"
[ -n "$ALIAS" ] || fail "${PREFIX}_KEY_ALIAS is not set"
[ -n "$STORE_PASSWORD" ] || fail "${PREFIX}_KEYSTORE_PASSWORD is not set"
single_line "$ALIAS" || fail "alias must be a single-line value"
single_line "$STORE_PASSWORD" || fail "${PREFIX}_KEYSTORE_PASSWORD must be a single-line value"
single_line "$KEY_PASSWORD" || fail "${PREFIX}_KEY_PASSWORD must be a single-line value"
case "$KEYSTORE_FILE" in
    *'
'*) fail "${PREFIX}_KEYSTORE_FILE must be a single-line path" ;;
esac

if [ -z "$GRADLE_FILE" ]; then
    for candidate in android/app/build.gradle.kts android/app/build.gradle app/build.gradle.kts app/build.gradle; do
        if [ -f "$candidate" ]; then
            GRADLE_FILE=$candidate
            break
        fi
    done
fi
[ -n "$GRADLE_FILE" ] || fail "need --gradle-file FILE (no build.gradle or build.gradle.kts found)"
[ -f "$GRADLE_FILE" ] || fail "no such Gradle file: $GRADLE_FILE"

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
BT=$(for d in "$SDK"/build-tools/*; do [ -d "$d" ] && printf '%s\n' "$d"; done | sort -V | tail -n 1)
if [ -n "$BT" ] && [ -x "$BT/apksigner" ]; then
    APKSIGNER="$BT/apksigner"
elif command -v apksigner >/dev/null 2>&1; then
    APKSIGNER=$(command -v apksigner)
else
    fail "apksigner not found under $SDK/build-tools or on PATH"
fi
if [ -x "$BT/aapt2" ]; then
    AAPT="$BT/aapt2"
elif [ -x "$BT/aapt" ]; then
    AAPT="$BT/aapt"
elif command -v aapt2 >/dev/null 2>&1; then
    AAPT=$(command -v aapt2)
elif command -v aapt >/dev/null 2>&1; then
    AAPT=$(command -v aapt)
else
    fail "aapt2/aapt not found under $SDK/build-tools or on PATH (needed to read APK version)"
fi

tmp=$(mktemp -d)
tmp_final=""
cleanup() {
    rm -rf "$tmp"
    if [ -n "$tmp_final" ]; then rm -f "$tmp_final"; fi
}
trap cleanup 0

# Print a log file with both passwords replaced by ***.
redact() {
    REDACT_STORE="$STORE_PASSWORD" REDACT_KEY="$KEY_PASSWORD" awk '
        function replace_literal(s, pat, repl,    i, out) {
            if (pat == "") return s
            out = ""
            while ((i = index(s, pat)) > 0) {
                out = out substr(s, 1, i - 1) repl
                s = substr(s, i + length(pat))
            }
            return out s
        }
        {
            line = replace_literal($0, ENVIRON["REDACT_STORE"], "***")
            line = replace_literal(line, ENVIRON["REDACT_KEY"], "***")
            print line
        }
    ' "$1"
}

# An unsigned APK must not already verify.
if "$APKSIGNER" verify "$APK" >/dev/null 2>&1; then
    fail "APK is already signed: $APK (pass an unsigned release APK)"
fi

EXPECTED_NAME=$(bash "$HERE/version.sh" name "$GRADLE_FILE")
EXPECTED_CODE=$(bash "$HERE/version.sh" code "$GRADLE_FILE")
[ -n "$EXPECTED_NAME" ] || fail "could not read versionName from $GRADLE_FILE"
[ -n "$EXPECTED_CODE" ] || fail "could not read versionCode from $GRADLE_FILE"

SIGNED="$tmp/signed.apk"
KS_PASS_VAR="${PREFIX}_KEYSTORE_PASSWORD"
if [ -n "$KEY_PASSWORD" ]; then
    KEY_PASS_VAR="${PREFIX}_KEY_PASSWORD"
else
    KEY_PASS_VAR="$KS_PASS_VAR"
fi

if [ -n "$KS_TYPE" ]; then
    if ! "$APKSIGNER" sign --ks "$KEYSTORE_FILE" --ks-type "$KS_TYPE" \
        --ks-key-alias "$ALIAS" --ks-pass "env:$KS_PASS_VAR" \
        --key-pass "env:$KEY_PASS_VAR" --out "$SIGNED" "$APK" \
        >"$tmp/sign.log" 2>&1; then
        redact "$tmp/sign.log" >&2
        fail "apksigner sign failed for $APK"
    fi
else
    if ! "$APKSIGNER" sign --ks "$KEYSTORE_FILE" --ks-key-alias "$ALIAS" \
        --ks-pass "env:$KS_PASS_VAR" --key-pass "env:$KEY_PASS_VAR" \
        --out "$SIGNED" "$APK" >"$tmp/sign.log" 2>&1; then
        redact "$tmp/sign.log" >&2
        fail "apksigner sign failed for $APK"
    fi
fi
[ -s "$SIGNED" ] || fail "apksigner did not write a signed APK"

if ! "$APKSIGNER" verify --verbose --print-certs "$SIGNED" >"$tmp/verify.log" 2>&1; then
    redact "$tmp/verify.log" >&2
    fail "apksigner verify failed for the signed APK"
fi
digest_line=$(grep -Ei '(V2 Signer:|Signer #1 certificate SHA-256 digest:)' "$tmp/verify.log" | grep -i 'SHA-256 digest:' | head -n 1 || true)
[ -n "$digest_line" ] || fail "no signer certificate SHA-256 digest in apksigner output"
digest_raw=$(printf '%s\n' "$digest_line" | sed -E 's/.*SHA-256 digest:[[:space:]]*//' | tr -d '[:space:]\r')
CERT_SHA=$(printf '%s' "$digest_raw" | tr -d ':[:space:]' | tr 'A-F' 'a-f')
case "$CERT_SHA" in
    ''|*[!0-9a-f]*) fail "invalid signer certificate SHA-256 digest: $digest_raw" ;;
esac
[ "${#CERT_SHA}" -eq 64 ] || fail "invalid signer certificate SHA-256 digest: $digest_raw"

if ! "$AAPT" dump badging "$SIGNED" >"$tmp/badging.txt" 2>"$tmp/aapt.err"; then
    cat "$tmp/aapt.err" >&2
    fail "could not read version from the signed APK with $(basename "$AAPT")"
fi
pkg_line=$(grep -m 1 '^package: ' "$tmp/badging.txt" || true)
[ -n "$pkg_line" ] || fail "no package line in $(basename "$AAPT") badging output"
APK_NAME=$(printf '%s\n' "$pkg_line" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
APK_CODE=$(printf '%s\n' "$pkg_line" | sed -n "s/.*versionCode='\([0-9][0-9]*\)'.*/\1/p")
if [ -z "$APK_NAME" ]; then
    APK_NAME=$(printf '%s\n' "$pkg_line" | sed -n 's/.*versionName="\([^"]*\)".*/\1/p')
fi
if [ -z "$APK_CODE" ]; then
    APK_CODE=$(printf '%s\n' "$pkg_line" | sed -n 's/.*versionCode="\([0-9][0-9]*\)".*/\1/p')
fi
if [ -z "$APK_NAME" ] || [ -z "$APK_CODE" ]; then
    fail "signed APK has no versionName/versionCode in badging output"
fi
if [ "$APK_NAME" != "$EXPECTED_NAME" ]; then
    fail "versionName mismatch: APK has $APK_NAME, $GRADLE_FILE has $EXPECTED_NAME"
fi
if [ "$APK_CODE" != "$EXPECTED_CODE" ]; then
    fail "versionCode mismatch: APK has $APK_CODE, $GRADLE_FILE has $EXPECTED_CODE"
fi

FINAL=${OUT:-$APK}
[ ! -d "$FINAL" ] || fail "--out is a directory: $FINAL"
if [ -n "$OUT" ]; then
    mkdir -p "$(dirname "$FINAL")"
fi
tmp_final=$(mktemp "$(dirname "$FINAL")/.apk-sign.XXXXXX")
cp "$SIGNED" "$tmp_final"
chmod --reference="$APK" "$tmp_final" 2>/dev/null || true
mv "$tmp_final" "$FINAL"
tmp_final=""

SIZE=$(wc -c < "$FINAL" | tr -d '[:space:]')
APK_SHA=$(sha256sum "$FINAL" | awk '{print $1}')

echo "APK: $FINAL"
echo "size: $SIZE bytes"
echo "sha256: $APK_SHA"
echo "signer certificate sha256: $CERT_SHA"
echo "versionName: $APK_NAME (matches $GRADLE_FILE)"
echo "versionCode: $APK_CODE (matches $GRADLE_FILE)"
echo "signed with alias: $ALIAS"

if [ "$INSTALL" -eq 1 ]; then
    ADB=""
    if command -v adb >/dev/null 2>&1; then
        ADB=$(command -v adb)
    elif [ -x "$SDK/platform-tools/adb" ]; then
        ADB="$SDK/platform-tools/adb"
    else
        fail "adb not found on PATH or under $SDK/platform-tools"
    fi
    "$ADB" install -r "$FINAL" || fail "adb install -r failed for $FINAL"
    echo "installed: $FINAL"
fi
