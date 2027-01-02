# ---- syntax and help ------------------------------------------------------
for f in "$ROOT"/bin/*.sh; do
    bash -n "$f" || fail "syntax: $f"
    [ -x "$f" ] || fail "not executable: $f"
done
bash "$ROOT/bin/version.sh" --help >/dev/null 2>&1 || true
bash "$ROOT/bin/apk-build.sh" --help | grep -q -- '--rust-bin'
bash "$ROOT/bin/apk-publish.sh" --help | grep -q -- '--prerelease'
bash "$ROOT/bin/apk-publish.sh" --help | grep -q -- '--update-existing'
bash "$ROOT/bin/apk-publish.sh" --help | grep -q -- '--target'
bash "$ROOT/bin/apk-verify.sh" --help | grep -q -- '--expected-cert-sha256'
bash "$ROOT/bin/release-readiness.sh" --help | grep -q -- '--expected-target-sdk'
bash "$ROOT/bin/keystore-from-env.sh" --help >/dev/null 2>&1 || true
ok "syntax and help"

# ---- version read, bump, set, check --------------------------------------
cat > "$tmp/build.gradle.kts" <<'EOF'
android {
    defaultConfig {
        applicationId = "ai.glint.app"
        versionCode = 9 // code comment
        versionName = "0.3.6" // name comment
    }
}
EOF
cat > "$tmp/build.gradle" <<'EOF'
android {
    defaultConfig {
        applicationId "com.freemilk.parashurama"
        versionCode 5
        versionName '0.6.0'
    }
}
EOF
cat > "$tmp/Cargo.toml" <<'EOF'
[package]
name = "demo"
version = "0.3.6"
edition = "2021"

[dependencies]
serde = "1.0"
EOF

[ "$(bash "$ROOT/bin/version.sh" name "$tmp/build.gradle.kts")" = "0.3.6" ]
[ "$(bash "$ROOT/bin/version.sh" code "$tmp/build.gradle.kts")" = "9" ]
[ "$(bash "$ROOT/bin/version.sh" name "$tmp/build.gradle")" = "0.6.0" ]
[ "$(bash "$ROOT/bin/version.sh" code "$tmp/build.gradle")" = "5" ]
expect_fail "missing file version read" bash "$ROOT/bin/version.sh" name "$tmp/nope.gradle"
echo "android {}" > "$tmp/empty.gradle"
expect_fail "missing versionName" bash "$ROOT/bin/version.sh" name "$tmp/empty.gradle"
expect_fail "missing versionCode" bash "$ROOT/bin/version.sh" code "$tmp/empty.gradle"

new=$(bash "$ROOT/bin/version.sh" bump patch "$tmp/build.gradle.kts" --cargo "$tmp/Cargo.toml")
[ "$new" = "0.3.7" ]
grep -q 'versionCode = 10 // code comment' "$tmp/build.gradle.kts"
grep -q 'versionName = "0.3.7" // name comment' "$tmp/build.gradle.kts"
grep -q '^version = "0.3.7"$' "$tmp/Cargo.toml"
grep -q '^serde = "1.0"$' "$tmp/Cargo.toml"
bash "$ROOT/bin/version.sh" check "$tmp/build.gradle.kts" --cargo "$tmp/Cargo.toml" >/dev/null

new=$(bash "$ROOT/bin/version.sh" bump minor "$tmp/build.gradle")
[ "$new" = "0.7.0" ]
grep -q 'versionCode 6' "$tmp/build.gradle"
grep -q "versionName '0.7.0'" "$tmp/build.gradle"

new=$(bash "$ROOT/bin/version.sh" bump major "$tmp/build.gradle")
[ "$new" = "1.0.0" ]
grep -q 'versionCode 7' "$tmp/build.gradle"

new=$(bash "$ROOT/bin/version.sh" set 2.0.0 "$tmp/build.gradle.kts" --no-code)
[ "$new" = "2.0.0" ]
grep -q 'versionCode = 10' "$tmp/build.gradle.kts"
grep -q 'versionName = "2.0.0"' "$tmp/build.gradle.kts"
new=$(bash "$ROOT/bin/version.sh" set 2.0.0.42 "$tmp/build.gradle.kts" --code 2000042)
[ "$new" = "2.0.0.42" ]
grep -q 'versionCode = 2000042' "$tmp/build.gradle.kts"
grep -q 'versionName = "2.0.0.42"' "$tmp/build.gradle.kts"
expect_fail "bad --code" bash "$ROOT/bin/version.sh" set 2.0.0.43 "$tmp/build.gradle.kts" --code abc
expect_fail "--code with --no-code" bash "$ROOT/bin/version.sh" set 2.0.0.43 "$tmp/build.gradle.kts" --no-code --code 1
expect_fail "version mismatch" bash "$ROOT/bin/version.sh" check "$tmp/build.gradle" --cargo "$tmp/Cargo.toml"
expect_fail "bad bump part" bash "$ROOT/bin/version.sh" bump huge "$tmp/build.gradle"
expect_fail "bad set version" bash "$ROOT/bin/version.sh" set abc "$tmp/build.gradle"
ok "version read/bump/check"

