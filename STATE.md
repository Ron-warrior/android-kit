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

All four apps call android-kit pinned at
`30e07d3529932f73fcf9513293df6d32c514d463`:

- **rusk** (final head `220497d`): `scripts/android-kit.sh` fetches/caches the
  pinned kit; `scripts/build_android.sh` calls
  `apk-build.sh --app rusk --rust-lib rusk --api 26 --mode release --out dist`;
  duplicate `apk-build.sh`, `apk-publish.sh`, `version.sh` and
  `LICENSE.android-kit` are deleted. `.github/workflows/check.yml` and
  `release-apk.yml` call the wrapper. `scripts/selftest.sh` passed with a local
  kit and a fresh pinned fetch; no Android SDK/NDK build was run here.
- **glint** (final head `8007b24`): `scripts/android-kit.sh` fetch/cache wrapper;
  `scripts/apk-build.sh` wraps kit build and keeps QNN staging local (API 29,
  `--engine`, `--prebuilt-jni`); `scripts/version.sh` and `apk-publish.sh`
  deleted. `scripts/selftest.sh` passed including fresh pinned fetch.
  `.github/workflows/build.yml` and `release.yml` use the kit signing and
  publish helpers.
- **PocoCast** (final head `2765854`): `scripts/android-kit.sh` fetch/cache
  wrapper; `.github/workflows/build.yml` calls it for build, version and
  publish (committed debug keystore, signing `none`); `scripts/bootstrap.sh`
  stays local. Wrapper tested against a fresh pinned archive (version 0.5.5,
  code 21); no SDK/Gradle build here.
- **Parashurama** (final head `817a84a`): `scripts/android-kit.sh`,
  `scripts/build-android.sh`, `scripts/publish-android.sh` (`--rust-lib
  parashurama --manifest-path native/Cargo.toml --abis arm64-v8a,x86_64
  --keystore-env RELEASE --out out`); Gradle accepts RELEASE_* and kit names;
  cached signing key and prerelease naming kept. A fake-toolchain test covered
  both ABIs, signing env mapping, APK + sha256 and publish; no real SDK/NDK
  build here.

## Commits

Pushed to main; see `git log --oneline` for the small topical commits. Final
head: `30e07d3529932f73fcf9513293df6d32c514d463` (reusable workflow added).
