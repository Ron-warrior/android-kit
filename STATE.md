# android-kit state

Updated: 2027-01-02 (round 11)

## What it does

Shared Android build and release pipeline for rusk, glint, PocoCast and
Parashurama:

- `bin/version.sh`: read `versionName`/`versionCode` from Groovy or Kotlin
  Gradle files; `bump patch|minor|major` or `set X.Y.Z[.W]` while keeping style
  and incrementing `versionCode`; `--code N` sets an exact `versionCode` and
  `--no-code` leaves it; `--cargo Cargo.toml` syncs the package version;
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
  `<App>-<version>.apk`, title/notes/draft/prerelease options, `--update-existing`,
  `--target REF` (new tag targets the built commit), SHA-256 print.
- `bin/apk-verify.sh`: locate `apksigner` in the newest SDK build-tools folder,
  run `verify --verbose --print-certs`, read `V2 Signer:` or `Signer #1`
  certificate SHA-256 digests (colons/case normalized), optionally fail on an
  expected digest mismatch, print size/SHA-256 and append an `### APK artifact`
  markdown summary with `--summary-file`.
- `bin/release-readiness.sh`: verifies APK signature/certificate, targetSdk
  policy and versionCode progression against the last release tag or explicit
  code.
- `.github/workflows/android-release.yml`: reusable `workflow_call` workflow
  with SDK/NDK/Rust setup, keystore decoding from secrets, optional
  `auto-version` stamping (`<versionName>.<github.run_number>`,
  `versionCode = base * 1000000 + run_number`), caching, APK build, optional
  `post-build` checks, release readiness, artifact upload in a read-only
  `build` job, and a separate `publish` job (`contents: write`, `main` only)
  that checks out the exact built commit, verifies the downloaded APK matches
  the build metadata SHA-256 and size, attaches the APK to a release whose tag
  targets that commit, and writes provenance (commit, run, version, asset,
  size, SHA-256) into the release body. Outputs `version`, `version_code`,
  `apk`, `sha256`, `size`, `commit` and `new_release`.
- `.github/workflows/kit-check.yml`: reusable check that accepts a tag pin
  (`kit_ref`, for example `v0.2.0`) or a 40-character commit pin (`kit_commit`),
  validates the pin, checks out android-kit and verifies the checkout.
- `.github/workflows/release-sync.yml` and `bin/release-sync.sh`: shared
  read-only release sync guard for app and kit mode.
- `.github/workflows/kit-release-sync.yml`: six-hour kit guard for tag `v0.2.0`.
- CI runs `tests/selftest.sh` on pushes and pull requests.

## Current revision and tests

Current release: `v0.2.0`, tag target
`7eda716a0187f5f9635f55bb82f564a25862c7a1`; CI run `53239488801` is green.
Adopters and current pins are in `docs/ADOPT.md`. `RELEASES.md` lists the
version history. `bash tests/selftest.sh` runs the kit self-tests.

## Earlier rounds

Earlier rounds are recorded in git history and the Round 1-10 reports. The
guard checks that tag `v0.2.0` still targets its kit-check pin commit.
