# ---- signing from base64 secret in apk-build ------------------------------
(
    cd "$tmp/demo"
    HOME="$tmp/home" CARGO_TARGET_DIR="$tmp/target" ANDROID_NDK_HOME="$tmp/ndk" \
        CARGO_LOG="$tmp/cargo.log" GRADLE_LOG="$tmp/gradle.log" \
        GRADLE_ENV_LOG="$tmp/sign.env" \
        DEMO_KEYSTORE_BASE64="$b64" DEMO_KEYSTORE_PASSWORD=secretpw \
        DEMO_KEY_ALIAS=aliasx DEMO_KEY_PASSWORD=keypw \
        bash "$ROOT/bin/apk-build.sh" --app demo --rust-lib demo --mode release --out out-sign
) > "$tmp/build-sign.log" 2>&1
[ -f "$tmp/demo/out-sign/demo-1.2.3.apk" ]
! grep -q 'secretpw' "$tmp/build-sign.log" || fail "store password printed"
! grep -q 'keypw' "$tmp/build-sign.log" || fail "key password printed"
! grep -q "$b64" "$tmp/build-sign.log" || fail "base64 keystore printed"
grep -q '^DEMO_KEYSTORE_PASSWORD=secretpw$' "$tmp/sign.env"
grep -q '^DEMO_KEY_ALIAS=aliasx$' "$tmp/sign.env"
grep -q '^keystore-present$' "$tmp/sign.env"
grep -q '^keystore-mode=600$' "$tmp/sign.env"
! grep -q 'KEYSTORE_BASE64' "$tmp/sign.env" || fail "base64 env leaked to Gradle"
key_path=$(sed -n 's/^DEMO_KEYSTORE_FILE=//p' "$tmp/sign.env")
[ -n "$key_path" ]
cmp "$tmp/ks" "$tmp/sign.env.keystore"
[ ! -e "$key_path" ] || fail "temporary keystore was not removed"
ok "apk-build base64 signing"

# ---- apk-publish with a stub gh -------------------------------------------
mkdir -p "$tmp/gh-bin" "$tmp/gh-artifacts"
cat > "$tmp/gh-bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "gh $*" >> "$GH_LOG"
if [ "$1" = release ] && [ "$2" = view ]; then
    [ "${GH_EXIST:-0}" = "1" ] && exit 0 || exit 1
fi
if [ "$1" = release ] && { [ "$2" = create ] || [ "$2" = upload ]; }; then
    [ -f "$4" ] || { echo "asset missing: $4" >&2; exit 9; }
    cp "$4" "$GH_ARTIFACT_DIR/$(basename "$4")"
fi
exit 0
EOF
chmod +x "$tmp/gh-bin/gh"
printf 'apk-bytes-for-publish' > "$tmp/PocoCast-0.5.5.apk"
printf 'notes\n' > "$tmp/notes.md"
pub_sha=$(sha256sum "$tmp/PocoCast-0.5.5.apk" | awk '{print $1}')

PATH="$tmp/gh-bin:$PATH" GH_LOG="$tmp/publish-create.log" GH_EXIST=0 GH_ARTIFACT_DIR="$tmp/gh-artifacts" \
    bash "$ROOT/bin/apk-publish.sh" --app PocoCast --version 0.5.5 --tag v0.5.5 \
    --file "$tmp/PocoCast-0.5.5.apk" --title "PocoCast 0.5.5" --notes-file "$tmp/notes.md" \
    --prerelease > "$tmp/publish-create.out"
grep -q 'release view v0.5.5' "$tmp/publish-create.log"
grep -q 'release create v0.5.5' "$tmp/publish-create.log"
grep -q '/PocoCast-0.5.5.apk --title PocoCast 0.5.5 --notes-file .* --prerelease' "$tmp/publish-create.log"
grep -q "$pub_sha" "$tmp/publish-create.out"
grep -q 'published PocoCast-0.5.5.apk on release v0.5.5' "$tmp/publish-create.out"
cmp "$tmp/PocoCast-0.5.5.apk" "$tmp/gh-artifacts/PocoCast-0.5.5.apk"

PATH="$tmp/gh-bin:$PATH" GH_LOG="$tmp/publish-upload.log" GH_EXIST=1 GH_ARTIFACT_DIR="$tmp/gh-artifacts" \
    bash "$ROOT/bin/apk-publish.sh" --app PocoCast --version 0.5.5 --tag v0.5.5 \
    --file "$tmp/PocoCast-0.5.5.apk" >/dev/null
