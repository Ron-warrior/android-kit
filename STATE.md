# android-kit state

Updated: 2027-01-02 (round 9)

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
- CI runs `tests/selftest.sh` on pushes and pull requests.

## Current revision and tests

Round 9 code + test commits:
`403d0b9f87aae351ada41d60839ba4fd1d850495` (workflow/version/publish),
`48a7ac966530d637fc9a499d340652f1859ab2d2` (selftest),
`511faeb67a4b0f30d563d162653c9062029d504f` (restored executable mode on
`bin/version.sh` and `bin/apk-publish.sh`) and
`d06b449f226b9bdf399850695674f10378fd8f85` (upload only the exact APK, verify
its digest before publishing, derive the asset name from app and version).
All four apps pin `d06b449f226b9bdf399850695674f10378fd8f85`.

`bash tests/selftest.sh` passes locally (14 `ok:` checks), including
four-part `set --code`, `--target` on publish, no `--target` on edit, and
workflow assertions for auto-version, post-build, separate publish job,
main-only publish and `--target "$COMMIT"`.

## Round 9 app pins and heads

- rusk `main` `f521aea85c077798840155bc1d65ec931097cca2`: single
  `android-apk.yml` on push main/workflow_dispatch, auto-version, publish on
  main; `release-apk.yml` deleted; kit pin, kit-check updated.
- glint `main` `848c85576747996be66be267e0d3240655897ae3`: `build.yml` on push
  main/workflow_dispatch, auto-version, publish on main; `release.yml` and
  `publish.yml` deleted; kit pin and kit-check updated.
- PocoCast `main` `dfb60aaab23afec0abfc9d1590b8abc626977478`: `build.yml` on push
  main/workflow_dispatch, auto-version, publish on main; kit pin updated.
- Parashurama `main` `2bdda5714274a50e22037cd3a6e064bdfbb3c5ab`: `android.yml`
  on push main/workflow_dispatch, auto-version, post-build ABI check, publish
  on main as prerelease targeting the built commit; kit pin updated.

## Historical state

Earlier rounds are recorded in git history and the Round 1-8 reports. The
kit's `v0.1.0` tag remains at the Round 8 kit-check workflow commit; adopters
call `kit-check.yml@v0.1.0` with `kit_commit` set to the Round 9 pin above.
