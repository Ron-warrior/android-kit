#!/usr/bin/env bash
# Self-test for android-kit. Needs only bash, coreutils and base64: no Android
# SDK, JDK, Rust, Gradle or gh. Fake toolchains on PATH exercise the scripts.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }

expect_fail() {
    local what=$1; shift
    if "$@" >/dev/null 2>&1; then
        fail "$what did not fail"
    fi
}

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

# ---- keystore-from-env ----------------------------------------------------
printf 'dummy-keystore-bytes\x00\x01' > "$tmp/ks"
b64=$(base64 -w0 "$tmp/ks")
secret_pw="p@ss'word"
env ANDROID_KEYSTORE_BASE64="$b64" ANDROID_KEYSTORE_PASSWORD="$secret_pw" \
    ANDROID_KEY_ALIAS=myalias ANDROID_KEY_PASSWORD=keypw \
    bash "$ROOT/bin/keystore-from-env.sh" --prefix ANDROID --out "$tmp/ksout" \
    --env-file "$tmp/ksout/env.sh" --format shell --extra-prefix GLINT \
    > "$tmp/ks.stdout" 2> "$tmp/ks.stderr"
cmp "$tmp/ks" "$tmp/ksout/android-release.keystore"
[ "$(stat -c %a "$tmp/ksout/android-release.keystore")" = "600" ]
[ "$(stat -c %a "$tmp/ksout/env.sh")" = "600" ]
grep -q "^ANDROID_KEYSTORE_PASSWORD='p@ss'\\\\''word'$" "$tmp/ksout/env.sh"
grep -q "^GLINT_KEYSTORE_PASSWORD='p@ss'\\\\''word'$" "$tmp/ksout/env.sh"
grep -q "^GLINT_KEYSTORE_FILE='$tmp/ksout/android-release.keystore'$" "$tmp/ksout/env.sh"
! grep -q "$secret_pw" "$tmp/ks.stdout" || fail "password leaked to stdout"
! grep -q "$secret_pw" "$tmp/ks.stderr" || fail "password leaked to stderr"
! grep -q "$b64" "$tmp/ks.stdout" || fail "base64 leaked to stdout"
gpw=$(env -- bash -c 'set -a; . "$1"; set +a; printf %s "$GLINT_KEYSTORE_PASSWORD"' _ "$tmp/ksout/env.sh")
[ "$gpw" = "$secret_pw" ]
galias=$(env -- bash -c 'set -a; . "$1"; set +a; printf %s "$GLINT_KEY_ALIAS"' _ "$tmp/ksout/env.sh")
[ "$galias" = "myalias" ]

# Default alias is the lowercase prefix; key password defaults to store password.
env P_KEYSTORE_BASE64="$b64" P_KEYSTORE_PASSWORD=pw \
    bash "$ROOT/bin/keystore-from-env.sh" --prefix P --out "$tmp/ksout2" \
    --env-file "$tmp/ksout2/env" --format github \
    --file-var RELEASE_KEYSTORE --store-password-var RELEASE_STORE_PASSWORD \
    --alias-var RELEASE_KEY_ALIAS --key-password-var RELEASE_KEY_PASSWORD >/dev/null
grep -q '^RELEASE_KEYSTORE=' "$tmp/ksout2/env"
grep -q '^RELEASE_KEY_ALIAS=p$' "$tmp/ksout2/env"
grep -q '^RELEASE_KEY_PASSWORD=pw$' "$tmp/ksout2/env"
grep -q '^RELEASE_STORE_PASSWORD=pw$' "$tmp/ksout2/env"

# Missing password and bad base64 must fail without leaving a keystore.
expect_fail "missing keystore password" env ANDROID_KEYSTORE_BASE64="$b64" \
    bash "$ROOT/bin/keystore-from-env.sh" --prefix ANDROID --out "$tmp/ksbad" --env-file "$tmp/ksbad/env"
[ ! -e "$tmp/ksbad/android-release.keystore" ]
expect_fail "invalid base64" env ANDROID_KEYSTORE_BASE64='!!!not-base64' ANDROID_KEYSTORE_PASSWORD=pw \
    bash "$ROOT/bin/keystore-from-env.sh" --prefix ANDROID --out "$tmp/ksbad2" --env-file "$tmp/ksbad2/env"
[ ! -e "$tmp/ksbad2/android-release.keystore" ]
expect_fail "multiline password" env ANDROID_KEYSTORE_BASE64="$b64" ANDROID_KEYSTORE_PASSWORD=$'a\nb' \
    bash "$ROOT/bin/keystore-from-env.sh" --prefix ANDROID --out "$tmp/ksbad3" --env-file "$tmp/ksbad3/env"
ok "keystore-from-env"