grep -q 'release upload v0.5.5' "$tmp/publish-upload.log"
grep -q '/PocoCast-0.5.5.apk --clobber' "$tmp/publish-upload.log"
! grep -q 'release create' "$tmp/publish-upload.log" || fail "existing release was recreated"
! grep -q 'release edit' "$tmp/publish-upload.log" || fail "existing release edited without flag"

PATH="$tmp/gh-bin:$PATH" GH_LOG="$tmp/publish-update.log" GH_EXIST=1 GH_ARTIFACT_DIR="$tmp/gh-artifacts" \
    bash "$ROOT/bin/apk-publish.sh" --app PocoCast --version 0.5.5 --tag v0.5.5 \
    --file "$tmp/PocoCast-0.5.5.apk" --title "PocoCast 0.5.5" \
    --notes-file "$tmp/notes.md" --update-existing >/dev/null
grep -q 'release upload v0.5.5' "$tmp/publish-update.log"
grep -q "release edit v0.5.5 --title PocoCast 0.5.5 --notes-file $tmp/notes.md" "$tmp/publish-update.log" || fail "existing release was not edited"

PATH="$tmp/gh-bin:$PATH" GH_LOG="$tmp/publish-default.log" GH_EXIST=0 GH_ARTIFACT_DIR="$tmp/gh-artifacts" \
    bash "$ROOT/bin/apk-publish.sh" --app Dist --version 1.2.3 --tag v1.2.3 \
    --file "$tmp/PocoCast-0.5.5.apk" --draft >/dev/null
grep -q 'release create v1.2.3' "$tmp/publish-default.log"
grep -q -- '--title Dist 1.2.3' "$tmp/publish-default.log"
grep -q -- '--generate-notes --draft' "$tmp/publish-default.log"

PATH="$tmp/gh-bin:$PATH" GH_LOG="$tmp/publish-create-update.log" GH_EXIST=0 GH_ARTIFACT_DIR="$tmp/gh-artifacts" \
    bash "$ROOT/bin/apk-publish.sh" --app Dist --version 1.2.4 --tag v1.2.4 \
    --file "$tmp/PocoCast-0.5.5.apk" --title "Dist 1.2.4" \
    --notes-file "$tmp/notes.md" --update-existing --target 0123456789abcdef0123456789abcdef01234567 >/dev/null
grep -q 'release create v1.2.4' "$tmp/publish-create-update.log"
grep -q -- '--target 0123456789abcdef0123456789abcdef01234567' "$tmp/publish-create-update.log" || fail "--target not passed to release create"
! grep -q 'release edit' "$tmp/publish-create-update.log" || fail "new release edited despite --update-existing"
expect_fail "publish missing file" env PATH="$tmp/gh-bin:$PATH" GH_LOG="$tmp/never.log" \
    bash "$ROOT/bin/apk-publish.sh" --app X --version 1.0.0 --tag v1.0.0 --file "$tmp/nope.apk"
mkdir -p "$tmp/no-gh-bin"
ln -sf "$(command -v bash)" "$tmp/no-gh-bin/bash"
expect_fail "publish without gh" env PATH="$tmp/no-gh-bin" \
    bash "$ROOT/bin/apk-publish.sh" --app X --version 1.0.0 --tag v1.0.0 --file "$tmp/PocoCast-0.5.5.apk"
expect_fail "publish missing notes file" env PATH="$tmp/gh-bin:$PATH" GH_LOG="$tmp/never.log" \
    bash "$ROOT/bin/apk-publish.sh" --app X --version 1.0.0 --tag v1.0.0 --file "$tmp/PocoCast-0.5.5.apk" --notes-file "$tmp/nope.md"
ok "apk-publish"

# ---- apk-verify with fake apksigner --------------------------------------
mkdir -p "$tmp/verify-sdk/build-tools/34.0.0" "$tmp/verify-sdk/build-tools/35.0.0" "$tmp/no-sdk"
cat > "$tmp/verify-sdk/build-tools/34.0.0/apksigner" <<'EOF'
#!/usr/bin/env bash
echo "Signer #1 certificate SHA-256 digest: 00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00"
exit 0
EOF
cat > "$tmp/verify-sdk/build-tools/35.0.0/apksigner" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "${1:-}" = verify ] && [ "${2:-}" = --verbose ] && [ "${3:-}" = --print-certs ] || exit 2
echo "Verifies"
echo "Verified using v2 scheme (APK Signature Scheme v2): true"
if [ "${FAKE_APKSIGNER_FORMAT:-v2}" = v2 ]; then
    echo "V2 Signer: certificate SHA-256 digest: ${FAKE_APK_DIGEST:-9A:06:30:2F:72:0B:AA:40:F7:A7:F5:54:B9:D1:16:90:17:8B:C9:18:2B:1B:56:F9:2E:19:54:A1:91:8F:3A:33}"
    echo "V2 Signer: certificate DN: CN=Glint"
