# ---- apk-sign -------------------------------------------------------------
sh -n "$ROOT/bin/apk-sign.sh" || fail "syntax: bin/apk-sign.sh"
bash -n "$ROOT/bin/apk-sign.sh" || fail "syntax: bin/apk-sign.sh"
[ -x "$ROOT/bin/apk-sign.sh" ] || fail "not executable: bin/apk-sign.sh"
sh "$ROOT/bin/apk-sign.sh" --help | grep -q -- '--install' || fail "apk-sign --help omits --install"
sh "$ROOT/bin/apk-sign.sh" --help | grep -q -- '--prefix' || fail "apk-sign --help omits --prefix"
sh "$ROOT/bin/apk-sign.sh" --help | grep -q -- '--out' || fail "apk-sign --help omits --out"

# A real throwaway PKCS12 keystore made on the spot with openssl or keytool.
sign_dir="$tmp/apk-sign"
mkdir -p "$sign_dir/sdk/build-tools/35.0.0" "$sign_dir/bin"
store_pw='apkSignStoreSecret42'
key_pw='apkSignKeySecret99'
if command -v openssl >/dev/null 2>&1; then
    openssl req -x509 -newkey rsa:2048 -nodes \
        -keyout "$sign_dir/key.pem" -out "$sign_dir/cert.pem" \
        -subj "/CN=apk-sign-selftest" -days 2 >/dev/null 2>&1 ||
        fail "openssl could not create a throwaway certificate"
    openssl pkcs12 -export -out "$sign_dir/release.p12" \
        -inkey "$sign_dir/key.pem" -in "$sign_dir/cert.pem" \
        -name demo -passout "pass:$store_pw" >/dev/null 2>&1 ||
        fail "openssl could not create a throwaway PKCS12 keystore"
elif command -v keytool >/dev/null 2>&1; then
    key_pw=$store_pw
    keytool -genkeypair -keystore "$sign_dir/release.p12" -storetype PKCS12 \
        -alias demo -keyalg RSA -keysize 2048 -validity 2 \
        -storepass "$store_pw" -keypass "$key_pw" \
        -dname "CN=apk-sign-selftest" >/dev/null 2>&1 ||
        fail "keytool could not create a throwaway keystore"
else
    fail "need openssl or keytool to make a throwaway keystore"
fi
[ -s "$sign_dir/release.p12" ] || fail "throwaway keystore was not created"

# Fake Android tools: apksigner, aapt2 and adb. The APK fixture is a small text
# file with versionName/versionCode/signature lines, so these fakes exercise
# every check without an Android SDK.
cat > "$sign_dir/sdk/build-tools/35.0.0/apksigner" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [ -n "${APK_SIGN_TOOL_LOG:-}" ]; then
    printf 'apksigner %s\n' "$*" >> "$APK_SIGN_TOOL_LOG"
fi
case "${1:-}" in
    verify)
        apk="${@: -1}"
        if grep -q '^signature=signed$' "$apk"; then
            if [ "${FAKE_APKSIGNER_VERIFY_FAIL:-0}" = 1 ]; then
                echo "verify failed" >&2
                exit 1
            fi
            echo "Verifies"
            echo "Verified using v2 scheme (APK Signature Scheme v2): true"
            echo "V2 Signer: certificate SHA-256 digest: 9A:06:30:2F:72:0B:AA:40:F7:A7:F5:54:B9:D1:16:90:17:8B:C9:18:2B:1B:56:F9:2E:19:54:A1:91:8F:3A:33"
            exit 0
        fi
        echo "DOES NOT VERIFY" >&2
        exit 1
        ;;
    sign)
        out="" ks="" alias="" kspass="" keypass="" apk=""
        while [ $# -gt 0 ]; do
            case "$1" in
                --out) out=${2:?}; shift 2 ;;
                --ks) ks=${2:?}; shift 2 ;;
                --ks-key-alias) alias=${2:?}; shift 2 ;;
                --ks-pass) kspass=${2:?}; shift 2 ;;
                --key-pass) keypass=${2:?}; shift 2 ;;
                --ks-type) shift 2 ;;
                *) apk=$1; shift ;;
            esac
        done
        [ -f "$ks" ] || { echo "keystore missing: $ks" >&2; exit 1; }
        [ -n "$alias" ] || { echo "alias missing" >&2; exit 1; }
        [ -n "$out" ] && [ -n "$apk" ] || { echo "out or apk missing" >&2; exit 1; }
        case "$kspass" in
            env:*) ksvar=${kspass#env:}; [ -n "${!ksvar:-}" ] || { echo "missing $ksvar" >&2; exit 1; } ;;
            *) echo "store password was not passed by env reference" >&2; exit 1 ;;
        esac
        case "$keypass" in
            env:*) keyvar=${keypass#env:}; [ -n "${!keyvar:-}" ] || { echo "missing $keyvar" >&2; exit 1; } ;;
            *) echo "key password was not passed by env reference" >&2; exit 1 ;;
        esac
        if [ "${FAKE_APKSIGNER_SIGN_FAIL:-0}" = 1 ]; then
            echo "signing failed alias=$alias store=${!ksvar} key=${!keyvar}" >&2
            exit 1
        fi
        sed 's/^signature=unsigned$/signature=signed/' "$apk" > "$out"
        printf 'alias=%s\n' "$alias" >> "$out"
        grep -q '^signature=signed$' "$out"
        ;;
    *)
        echo "unsupported apksigner command" >&2
        exit 2
        ;;