# ---- fake toolchains ------------------------------------------------------
mkdir -p "$tmp/home/.cargo/bin" "$tmp/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin" "$tmp/bin"
cat > "$tmp/home/.cargo/bin/cargo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "cargo $*" >> "$CARGO_LOG"
target="" kind="" bin="" manifest="Cargo.toml"
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
    case "${args[$i]}" in
        --target) target=${args[$((i + 1))]} ;;
        --lib) kind=lib ;;
        --bin) kind=bin; bin=${args[$((i + 1))]} ;;
        --manifest-path) manifest=${args[$((i + 1))]} ;;
    esac
done
[ -n "$target" ] || exit 2
name=$(awk '/^\[package\]/{p=1;next} /^\[/{p=0} p && /^name[[:space:]]*=/{gsub(/[^-A-Za-z0-9_]/, "", $0); sub(/^name/, "", $0); print; exit}' "$manifest")
[ -n "$name" ] || exit 3
out="$CARGO_TARGET_DIR/$target/release"
mkdir -p "$out"
if [ "$kind" = lib ]; then
    printf 'lib:%s:%s\n' "$name" "$target" > "$out/lib${name}.so"
elif [ "$kind" = bin ]; then
    printf 'bin:%s:%s\n' "$bin" "$target" > "$out/$bin"
else
    exit 4
fi
EOF
chmod +x "$tmp/home/.cargo/bin/cargo"
for b in aarch64-linux-android26-clang x86_64-linux-android26-clang llvm-ar llvm-ranlib; do
    printf '#!/bin/sh\nexit 0\n' > "$tmp/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/$b"
    chmod +x "$tmp/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/$b"
done
cat > "$tmp/bin/gradlew-stub" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
task=""
for a in "$@"; do
    case "$a" in assembleDebug|assembleRelease) task=$a ;; esac
done
echo "gradle $task" >> "$GRADLE_LOG"
if [ -n "${GRADLE_ARGS_LOG:-}" ]; then printf '%s\n' "$*" >> "$GRADLE_ARGS_LOG"; fi
if [ -n "${GRADLE_ENV_LOG:-}" ]; then
    env | grep '^DEMO_' | LC_ALL=C sort > "$GRADLE_ENV_LOG" || true
    if [ -n "${DEMO_KEYSTORE_FILE:-}" ] && [ -f "$DEMO_KEYSTORE_FILE" ]; then
        echo "keystore-present" >> "$GRADLE_ENV_LOG"
        echo "keystore-mode=$(stat -c %a "$DEMO_KEYSTORE_FILE")" >> "$GRADLE_ENV_LOG"
        cp "$DEMO_KEYSTORE_FILE" "$GRADLE_ENV_LOG.keystore"
    fi
fi
case "$task" in
    assembleDebug) d=debug; n=app-debug.apk ;;
    assembleRelease) d=release; n=app-release.apk ;;
    *) echo "unexpected gradle task: $task" >&2; exit 1 ;;
esac
mkdir -p "app/build/outputs/apk/$d"
printf 'apk:%s\n' "$task" > "app/build/outputs/apk/$d/$n"
EOF
chmod +x "$tmp/bin/gradlew-stub"

make_project() {
    local dir=$1 name=$2 version=$3 code=$4
    mkdir -p "$dir/android/app"
    cat > "$dir/Cargo.toml" <<EOF
[package]
name = "$name"
version = "$version"
edition = "2021"
EOF
    cat > "$dir/android/app/build.gradle.kts" <<EOF
android {
    defaultConfig {
        versionCode = $code
        versionName = "$version"
    }
}
EOF
    cp "$tmp/bin/gradlew-stub" "$dir/android/gradlew"
    chmod +x "$dir/android/gradlew"
}

make_project "$tmp/demo" demo 1.2.3 7
make_project "$tmp/glint" glint 0.3.6 9

# Release build with a Rust library target.
(
    cd "$tmp/demo"
    HOME="$tmp/home" CARGO_TARGET_DIR="$tmp/target" ANDROID_NDK_HOME="$tmp/ndk" \
        CARGO_LOG="$tmp/cargo.log" GRADLE_LOG="$tmp/gradle.log" \
        GRADLE_ARGS_LOG="$tmp/gradle-args.log" \
        bash "$ROOT/bin/apk-build.sh" --app demo --rust-lib demo --mode release --out out --api 26
) > "$tmp/build-release.log" 2>&1
[ -f "$tmp/demo/out/demo-1.2.3.apk" ]
[ ! -e "$tmp/demo/out/demo-1.2.3-debug.apk" ]
grep -q '^APK: ' "$tmp/build-release.log"
grep -q '^size: ' "$tmp/build-release.log"
expected_sha=$(sha256sum "$tmp/demo/out/demo-1.2.3.apk" | awk '{print $1}')
grep -q "^$expected_sha  demo-1.2.3.apk\$" "$tmp/demo/out/demo-1.2.3.apk.sha256"
grep -q 'build --release --lib --target aarch64-linux-android' "$tmp/cargo.log"
grep -q 'gradle assembleRelease' "$tmp/gradle.log"
grep -q -- '--no-daemon --build-cache assembleRelease' "$tmp/gradle-args.log"
[ "$(cat "$tmp/demo/android/app/src/main/jniLibs/arm64-v8a/libdemo.so")" = "lib:demo:aarch64-linux-android" ]
grep -q 'release signing: DEMO_KEYSTORE_BASE64 and DEMO_KEYSTORE_FILE are not set' "$tmp/build-release.log"
ok "apk-build release rust-lib + sha256"

