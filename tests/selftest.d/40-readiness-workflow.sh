# ---- release readiness ----------------------------------------------------
mkdir -p "$tmp/ready-sdk/build-tools/35.0.0"
cat > "$tmp/ready-sdk/build-tools/35.0.0/apksigner" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "${1:-}" = verify ] && [ "${2:-}" = --verbose ] && [ "${3:-}" = --print-certs ] || exit 2
echo "Verifies"
echo "Verified using v2 scheme (APK Signature Scheme v2): true"
printf 'V2 Signer: certificate SHA-256 digest: %s\n' "${FAKE_APK_DIGEST:-9A:06:30:2F:72:0B:AA:40:F7:A7:F5:54:B9:D1:16:90:17:8B:C9:18:2B:1B:56:F9:2E:19:54:A1:91:8F:3A:33}"
echo "V2 Signer: certificate DN: CN=Demo"
if [ "${FAKE_APKSIGNER_FAIL:-0}" = 1 ]; then exit 1; fi
EOF
chmod +x "$tmp/ready-sdk/build-tools/35.0.0/apksigner"
cat > "$tmp/ready.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 22
        versionName = "0.5.6"
        targetSdk = 33
    }
}
EOF
cat > "$tmp/ready-zero.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 0
        versionName = "0.5.6"
        targetSdk = 33
    }
}
EOF

ANDROID_HOME="$tmp/ready-sdk" GITHUB_OUTPUT="$tmp/ready.out" \
    bash "$ROOT/bin/release-readiness.sh" --app PocoCast --apk "$tmp/verify.apk" \
    --gradle-file "$tmp/ready.gradle.kts" --expected-target-sdk 33 \
    --last-version-code 21 --expected-cert-sha256 "$verify_digest" \
    --summary-file "$tmp/ready-summary.md" > "$tmp/ready.log" 2> "$tmp/ready.err"
grep -q '^release readiness: OK$' "$tmp/ready.log"
grep -q '^version: 0.5.6 (versionCode 22)$' "$tmp/ready.log"
grep -q '^target SDK: 33$' "$tmp/ready.log"
grep -q "^signing certificate: present ($verify_digest)$" "$tmp/ready.log"
grep -q '^APK verified: yes$' "$tmp/ready.log"
grep -q '^new release: true$' "$tmp/ready.log"
grep -q '^### Release readiness: PocoCast$' "$tmp/ready-summary.md"
grep -qF -- '- Target SDK: `33`' "$tmp/ready-summary.md"
grep -q '^- APK verified: yes$' "$tmp/ready-summary.md"
grep -q '^new_release=true$' "$tmp/ready.out"
grep -q '^version_code=21$' "$tmp/ready.out" || grep -q '^version_code=22$' "$tmp/ready.out"
grep -q "^cert_sha256=$verify_digest$" "$tmp/ready.out"

run_ready() {
    ANDROID_HOME="$tmp/ready-sdk" bash "$ROOT/bin/release-readiness.sh" --app Demo \
        --apk "$tmp/verify.apk" --gradle-file "$tmp/ready.gradle.kts" "$@"
}

# Unchanged versionCode must fail unless it is an allowed same-version rebuild.
expect_fail "readiness equal versionCode" run_ready --expected-target-sdk 33 --last-version-code 22
expect_fail "readiness lower versionCode" run_ready --expected-target-sdk 33 --last-version-code 23
GITHUB_OUTPUT="$tmp/ready-rebuild.out" ANDROID_HOME="$tmp/ready-sdk" \
    bash "$ROOT/bin/release-readiness.sh" --app Demo --apk "$tmp/verify.apk" \
    --gradle-file "$tmp/ready.gradle.kts" --expected-target-sdk 33 \
    --last-version-code 22 --last-version-name 0.5.6 --allow-rebuild-current \
    > "$tmp/ready-rebuild.log" 2>&1