esac
EOF
cat > "$sign_dir/sdk/build-tools/35.0.0/aapt2" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "${1:-}" = dump ] && [ "${2:-}" = badging ] || exit 2
apk=$3
name=$(sed -n 's/^versionName=//p' "$apk" | head -n 1)
code=$(sed -n 's/^versionCode=//p' "$apk" | head -n 1)
[ -n "$name" ] && [ -n "$code" ] || exit 1
printf "package: name='com.example.demo' versionCode='%s' versionName='%s' platformBuildVersionName='14'\n" "$code" "$name"
EOF
cat > "$sign_dir/bin/adb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'adb %s\n' "$*" >> "${ADB_LOG:?}"
[ "${1:-}" = install ] && [ "${2:-}" = -r ] && [ -f "${3:-}" ] || exit 2
echo "Success"
EOF
chmod +x "$sign_dir/sdk/build-tools/35.0.0/apksigner" \
    "$sign_dir/sdk/build-tools/35.0.0/aapt2" "$sign_dir/bin/adb"

cat > "$sign_dir/build.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 7
        versionName = "1.2.3"
    }
}
EOF

make_unsigned_apk() {
    cat > "$1" <<'EOF'
APKFORMAT=1
versionName=1.2.3
versionCode=7
signature=unsigned
EOF
}

run_sign() {
    env ANDROID_HOME="$sign_dir/sdk" \
        DEMO_KEYSTORE_FILE="$sign_dir/release.p12" \
        DEMO_KEYSTORE_PASSWORD="$store_pw" \
        DEMO_KEY_ALIAS=demo \
        DEMO_KEY_PASSWORD="$key_pw" \
        APK_SIGN_TOOL_LOG="${APK_SIGN_TOOL_LOG:-$sign_dir/tools.log}" \
        ADB_LOG="${ADB_LOG:-$sign_dir/adb.log}" \
        PATH="$sign_dir/bin:$PATH" \
        sh "$ROOT/bin/apk-sign.sh" "$@"
}

apk="$sign_dir/unsigned.apk"
make_unsigned_apk "$apk"
cp "$apk" "$sign_dir/unsigned.orig"
run_sign --apk "$apk" --gradle-file "$sign_dir/build.gradle.kts" --prefix DEMO \
    --ks-type PKCS12 > "$sign_dir/sign.out" 2> "$sign_dir/sign.err" ||
    { cat "$sign_dir/sign.err" >&2; fail "apk-sign in-place run failed"; }
grep -q '^signature=signed$' "$apk" || fail "apk-sign did not sign the APK"
grep -q '^alias=demo$' "$apk" || fail "apk-sign did not use the alias from env"
signed_sha=$(sha256sum "$apk" | awk '{print $1}')
grep -q "^sha256: $signed_sha$" "$sign_dir/sign.out" || fail "apk-sign did not print APK SHA-256"
grep -q '^signer certificate sha256: 9a06302f720baa40f7a7f554b9d11690178bc9182b1b56f92e1954a1918f3a33$' "$sign_dir/sign.out" ||
    fail "apk-sign did not print signer certificate SHA-256"
grep -q '^versionName: 1.2.3 (matches .*build.gradle.kts)$' "$sign_dir/sign.out" ||
    fail "apk-sign did not report matching versionName"
grep -q '^versionCode: 7 (matches .*build.gradle.kts)$' "$sign_dir/sign.out" ||
    fail "apk-sign did not report matching versionCode"