else
    echo "Signer #1 certificate DN: CN=Rusk"
    echo "Signer #1 certificate SHA-256 digest: ${FAKE_APK_DIGEST:-9A:06:30:2F:72:0B:AA:40:F7:A7:F5:54:B9:D1:16:90:17:8B:C9:18:2B:1B:56:F9:2E:19:54:A1:91:8F:3A:33}"
fi
if [ "${FAKE_APKSIGNER_FAIL:-0}" = 1 ]; then exit 1; fi
EOF
chmod +x "$tmp/verify-sdk/build-tools/34.0.0/apksigner" "$tmp/verify-sdk/build-tools/35.0.0/apksigner"
printf 'signed-apk-bytes' > "$tmp/verify.apk"
verify_sha=$(sha256sum "$tmp/verify.apk" | awk '{print $1}')
verify_digest=9a06302f720baa40f7a7f554b9d11690178bc9182b1b56f92e1954a1918f3a33

# V2 Signer format, newest build-tools selected, expected digest compared
# with case/colon normalization, summary appended to an existing file.
printf 'existing summary line\n' > "$tmp/verify-summary.md"
ANDROID_HOME="$tmp/verify-sdk" FAKE_APKSIGNER_FORMAT=v2 \
    bash "$ROOT/bin/apk-verify.sh" --apk "$tmp/verify.apk" \
    --expected-cert-sha256 "9A06302F720BAA40F7A7F554B9D11690178BC9182B1B56F92E1954A1918F3A33" \
    --summary-file "$tmp/verify-summary.md" > "$tmp/verify-v2.out" 2> "$tmp/verify-v2.err"
grep -q 'V2 Signer: certificate SHA-256 digest:' "$tmp/verify-v2.out"
grep -q '^size: 16 bytes$' "$tmp/verify-v2.out"
grep -q "^sha256: $verify_sha$" "$tmp/verify-v2.out"
grep -q "^signer certificate sha256: $verify_digest$" "$tmp/verify-v2.out"
grep -q '^existing summary line$' "$tmp/verify-summary.md"
grep -q '^### APK artifact$' "$tmp/verify-summary.md"
grep -q '^- APK: `verify.apk`$' "$tmp/verify-summary.md"
grep -q '^- Size: 16 bytes$' "$tmp/verify-summary.md"
grep -q "^- SHA-256: \`$verify_sha\`$" "$tmp/verify-summary.md"
grep -q "^- Signer certificate SHA-256: \`$verify_digest\`$" "$tmp/verify-summary.md"

# Older Signer #1 format without --expected or --summary-file.
ANDROID_HOME="$tmp/verify-sdk" FAKE_APKSIGNER_FORMAT=v1 \
    bash "$ROOT/bin/apk-verify.sh" --apk "$tmp/verify.apk" > "$tmp/verify-v1.out" 2> "$tmp/verify-v1.err"
grep -q 'Signer #1 certificate SHA-256 digest:' "$tmp/verify-v1.out"
grep -q "^signer certificate sha256: $verify_digest$" "$tmp/verify-v1.out"

# Mismatched expected digest must fail.
expect_fail "apk-verify digest mismatch" env ANDROID_HOME="$tmp/verify-sdk" \
    bash "$ROOT/bin/apk-verify.sh" --apk "$tmp/verify.apk" \
    --expected-cert-sha256 "$(printf '0%.0s' {1..64})"
# Missing digest line must fail even when apksigner exits 0.
cat > "$tmp/verify-sdk/build-tools/35.0.0/apksigner" <<'EOF'
#!/usr/bin/env bash
echo "Verified using v2 scheme: true"
exit 0
EOF
chmod +x "$tmp/verify-sdk/build-tools/35.0.0/apksigner"
expect_fail "apk-verify missing digest" env ANDROID_HOME="$tmp/verify-sdk" \
    bash "$ROOT/bin/apk-verify.sh" --apk "$tmp/verify.apk"
# Missing build-tools/apksigner must fail clearly.
expect_fail "apk-verify missing apksigner" env ANDROID_HOME="$tmp/no-sdk" \
    bash "$ROOT/bin/apk-verify.sh" --apk "$tmp/verify.apk"
ok "apk-verify"

