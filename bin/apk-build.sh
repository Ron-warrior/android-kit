#!/usr/bin/env bash
# Build the arm64/x86_64 Android APK of an app with its Gradle project in
# android/ (or the repo root).
#
#   apk-build.sh --app rusk [--rust-lib rusk] [--mode debug|release] [--out dist]
#   apk-build.sh --app glint [--rust-bin glint | --engine PATH] [--mode release] --api 29
#   apk-build.sh --app PocoCast --gradle-dir . --mode release
#
# Steps: (optional) cross-compile a Rust library or binary for Android with the
# NDK for each ABI (default arm64-v8a), copy the .so into
# app/src/main/jniLibs/<abi>/, run Gradle with ./gradlew when present (else
# gradle), then copy the APK to dist/<App>-<version>.apk for release or
# dist/<App>-<version>-debug.apk for debug, write a .sha256 file next to it and
# print the size and SHA-256. The version comes from version.sh reading the
# app's versionName (build.gradle.kts or build.gradle).
#
# Signing (release mode): the app's Gradle file reads the release key from
# environment variables (for example RUSK_KEYSTORE_FILE, GLINT_KEYSTORE_FILE).
# If <PREFIX>_KEYSTORE_BASE64 is set (CI secret), the kit decodes it with
# keystore-from-env.sh into a temporary 600 file outside the repo and exports
# the matching variables; secrets are never printed and the file is removed on
# exit. Without them Gradle falls back to debug signing.
#
# Needs: JDK 17, Android SDK, and for Rust: the Rust target plus the Android
# NDK. Tool folders default to /tmp/tools/{jdk,android-sdk,ndk}; override
# JAVA_HOME, ANDROID_HOME and ANDROID_NDK_HOME, or pass --ndk. Run from the
# project root.
set -euo pipefail

APP=""
RUST_LIB=""
RUST_BIN=""
ENGINE=""
ENGINE_NAME=""
MODE=debug
OUT=dist
API=26
GRADLE_DIR_ARG=""
VERSION_FILE=""
MANIFEST="Cargo.toml"
ABIS="arm64-v8a"
GRADLE_BIN="${GRADLE_BIN:-}"
KEYSTORE_ENV=""
PREBUILT_JNI=""
SHA_FILE=1

while [ $# -gt 0 ]; do
    case "$1" in
        --app) APP=${2:?}; shift 2 ;;
        --rust-lib) RUST_LIB=${2:?}; shift 2 ;;
        --rust-bin) RUST_BIN=${2:?}; shift 2 ;;
        --engine) ENGINE=${2:?}; shift 2 ;;
        --engine-name) ENGINE_NAME=${2:?}; shift 2 ;;
        --mode) MODE=${2:?}; shift 2 ;;
        --out) OUT=${2:?}; shift 2 ;;
        --api) API=${2:?}; shift 2 ;;
        --abis) ABIS=${2:?}; shift 2 ;;
        --gradle-dir|--android-dir) GRADLE_DIR_ARG=${2:?}; shift 2 ;;
        --version-file) VERSION_FILE=${2:?}; shift 2 ;;
        --manifest-path) MANIFEST=${2:?}; shift 2 ;;
        --gradle-bin) GRADLE_BIN=${2:?}; shift 2 ;;
        --keystore-env) KEYSTORE_ENV=${2:?}; shift 2 ;;
        --prebuilt-jni) PREBUILT_JNI=${2:?}; shift 2 ;;
        --no-sha-file) SHA_FILE=0; shift ;;
        --ndk) ANDROID_NDK_HOME=${2:?}; shift 2 ;;
        -h|--help)
            awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
            exit 0
            ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done
[ -n "$APP" ] || { echo "need --app NAME" >&2; exit 2; }
case "$MODE" in debug|release) ;; *) echo "--mode must be debug or release" >&2; exit 2 ;; esac
if [ -n "$RUST_LIB" ] && [ -n "$RUST_BIN" ]; then echo "use either --rust-lib or --rust-bin" >&2; exit 2; fi
if [ -n "$ENGINE" ] && { [ -n "$RUST_LIB" ] || [ -n "$RUST_BIN" ]; }; then
    echo "use --engine without --rust-lib/--rust-bin" >&2; exit 2
fi
printf '%s\n' "$API" | grep -Eq '^[0-9]+$' || { echo "--api must be a number" >&2; exit 2; }

ROOT=$(pwd)
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# Gradle project folder: android/ when present, else the repo root when it
# holds app/build.gradle(.kts).
if [ -z "$GRADLE_DIR_ARG" ]; then
    if [ -d "$ROOT/android" ]; then
        GRADLE_DIR_ARG=android
    elif [ -f "$ROOT/app/build.gradle.kts" ] || [ -f "$ROOT/app/build.gradle" ]; then
        GRADLE_DIR_ARG=.
    else
        echo "no android/ folder and no app/build.gradle(.kts) in $ROOT" >&2
        exit 1
    fi
