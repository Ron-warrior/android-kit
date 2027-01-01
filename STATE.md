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
- `bin/apk-verify.sh`: locate `apksigner` in the newest SDK build-tools folder,
  run `verify --verbose --print-certs`, read `V2 Signer:` or `Signer #1`
  certificate SHA-256 digests (colons/case normalized), optionally fail on an
  expected digest mismatch, print size/SHA-256 and append an `### APK artifact`
  markdown summary with `--summary-file`.
- `.github/workflows/android-release.yml`: reusable `workflow_call` workflow
  with SDK/NDK/Rust setup, keystore decoding from secrets, artifact upload,
  optional release publish, and version/apk/sha256 outputs.
- CI runs `tests/selftest.sh`.

## Tests

`bash tests/selftest.sh` passes on 2027-01-01 (Ubuntu 24.04, bash/coreutils
only; 13 `ok:` checks). It covers syntax, version parse/bump/set/check/Cargo
sync, keystore-from-env permissions/escaping/secret redaction/failures,
fake-toolchain apk builds (release rust-lib, debug engine, rust-bin, multi-ABI,
root Gradle project, missing NDK), base64 signing inside apk-build including
temp cleanup, apk-publish create/upload/defaults/failures with a stub `gh`,
apk-verify with a fake apksigner (V2 Signer and Signer #1 formats, newest
build-tools selection, expected digest mismatch, missing digest and missing
apksigner failures, markdown summary append), and workflow sanity checks. No real Android SDK, JDK, Rust, Gradle or `gh` is used
here; the real CI proofs below exercise the kit at pinned revision
`30e07d3529932f73fcf9513293df6d32c514d463` (remote kit head `75b0f55`; local
selftest head `7e2cf55`).

## Adopters and real CI proofs

- **PocoCast**: pinned at `30e07d3529932f73fcf9513293df6d32c514d463`. Real CI
  run `53104564536` (`Build APK`, head `2765854`) succeeded; release `v0.5.5`
  asset `PocoCast-0.5.5.apk` is 23,783,342 bytes, SHA-256
  `7aa473e45750ff1e599a441889371f5b37a99246056afeec19915dc641669154`.
  No adopter changes were needed.
- **glint**: pinned at `30e07d3529932f73fcf9513293df6d32c514d463`. Real CI run
  `53109597784` (`build.yml` workflow_dispatch, head `f9d30e1`) succeeded:
  engine tests, build selftest, Android engine build, release signing key
  decode, APK build/signing, signature check and artifact upload all passed.
  APK artifact is 14,594,203 bytes (SHA-256
  `e2234c98b8a953db40baa93ec047751c8c1736866d4ecf31e54b5ca8ac46d188`). Full glint tests
  pass after fixing the pre-existing tune test: 22 glint-core + 18 glint tests
  pass (local commit `6a25b61`, pushed as `f9d30e1`). No workflow changes were
  needed.
- **rusk**: `.github/workflows/android-apk.yml` added in
  `ff3852fb35a4b00b0ba6a359ae7c4178a9b443b3` (docs updated for the workflow).
  Real CI run `53109573713` on head `ff3852f` completed `success`;
  job `Build release APK` passed, including `Build the release APK through
  android-kit`, `Verify the APK signature and record size and SHA-256`, and
  `Upload the APK artifact`. When `RUSK_KEYSTORE_*` secrets are unset, the kit
  falls back to debug signing; the run's `apksigner verify` step passed (valid
  signature) and the `dist/rusk-0.2.0.apk` artifact was uploaded. Release-key
  signing is not proven and needs Rohan to set the
  `RUSK_KEYSTORE_BASE64`/password/alias/key-password secrets.
- **Parashurama**: workflow `android.yml` fixed in
  `c28b5e7f9750deb71b8cefa0a9d83f5e9f3721ea` (local equivalent `63b9726`:
  explicit Rust targets, hardened NDK detection checking API 26 clang wrappers).
  Real CI run `53109574616` on head `c28b5e7` completed `success`:
  release signing key restored, `Build the APK`, `Name the APK`, `Upload the
  APK` and `Publish a release with the APK` all passed (release-signed APK
  published). An older duplicate run `53109482838` (docs push, pre-fix
  workflow) also completed `success`.

## Commits

Small topical commits are listed by `git log --oneline`; kit code was unchanged
in the 2027-01-01 proof round (`30e07d3529932f73fcf9513293df6d32c514d463`
pinned by adopters; proof-time remote kit head `75b0f55`, local selftest head
`7e2cf55`).
