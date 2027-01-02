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