fi
case "$GRADLE_DIR_ARG" in
    /*) GRADLE_DIR="$GRADLE_DIR_ARG" ;;
    *) GRADLE_DIR="$ROOT/$GRADLE_DIR_ARG" ;;
esac
[ -d "$GRADLE_DIR" ] || { echo "no such Gradle folder: $GRADLE_DIR" >&2; exit 1; }

if [ -z "$VERSION_FILE" ]; then
    if [ -f "$GRADLE_DIR/app/build.gradle.kts" ]; then
        VERSION_FILE="$GRADLE_DIR/app/build.gradle.kts"
    elif [ -f "$GRADLE_DIR/app/build.gradle" ]; then
        VERSION_FILE="$GRADLE_DIR/app/build.gradle"
    else
        echo "no app/build.gradle.kts or app/build.gradle in $GRADLE_DIR" >&2
        exit 1
    fi
else
    case "$VERSION_FILE" in
        /*) ;;
        *) if [ ! -f "$ROOT/$VERSION_FILE" ] && [ -f "$GRADLE_DIR/$VERSION_FILE" ]; then
               VERSION_FILE="$GRADLE_DIR/$VERSION_FILE"
           else
               VERSION_FILE="$ROOT/$VERSION_FILE"
           fi ;;
    esac
fi
[ -f "$VERSION_FILE" ] || { echo "no such version file: $VERSION_FILE" >&2; exit 1; }
VERSION=$(bash "$HERE/version.sh" name "$VERSION_FILE")

export JAVA_HOME="${JAVA_HOME:-/tmp/tools/jdk}"
export ANDROID_HOME="${ANDROID_HOME:-/tmp/tools/android-sdk}"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-/tmp/tools/ndk}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$JAVA_HOME/bin:$HOME/.cargo/bin:$PATH"

JNI_ROOT="$GRADLE_DIR/app/src/main/jniLibs"
ABI_LIST=${ABIS//,/ }

# ---- release signing from CI secrets -------------------------------------
KEYSTORE_PREFIX=${KEYSTORE_ENV:-$(printf '%s' "$APP" | tr '[:lower:]' '[:upper:]')}
TMP_KEYS=""
cleanup() {
    if [ -n "$TMP_KEYS" ]; then rm -rf "$TMP_KEYS"; fi
}
trap cleanup EXIT

if [ "$MODE" = release ]; then
    b64_name="${KEYSTORE_PREFIX}_KEYSTORE_BASE64"
    file_name="${KEYSTORE_PREFIX}_KEYSTORE_FILE"
    pass_name="${KEYSTORE_PREFIX}_KEYSTORE_PASSWORD"
    key_pass_name="${KEYSTORE_PREFIX}_KEY_PASSWORD"
    if [ -n "${!b64_name:-}" ]; then
        TMP_KEYS=$(mktemp -d)
        chmod 700 "$TMP_KEYS"
        bash "$HERE/keystore-from-env.sh" --prefix "$KEYSTORE_PREFIX" \
            --out "$TMP_KEYS" --env-file "$TMP_KEYS/env.sh" --format shell >/dev/null
        set -a
        # shellcheck disable=SC1090
        . "$TMP_KEYS/env.sh"
        set +a
        unset "$b64_name" || true
        echo "release signing: $b64_name decoded into a temporary keystore (removed on exit)"
    elif [ -n "${!file_name:-}" ] && [ -n "${!pass_name:-}" ] && [ -n "${!key_pass_name:-}" ]; then
        echo "release signing: $file_name, $pass_name and $key_pass_name are set"
    else
        echo "release signing: $b64_name and $file_name are not set; Gradle falls back to debug signing"
    fi
fi

# ---- optional prebuilt jniLibs -------------------------------------------
if [ -n "$PREBUILT_JNI" ]; then
    [ -d "$PREBUILT_JNI" ] || { echo "no such --prebuilt-jni folder: $PREBUILT_JNI" >&2; exit 1; }
    mkdir -p "$JNI_ROOT"
    cp -R "$PREBUILT_JNI/." "$JNI_ROOT/"
    echo "jni: copied prebuilt libraries from $PREBUILT_JNI"
fi

# ---- Rust cross-compile ---------------------------------------------------
abi_target() {
    case "$1" in
        arm64-v8a) echo "aarch64-linux-android" ;;
        x86_64) echo "x86_64-linux-android" ;;
        *) return 1 ;;
    esac
}
abi_clang_prefix() {
    case "$1" in
        arm64-v8a) echo "aarch64-linux-android" ;;
        x86_64) echo "x86_64-linux-android" ;;
        *) return 1 ;;
    esac
}
target_upper() { printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_'; }

if [ -n "$RUST_LIB" ] || [ -n "$RUST_BIN" ]; then
    [ -f "$ROOT/$MANIFEST" ] || [ -f "$MANIFEST" ] || { echo "no such Cargo manifest: $MANIFEST" >&2; exit 1; }
    case "$MANIFEST" in /*) MANIFEST_PATH="$MANIFEST" ;; *) MANIFEST_PATH="$ROOT/$MANIFEST" ;; esac
    NDK_BIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
    export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-/tmp/target-build}"
    if [ -n "$ENGINE_NAME" ]; then
        SO_NAME="lib${ENGINE_NAME}.so"
    elif [ -n "$RUST_LIB" ]; then
        SO_NAME="lib${RUST_LIB}.so"
    else
        SO_NAME="lib${APP}.so"
    fi
    for abi in $ABI_LIST; do
        target=$(abi_target "$abi") || { echo "unsupported ABI: $abi (use arm64-v8a and/or x86_64)" >&2; exit 2; }
        clang_prefix=$(abi_clang_prefix "$abi")
        clang="$NDK_BIN/${clang_prefix}${API}-clang"
        [ -x "$clang" ] || { echo "NDK clang not found at $clang (set ANDROID_NDK_HOME or --api)" >&2; exit 1; }
        upper=$(target_upper "$target")
        export "CC_${target//-/_}=$clang"
        export "AR_${target//-/_}=$NDK_BIN/llvm-ar"
        export "RANLIB_${target//-/_}=$NDK_BIN/llvm-ranlib"
        export "CARGO_TARGET_${upper}_LINKER=$clang"
        if [ -n "$RUST_LIB" ]; then
            cargo build --release --lib --target "$target" --manifest-path "$MANIFEST_PATH"
            SO="$CARGO_TARGET_DIR/$target/release/lib${RUST_LIB}.so"
        else
            cargo build --release --bin "$RUST_BIN" --target "$target" --manifest-path "$MANIFEST_PATH"
            SO="$CARGO_TARGET_DIR/$target/release/$RUST_BIN"
        fi
        [ -f "$SO" ] || { echo "$SO was not produced" >&2; exit 1; }
        mkdir -p "$JNI_ROOT/$abi"
        install -m 755 "$SO" "$JNI_ROOT/$abi/$SO_NAME"
        echo "jni: $JNI_ROOT/$abi/$SO_NAME ($(stat -c %s "$JNI_ROOT/$abi/$SO_NAME") bytes)"
    done
fi

if [ -n "$ENGINE" ]; then
    [ -f "$ENGINE" ] || { echo "no engine binary: $ENGINE" >&2; exit 1; }
    case "$ENGINE" in /*) ENGINE_PATH="$ENGINE" ;; *) ENGINE_PATH="$ROOT/$ENGINE" ;; esac
    set -- $ABI_LIST
    [ $# -eq 1 ] || { echo "--engine needs a single ABI" >&2; exit 2; }
    abi=$1
    abi_target "$abi" >/dev/null || { echo "unsupported ABI: $abi" >&2; exit 2; }
    SO_NAME="lib${ENGINE_NAME:-$APP}.so"
    mkdir -p "$JNI_ROOT/$abi"
    install -m 755 "$ENGINE_PATH" "$JNI_ROOT/$abi/$SO_NAME"
    echo "jni: $JNI_ROOT/$abi/$SO_NAME ($(stat -c %s "$JNI_ROOT/$abi/$SO_NAME") bytes)"
fi

# ---- Gradle ---------------------------------------------------------------
TASK=assembleDebug
NAME="${APP}-${VERSION}-debug.apk"
if [ "$MODE" = release ]; then
    TASK=assembleRelease
    NAME="${APP}-${VERSION}.apk"
fi

if [ -z "$GRADLE_BIN" ]; then
    if [ -x "$GRADLE_DIR/gradlew" ]; then
        GRADLE_BIN="$GRADLE_DIR/gradlew"
    else
        GRADLE_BIN=gradle
    fi
fi
echo "building $APP $VERSION ($MODE)"
( cd "$GRADLE_DIR" && "$GRADLE_BIN" --no-daemon --build-cache "$TASK" )

APK_DIR="$GRADLE_DIR/app/build/outputs/apk/$MODE"
SRC="$APK_DIR/app-$MODE.apk"
if [ ! -f "$SRC" ]; then
    SRC=""
    shopt -s nullglob
    for cand in "$APK_DIR"/*.apk; do
        [ -f "$cand" ] || continue
        case "$cand" in *-unsigned.apk) continue ;; esac
        SRC=$cand
        break
    done
    shopt -u nullglob
fi
if [ -z "$SRC" ] || [ ! -f "$SRC" ]; then
    SRC=$(find "$APK_DIR" -name '*.apk' 2>/dev/null | head -1 || true)
fi
[ -n "$SRC" ] && [ -f "$SRC" ] || { echo "no APK produced in $APK_DIR" >&2; exit 1; }

case "$OUT" in
    /*) OUT_DIR="$OUT" ;;
    *) OUT_DIR="$ROOT/$OUT" ;;
esac
mkdir -p "$OUT_DIR"
DEST_APK="$OUT_DIR/$NAME"
cp "$SRC" "$DEST_APK"
echo "APK: $DEST_APK"
echo "size: $(stat -c %s "$DEST_APK") bytes"
if [ "$SHA_FILE" -eq 1 ]; then
    ( cd "$OUT_DIR" && sha256sum "$NAME" | tee "$NAME.sha256" )
else
    sha256sum "$DEST_APK"
fi