grep -q '^new release: false$' "$tmp/ready-rebuild.log"
grep -q '^new_release=false$' "$tmp/ready-rebuild.out"
expect_fail "readiness rebuild different name" run_ready --expected-target-sdk 33 \
    --last-version-code 22 --last-version-name 0.5.5 --allow-rebuild-current
expect_fail "readiness rebuild needs last name" run_ready --expected-target-sdk 33 \
    --last-version-code 22 --allow-rebuild-current

# Target SDK and release source requirements.
expect_fail "readiness wrong target SDK" run_ready --expected-target-sdk 34 --last-version-code 21
expect_fail "readiness below min target" run_ready --min-target-sdk 34 --last-version-code 21
run_ready --min-target-sdk 33 --last-version-code 21 >/dev/null
expect_fail "readiness missing target policy" run_ready --last-version-code 21
expect_fail "readiness missing release source" run_ready --expected-target-sdk 33
run_ready --expected-target-sdk 33 --first-release >/dev/null
expect_fail "readiness first release zero code" env ANDROID_HOME="$tmp/ready-sdk" \
    bash "$ROOT/bin/release-readiness.sh" --apk "$tmp/verify.apk" \
    --gradle-file "$tmp/ready-zero.gradle.kts" --expected-target-sdk 33 --first-release

# Signing certificate must be present, valid and match an expected digest.
expect_fail "readiness digest mismatch" run_ready --expected-target-sdk 33 --last-version-code 21 \
    --expected-cert-sha256 "$(printf '0%.0s' {1..64})"
expect_fail "readiness apksigner failure" env ANDROID_HOME="$tmp/ready-sdk" FAKE_APKSIGNER_FAIL=1 \
    bash "$ROOT/bin/release-readiness.sh" --apk "$tmp/verify.apk" \
    --gradle-file "$tmp/ready.gradle.kts" --expected-target-sdk 33 --last-version-code 21
expect_fail "readiness missing apk" env ANDROID_HOME="$tmp/ready-sdk" \
    bash "$ROOT/bin/release-readiness.sh" --apk "$tmp/nope.apk" \
    --gradle-file "$tmp/ready.gradle.kts" --expected-target-sdk 33 --last-version-code 21

# Last release tag mode reads the previous Gradle file from git.
mkdir -p "$tmp/tagrepo/app"
cat > "$tmp/tagrepo/app/build.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 21
        versionName = "0.5.5"
        targetSdk = 33
    }
}
EOF
git -C "$tmp/tagrepo" init -q
git -C "$tmp/tagrepo" config user.email selftest@example.test
git -C "$tmp/tagrepo" config user.name selftest
git -C "$tmp/tagrepo" add app/build.gradle.kts
git -C "$tmp/tagrepo" commit -qm base
git -C "$tmp/tagrepo" tag v0.5.5
cat > "$tmp/tagrepo/app/build.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 22
        versionName = "0.5.6"
        targetSdk = 33
    }
}
EOF
( cd "$tmp/tagrepo" && ANDROID_HOME="$tmp/ready-sdk" GITHUB_OUTPUT="$tmp/tag.out" \
    bash "$ROOT/bin/release-readiness.sh" --apk "$tmp/verify.apk" \
    --gradle-file app/build.gradle.kts --expected-target-sdk 33 \
    --last-release-tag v0.5.5 > "$tmp/tag.log" 2>&1 )
grep -q '^new release: true$' "$tmp/tag.log"
grep -q '^new_release=true$' "$tmp/tag.out"
cat > "$tmp/tagrepo/app/build.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 21
        versionName = "0.5.5"
        targetSdk = 33
    }
}
EOF
( cd "$tmp/tagrepo" && ANDROID_HOME="$tmp/ready-sdk" \
    bash "$ROOT/bin/release-readiness.sh" --apk "$tmp/verify.apk" \
    --gradle-file app/build.gradle.kts --expected-target-sdk 33 \
    --last-release-tag v0.5.5 --allow-rebuild-current > "$tmp/tag-rebuild.log" 2>&1 )
