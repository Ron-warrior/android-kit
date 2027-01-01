# android-kit state

Updated: 2027-01-01

## What it does

Shared Android build and release pipeline for rusk, glint, PocoCast and
Parashurama:

- `bin/version.sh`: read `versionName`/`versionCode` from Groovy or Kotlin
  Gradle files; `bump patch|minor|major` or `set X.Y.Z` while keeping style and
  incrementing `versionCode`; `--cargo Cargo.toml` syncs the package version;
  `check` fails on a Cargo/Gradle version mismatch.
- `bin/apk-build.sh`: Rust NDK cross-compile for `--rust-lib` or `--rust-bin`
  (arm64-v8a and x86_64), prebuilt `--engine` or `--prebuilt-jni`, Gradle
  debug/release with `gradlew` or `gradle`, Gradle projects in `android/` or the
  repo root, release signing from `<PREFIX>_KEYSTORE_BASE64` decoded to a
  temporary 600 file (base64 variable unset before Gradle), APK naming
  `<App>-<version>.apk` (release) and `<App>-<version>-debug.apk` (debug),
  `.sha256` file and printed size/SHA-256.
- `bin/keystore-from-env.sh`: base64 decode with validation, mode-600 keystore
  and env file, shell/github formats, extra env prefixes for app Gradle files,
  custom variable names, no secret output.
- `bin/apk-publish.sh`: `gh` release create/upload `--clobber`, asset
  `<App>-<version>.apk`, title/notes/draft/prerelease options, SHA-256 print.
- `.github/workflows/android-release.yml`: reusable `workflow_call` workflow
  with SDK/NDK/Rust setup, keystore decoding from secrets, artifact upload,
  optional release publish, and version/apk/sha256 outputs.
- CI runs `tests/selftest.sh`.

## Tests

`bash tests/selftest.sh` passes on 2027-01-01 (Ubuntu 24.04, bash/coreutils
only). It covers syntax, version parse/bump/set/check/Cargo sync,
keystore-from-env permissions/escaping/secret redaction/failures, fake-toolchain
apk builds (release rust-lib, debug engine, rust-bin, multi-ABI, root Gradle
project, missing NDK), base64 signing inside apk-build including temp cleanup,
apk-publish create/upload/defaults/failures with a stub `gh`, and workflow
sanity checks. No real Android SDK, JDK, Rust, Gradle or `gh` is used here.

## Adopters

Adoption tasks for rusk, glint, PocoCast and Parashurama are next; each app
should call the kit at a pinned commit instead of hosting copies and use
`android-release.yml@<pin>` in CI.

## Commits

Small topical commits are listed by `git log --oneline`.