grep -q -- '--ks-key-alias demo --ks-pass env:DEMO_KEYSTORE_PASSWORD --key-pass env:DEMO_KEY_PASSWORD' "$sign_dir/tools.log" ||
    fail "apk-sign did not pass keystore/alias/passwords as env references"
grep -q -- '--ks-type PKCS12' "$sign_dir/tools.log" || fail "apk-sign did not pass --ks-type"
! grep -q "$store_pw" "$sign_dir/sign.out" "$sign_dir/sign.err" "$sign_dir/tools.log" ||
    fail "store password leaked in apk-sign output or tool args"
! grep -q "$key_pw" "$sign_dir/sign.out" "$sign_dir/sign.err" "$sign_dir/tools.log" ||
    fail "key password leaked in apk-sign output or tool args"
ok "apk-sign sign, verify, version check, sha256, secret redaction"

# --out leaves the unsigned input alone, and install runs adb install -r.
apk2="$sign_dir/unsigned2.apk"
make_unsigned_apk "$apk2"
cp "$apk2" "$sign_dir/unsigned2.orig"
rm -f "$sign_dir/tools2.log" "$sign_dir/adb.log"
APK_SIGN_TOOL_LOG="$sign_dir/tools2.log" ADB_LOG="$sign_dir/adb.log" \
    run_sign --apk "$apk2" --gradle-file "$sign_dir/build.gradle.kts" --prefix DEMO \
    --out "$sign_dir/out/signed2.apk" --install > "$sign_dir/sign2.out" 2> "$sign_dir/sign2.err" ||
    { cat "$sign_dir/sign2.err" >&2; fail "apk-sign --out --install failed"; }
cmp "$apk2" "$sign_dir/unsigned2.orig" || fail "apk-sign --out changed the unsigned input"
grep -q '^signature=signed$' "$sign_dir/out/signed2.apk" || fail "apk-sign --out did not write a signed APK"
grep -q "^adb install -r $sign_dir/out/signed2.apk\$" "$sign_dir/adb.log" || fail "apk-sign --install did not call adb install -r"
grep -q "^installed: $sign_dir/out/signed2.apk$" "$sign_dir/sign2.out" || fail "apk-sign --install did not report install"
ok "apk-sign --out and --install"

# Missing key password falls back to the keystore password env variable.
apk3="$sign_dir/unsigned3.apk"
make_unsigned_apk "$apk3"
rm -f "$sign_dir/tools3.log"
env ANDROID_HOME="$sign_dir/sdk" DEMO_KEYSTORE_FILE="$sign_dir/release.p12" \
    DEMO_KEYSTORE_PASSWORD="$store_pw" DEMO_KEY_ALIAS=demo \
    APK_SIGN_TOOL_LOG="$sign_dir/tools3.log" PATH="$sign_dir/bin:$PATH" \
    sh "$ROOT/bin/apk-sign.sh" --apk "$apk3" --gradle-file "$sign_dir/build.gradle.kts" \
    --prefix DEMO --out "$sign_dir/signed3.apk" > "$sign_dir/sign3.out" 2> "$sign_dir/sign3.err" ||
    { cat "$sign_dir/sign3.err" >&2; fail "apk-sign key password fallback failed"; }
grep -q -- '--key-pass env:DEMO_KEYSTORE_PASSWORD' "$sign_dir/tools3.log" ||
    fail "apk-sign did not fall back to the store password env var"
! grep -q "$store_pw" "$sign_dir/sign3.out" "$sign_dir/sign3.err" "$sign_dir/tools3.log" ||
    fail "store password leaked on key password fallback"
ok "apk-sign key password fallback"

# Version name mismatch and version code mismatch must fail and leave no output.
cat > "$sign_dir/bad-name.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 7
        versionName = "9.9.9"
    }
}
EOF
cat > "$sign_dir/bad-code.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 99
        versionName = "1.2.3"
    }
}
EOF
apk4="$sign_dir/unsigned4.apk"
make_unsigned_apk "$apk4"
cp "$apk4" "$sign_dir/unsigned4.orig"
if run_sign --apk "$apk4" --gradle-file "$sign_dir/bad-name.gradle.kts" --prefix DEMO \
    --out "$sign_dir/bad-name.apk" > "$sign_dir/bad-name.out" 2> "$sign_dir/bad-name.err"; then
    fail "apk-sign accepted a versionName mismatch"