grep -q '^new release: false$' "$tmp/tag-rebuild.log"
sed -i 's/versionName = "0.5.5"/versionName = "0.5.6"/' "$tmp/tagrepo/app/build.gradle.kts"
expect_fail "readiness tag rebuild different name" bash -c 'cd "$1" && ANDROID_HOME="$2" bash "$3" --apk "$4" --gradle-file app/build.gradle.kts --expected-target-sdk 33 --last-release-tag v0.5.5 --allow-rebuild-current' _ \
    "$tmp/tagrepo" "$tmp/ready-sdk" "$ROOT/bin/release-readiness.sh" "$tmp/verify.apk"
expect_fail "readiness unknown tag" bash -c 'cd "$1" && ANDROID_HOME="$2" bash "$3" --apk "$4" --gradle-file app/build.gradle.kts --expected-target-sdk 33 --last-release-tag v9.9.9' _ \
    "$tmp/tagrepo" "$tmp/ready-sdk" "$ROOT/bin/release-readiness.sh" "$tmp/verify.apk"
ok "release-readiness"

# ---- reusable workflow sanity --------------------------------------------
WF="$ROOT/.github/workflows/android-release.yml"
[ -f "$WF" ]
grep -q 'workflow_call:' "$WF"
grep -q 'repository: Ron-warrior/android-kit' "$WF"
grep -q 'bin/apk-build.sh' "$WF"
grep -q 'bin/apk-publish.sh' "$WF"
grep -q 'bin/keystore-from-env.sh' "$WF"
grep -q 'bin/release-readiness.sh' "$WF"
grep -q 'actions/cache@v4' "$WF"
grep -q 'Swatinem/rust-cache@v2' "$WF"
grep -q 'release-readiness' "$WF"
grep -q 'KEYSTORE_BASE64' "$WF"
grep -q 'uses: dtolnay/rust-toolchain@stable' "$WF"
grep -q 'gradle-version:' "$WF" || fail "workflow lacks gradle-version input"
grep -q 'pre-build:' "$WF" || fail "workflow lacks pre-build input"
grep -q 'keystore-cache-key:' "$WF" || fail "workflow lacks keystore-cache-key input"
grep -q 'keystore-cache-path:' "$WF" || fail "workflow lacks keystore-cache-path input"
grep -q 'checkout-ref:' "$WF" || fail "workflow lacks checkout-ref input"
grep -q 'engine_path=".engine/$engine_path"' "$WF" || fail "workflow does not prefix engine artifact path with .engine/"
! grep -q $'\t' "$WF" || fail "workflow contains a tab"
grep -q 'uses: actions/upload-artifact@v4' "$WF"
# Readiness must be on by default, have a safe default target policy, and gate publish.
grep -A4 -E '^[[:space:]]+readiness:' "$WF" | grep -q 'default: true' || fail "workflow readiness default is not true"
grep -A4 -E '^[[:space:]]+min-target-sdk:' "$WF" | grep -q 'default: "33"' || fail "workflow min-target-sdk default is not 33"
grep -q 'id: readiness' "$WF" || fail "workflow readiness step has no id"
grep -q "needs.build.outputs.new_release == 'true'" "$WF" || fail "workflow publish is not gated on new_release"
grep -q 'auto-version:' "$WF" || fail "workflow lacks auto-version input"
grep -q 'post-build:' "$WF" || fail "workflow lacks post-build input"
grep -q '^  publish:' "$WF" || fail "workflow lacks separate publish job"
grep -q "github.ref == 'refs/heads/main'" "$WF" || fail "publish job is not limited to main"
grep -q -- '--target "$COMMIT"' "$WF" || fail "workflow publish does not target the built commit"
grep -q 'min-target-sdk: "33"' "$ROOT/README.md" || fail "README reusable workflow example omits min-target-sdk"
ok "reusable workflow"