# Debug build from a prebuilt engine binary.
printf 'prebuilt-engine-bytes' > "$tmp/engine.bin"
(
    cd "$tmp/glint"
    HOME="$tmp/home" CARGO_TARGET_DIR="$tmp/target" ANDROID_NDK_HOME="$tmp/ndk" \
        GRADLE_LOG="$tmp/gradle.log" \
        bash "$ROOT/bin/apk-build.sh" --app glint --mode debug --engine "$tmp/engine.bin" --out out
) > "$tmp/build-debug.log" 2>&1
[ -f "$tmp/glint/out/glint-0.3.6-debug.apk" ]
grep -q 'gradle assembleDebug' "$tmp/gradle.log"
cmp "$tmp/engine.bin" "$tmp/glint/android/app/src/main/jniLibs/arm64-v8a/libglint.so"
ok "apk-build debug engine"

# Release build from a Rust binary target (glint style: lib<app>.so).
(
    cd "$tmp/glint"
    HOME="$tmp/home" CARGO_TARGET_DIR="$tmp/target" ANDROID_NDK_HOME="$tmp/ndk" \
        CARGO_LOG="$tmp/cargo.log" GRADLE_LOG="$tmp/gradle.log" \
        bash "$ROOT/bin/apk-build.sh" --app glint --rust-bin glint --mode release --out out2 --api 26
) > "$tmp/build-bin.log" 2>&1
[ -f "$tmp/glint/out2/glint-0.3.6.apk" ]
grep -q 'build --release --bin glint --target aarch64-linux-android' "$tmp/cargo.log"
[ "$(cat "$tmp/glint/android/app/src/main/jniLibs/arm64-v8a/libglint.so")" = "bin:glint:aarch64-linux-android" ]
ok "apk-build release rust-bin"

# Multi-ABI library build.
(
    cd "$tmp/demo"
    HOME="$tmp/home" CARGO_TARGET_DIR="$tmp/target" ANDROID_NDK_HOME="$tmp/ndk" \
        CARGO_LOG="$tmp/cargo.log" GRADLE_LOG="$tmp/gradle.log" \
        bash "$ROOT/bin/apk-build.sh" --app demo --rust-lib demo --mode release --abis arm64-v8a,x86_64 --out out-multi
) > "$tmp/build-multi.log" 2>&1
[ "$(cat "$tmp/demo/android/app/src/main/jniLibs/arm64-v8a/libdemo.so")" = "lib:demo:aarch64-linux-android" ]
[ "$(cat "$tmp/demo/android/app/src/main/jniLibs/x86_64/libdemo.so")" = "lib:demo:x86_64-linux-android" ]
grep -q 'target x86_64-linux-android' "$tmp/cargo.log"
ok "apk-build multi-ABI"

# Root Gradle project (PocoCast style, no android/ folder).
mkdir -p "$tmp/pococast/app"
cat > "$tmp/pococast/app/build.gradle.kts" <<'EOF'
android {
    defaultConfig {
        versionCode = 21
        versionName = "0.5.5"
    }
}
EOF
cp "$tmp/bin/gradlew-stub" "$tmp/pococast/gradlew"
chmod +x "$tmp/pococast/gradlew"
(
    cd "$tmp/pococast"
    HOME="$tmp/home" ANDROID_NDK_HOME="$tmp/ndk" GRADLE_LOG="$tmp/gradle.log" \
        bash "$ROOT/bin/apk-build.sh" --app PocoCast --gradle-dir . --mode release --out dist
) > "$tmp/build-root.log" 2>&1
[ -f "$tmp/pococast/dist/PocoCast-0.5.5.apk" ]
ok "apk-build root gradle dir"

# NDK missing fails clearly.
if ( cd "$tmp/demo" && HOME="$tmp/home" CARGO_TARGET_DIR="$tmp/target" \
        ANDROID_NDK_HOME="$tmp/no-ndk" CARGO_LOG="$tmp/cargo.log" GRADLE_LOG="$tmp/gradle.log" \
        bash "$ROOT/bin/apk-build.sh" --app demo --rust-lib demo --mode release --out no >/dev/null 2>&1 ); then
    fail "missing NDK did not fail"
fi
grep -q 'NDK clang not found' <(
    cd "$tmp/demo"
    HOME="$tmp/home" CARGO_TARGET_DIR="$tmp/target" ANDROID_NDK_HOME="$tmp/no-ndk" \
        CARGO_LOG="$tmp/cargo.log" GRADLE_LOG="$tmp/gradle.log" \
        bash "$ROOT/bin/apk-build.sh" --app demo --rust-lib demo --mode release --out no 2>&1 || true
)
ok "apk-build missing NDK"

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

echo "android-kit selftest passed"
