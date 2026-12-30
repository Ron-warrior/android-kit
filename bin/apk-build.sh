#!/usr/bin/env bash
# Build the Android APK of an app that keeps its Android project in android/.
#
#   apk-build.sh --app rusk [--rust-lib rusk] [--mode debug|release] [--out dist]
#
# Steps: (optional) cross-compile a Rust library for arm64-v8a, copy its .so
# into android/app/src/main/jniLibs/arm64-v8a/, run Gradle, then copy the APK
# to dist/<app>-<version>.apk and print its SHA-256.
#
# Needs: JDK 17, Android SDK, and for --rust-lib: the Rust target
# aarch64-linux-android plus the Android NDK. Tool folders default to
# /tmp/tools/{jdk,android-sdk,ndk}; override JAVA_HOME, ANDROID_HOME and
# ANDROID_NDK_HOME. Run it from the project root.
set -euo pipefail

APP=""
RUST_LIB=""
MODE=debug
OUT=dist
API=26

while [ $# -gt 0 ]; do
    case "$1" in
        --app) APP=${2:?}; shift 2 ;;
        --rust-lib) RUST_LIB=${2:?}; shift 2 ;;
        --mode) MODE=${2:?}; shift 2 ;;
        --out) OUT=${2:?}; shift 2 ;;
        --api) API=${2:?}; shift 2 ;;
        -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done
[ -n "$APP" ] || { echo "need --app NAME" >&2; exit 2; }
case "$MODE" in debug|release) ;; *) echo "--mode must be debug or release" >&2; exit 2 ;; esac

ROOT=$(pwd)
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
[ -d "$ROOT/android" ] || { echo "no android/ folder in $ROOT" >&2; exit 1; }

export JAVA_HOME="${JAVA_HOME:-/tmp/tools/jdk}"
export ANDROID_HOME="${ANDROID_HOME:-/tmp/tools/android-sdk}"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-/tmp/tools/ndk}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$JAVA_HOME/bin:$HOME/.cargo/bin:$PATH"

if [ -n "$RUST_LIB" ]; then
    NDK_BIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
    CLANG="$NDK_BIN/aarch64-linux-android${API}-clang"
    [ -x "$CLANG" ] || { echo "NDK clang not found at $CLANG (set ANDROID_NDK_HOME or --api)" >&2; exit 1; }
    export CC_aarch64_linux_android="$CLANG"
    export AR_aarch64_linux_android="$NDK_BIN/llvm-ar"
    export RANLIB_aarch64_linux_android="$NDK_BIN/llvm-ranlib"
    export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$CLANG"
    export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-/tmp/target-build}"
    if [ "$MODE" = release ]; then
        CARGO_FLAGS="--release"
    else
        CARGO_FLAGS=""
    fi
    # shellcheck disable=SC2086
    cargo build $CARGO_FLAGS --lib --target aarch64-linux-android
    profile=debug
    [ "$MODE" = release ] && profile=release
    SO="$CARGO_TARGET_DIR/aarch64-linux-android/$profile/lib${RUST_LIB}.so"
    [ -f "$SO" ] || { echo "$SO was not produced" >&2; exit 1; }
    DEST="$ROOT/android/app/src/main/jniLibs/arm64-v8a"
    mkdir -p "$DEST"
    cp "$SO" "$DEST/lib${RUST_LIB}.so"
    ls -lh "$DEST/lib${RUST_LIB}.so"
fi

GRADLE_FILE="$ROOT/android/app/build.gradle.kts"
[ -f "$GRADLE_FILE" ] || GRADLE_FILE="$ROOT/android/app/build.gradle"
VERSION=$(bash "$HERE/version.sh" name "$GRADLE_FILE")

TASK=assembleDebug
APK_GLOB="app/build/outputs/apk/debug/app-debug.apk"
if [ "$MODE" = release ]; then
    TASK=assembleRelease
    APK_GLOB="app/build/outputs/apk/release/app-release.apk"
fi
( cd "$ROOT/android" && ./gradlew --no-daemon "$TASK" )

SRC="$ROOT/android/$APK_GLOB"
[ -f "$SRC" ] || SRC=$(find "$ROOT/android/app/build/outputs/apk/$MODE" -name '*.apk' | head -1)
[ -n "$SRC" ] && [ -f "$SRC" ] || { echo "no APK produced" >&2; exit 1; }
mkdir -p "$ROOT/$OUT"
DEST_APK="$ROOT/$OUT/${APP}-${VERSION}.apk"
cp "$SRC" "$DEST_APK"
echo "APK: $DEST_APK"
ls -lh "$DEST_APK"
sha256sum "$DEST_APK"
