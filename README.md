# android-kit

Shared Android build and release steps for the Android apps: rusk, glint,
PocoCast and Parashurama.

Every app has an `android/` Gradle project, builds an arm64 APK, names the
release file `<App>-<version>.apk`, and prints its SHA-256. This repo holds that
one set of scripts so a fix lands in all of them.

## What is in it

- `bin/version.sh` - read `versionName` or `versionCode` from `build.gradle` or `build.gradle.kts`.
- `bin/apk-build.sh` - optional Rust cross-compile for arm64-v8a (NDK), Gradle
  build (debug or release), copy the APK to `dist/<app>-<version>.apk`, print SHA-256.
- `bin/apk-publish.sh` - attach the APK to a GitHub release as `<App>-<version>.apk`.
- `tests/selftest.sh` - checks that need no Android tools.

## What does not belong here

- App code, Rust engine code, Gradle dependencies, keystores.
- Signing keys: they stay in each app's own repo.

## Use it

```
# Rust library + Gradle debug APK
bin/apk-build.sh --app rusk --rust-lib rusk --mode debug

# Kotlin-only release APK
bin/apk-build.sh --app PocoCast --mode release

# version bump check
bin/version.sh name android/app/build.gradle.kts

# publish
bin/apk-publish.sh --app PocoCast --version 0.5.5 --tag v0.5.5 --file dist/PocoCast-0.5.5.apk
```

Needs JDK 17, Android SDK and (for `--rust-lib`) the Rust target
`aarch64-linux-android` plus the NDK. Tool folders default to
`/tmp/tools/{jdk,android-sdk,ndk}`; override `JAVA_HOME`, `ANDROID_HOME`,
`ANDROID_NDK_HOME`. Run from the project root. The NDK API level is 26 by
default (`--api N` to change).

## Status

- rusk: not adopted yet. Its `scripts/build_android.sh` does the same steps.
- glint: not adopted yet.
- PocoCast: not adopted yet. Its CI uses the same release naming and asset upload.
- Parashurama: not adopted yet.
- `apk-build.sh` and `apk-publish.sh` passed syntax checks and `--help`; their
  first real builds run in the app repos, which have the Android tools.