fi
grep -q 'versionName mismatch' "$sign_dir/bad-name.err" || fail "apk-sign mismatch error omits versionName"
[ ! -e "$sign_dir/bad-name.apk" ] || fail "apk-sign wrote output after versionName mismatch"
cmp "$apk4" "$sign_dir/unsigned4.orig" || fail "apk-sign changed input after versionName mismatch"
if run_sign --apk "$apk4" --gradle-file "$sign_dir/bad-code.gradle.kts" --prefix DEMO \
    --out "$sign_dir/bad-code.apk" > "$sign_dir/bad-code.out" 2> "$sign_dir/bad-code.err"; then
    fail "apk-sign accepted a versionCode mismatch"
fi
grep -q 'versionCode mismatch' "$sign_dir/bad-code.err" || fail "apk-sign mismatch error omits versionCode"
[ ! -e "$sign_dir/bad-code.apk" ] || fail "apk-sign wrote output after versionCode mismatch"
ok "apk-sign version mismatches"

# Already-signed input is refused.
if run_sign --apk "$apk" --gradle-file "$sign_dir/build.gradle.kts" --prefix DEMO \
    > "$sign_dir/already.out" 2> "$sign_dir/already.err"; then
    fail "apk-sign accepted an already signed APK"
fi
grep -q 'already signed' "$sign_dir/already.err" || fail "apk-sign already-signed error is unclear"
ok "apk-sign refuses already-signed APK"

# apksigner failures must be redacted and must not touch the input or output.
apk5="$sign_dir/unsigned5.apk"
make_unsigned_apk "$apk5"
cp "$apk5" "$sign_dir/unsigned5.orig"
if FAKE_APKSIGNER_SIGN_FAIL=1 run_sign --apk "$apk5" --gradle-file "$sign_dir/build.gradle.kts" \
    --prefix DEMO --out "$sign_dir/fail-sign.apk" > "$sign_dir/fail-sign.out" 2> "$sign_dir/fail-sign.err"; then
    fail "apk-sign ignored an apksigner sign failure"
fi
[ ! -e "$sign_dir/fail-sign.apk" ] || fail "apk-sign wrote output after sign failure"
cmp "$apk5" "$sign_dir/unsigned5.orig" || fail "apk-sign changed input after sign failure"
! grep -q "$store_pw" "$sign_dir/fail-sign.out" "$sign_dir/fail-sign.err" ||
    fail "store password leaked in apksigner sign failure output"
! grep -q "$key_pw" "$sign_dir/fail-sign.out" "$sign_dir/fail-sign.err" ||
    fail "key password leaked in apksigner sign failure output"
grep -q '\*\*\*' "$sign_dir/fail-sign.err" || fail "apk-sign did not redact the apksigner error log"
if FAKE_APKSIGNER_VERIFY_FAIL=1 run_sign --apk "$apk5" --gradle-file "$sign_dir/build.gradle.kts" \
    --prefix DEMO --out "$sign_dir/fail-verify.apk" > "$sign_dir/fail-verify.out" 2> "$sign_dir/fail-verify.err"; then
    fail "apk-sign ignored an apksigner verify failure"
fi
[ ! -e "$sign_dir/fail-verify.apk" ] || fail "apk-sign wrote output after verify failure"
cmp "$apk5" "$sign_dir/unsigned5.orig" || fail "apk-sign changed input after verify failure"
! grep -q "$store_pw" "$sign_dir/fail-verify.out" "$sign_dir/fail-verify.err" ||
    fail "store password leaked in apksigner verify failure output"
ok "apk-sign apksigner failure redaction and safety"

# Missing alias env variable is refused clearly without printing secrets.
if env ANDROID_HOME="$sign_dir/sdk" DEMO_KEYSTORE_FILE="$sign_dir/release.p12" \
    DEMO_KEYSTORE_PASSWORD="$store_pw" PATH="$sign_dir/bin:$PATH" \
    sh "$ROOT/bin/apk-sign.sh" --apk "$apk5" --gradle-file "$sign_dir/build.gradle.kts" \
    --prefix DEMO --out "$sign_dir/no-alias.apk" > "$sign_dir/no-alias.out" 2> "$sign_dir/no-alias.err"; then
    fail "apk-sign accepted a missing alias env variable"
fi
grep -q 'DEMO_KEY_ALIAS is not set' "$sign_dir/no-alias.err" || fail "apk-sign missing alias error omits variable name"
! grep -q "$store_pw" "$sign_dir/no-alias.out" "$sign_dir/no-alias.err" || fail "store password leaked on missing alias"
ok "apk-sign missing alias"
