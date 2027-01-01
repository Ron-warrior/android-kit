# android-kit state

Updated: 2027-01-01 (round 2)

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
  markdown summary with `--summary-file`. Added in code rev
  `49f73ba2f3302371f8f32758f92091394965f80a` (local
  `a209288b8e8f3de752752d3ebd398e3ae2d0ff3e`).
- `.github/workflows/android-release.yml`: reusable `workflow_call` workflow
  with SDK/NDK/Rust setup, keystore decoding from secrets, artifact upload,
  optional release publish, and version/apk/sha256 outputs.
- CI runs `tests/selftest.sh` on pushes and pull requests.

## Current revision and tests

Current remote kit code rev:
`49f73ba2f3302371f8f32758f92091394965f80a` (local `a209288`, commit
"Add shared apk-verify helper with fake-apksigner tests").

`bash tests/selftest.sh` passes on 2027-01-01 (Ubuntu 24.04, bash/coreutils
only; 13 `ok:` checks). It covers syntax, version parse/bump/set/check/Cargo
sync, keystore-from-env permissions/escaping/secret redaction/failures,
fake-toolchain apk builds (release rust-lib, debug engine, rust-bin, multi-ABI,
root Gradle project, missing NDK), base64 signing inside apk-build including
temp cleanup, apk-publish create/upload/defaults/failures with a stub `gh`,
apk-verify with a fake apksigner (V2 Signer and Signer #1 formats, newest
build-tools selection, expected digest mismatch, missing digest and missing
apksigner failures, markdown summary append), and workflow sanity checks. No
real Android SDK, JDK, Rust, Gradle or `gh` is used in the selftest.

The final `STATE.md` commit for this round is pushed through GitHub integration
and triggers a fresh push CI run on the final kit head (run ID and conclusion
recorded in the final report after observation). The apply-patch helper files
are removed from the repo (verified 404 at `49f73ba`), and public raw-file
checks confirm `bin/apk-verify.sh` and the updated selftest match local
`a209288`.

## Adopters and real CI proofs

### Round 2 re-pin (current)

All four adopters now pin android-kit at
`49f73ba2f3302371f8f32758f92091394965f80a`.

- **PocoCast**: local `a54ae74` ("Re-pin android-kit"), remote
  `a03134aa9ceb0a07d0fa6fcad9d951980443fbb3`. README and
  `scripts/android-kit.sh` updated; no new kit tool is allowlisted because its
  workflow uses only version/build/publish. Its existing round-1 CI proof below
  ran on the older kit rev; a fresh PocoCast CI run was not triggered for the
  re-pin because the patch used the workflow token.
- **Parashurama**: local `d9e957b`; remote workflow commit
  `6493427f3b98dfe66d5c7639b95624ef7308d0e9`. Includes the NDK fallback fix
  from invalid `ndk;27.2.12077973` to r27c `ndk;27.2.12479018` in the workflow
  and docs (`README.md`, `docs/04-BUILD-AND-SHIP.md`,
  `docs/06-NATIVE-STACK.md`), the workflow `android-kit` checkout ref re-pin,
  and the wrapper/README pin updates. CI run `53123053506` on `6493427`
  completed `success` (build, signing, APK naming, artifact upload and release
  publish passed).
- **rusk**: local `3a37f4801b7f1b84800cf32a1f63980976711b10`; remote
  `e59a66632e4c3b08cc7737e63e841c2821a4aa53`. `scripts/android-kit.sh` allows
  `apk-verify.sh`; `.github/workflows/android-apk.yml` calls
  `scripts/android-kit.sh apk-verify.sh`, writes a signing record artifact
  (`rusk-signing`) with apksigner lines and adds a small `signer` job that
  prints the signer certificate lines. `.github/workflows/check.yml` now uses
  `scripts/android-kit.sh version.sh check android/app/build.gradle --cargo
  Cargo.toml` instead of manual parsing. Local `cargo test --lib` passes
  (144 passed, 2 ignored); local selftest confirms the new kit pin and allowlist.
  `src/cloud.rs` also now uses `ai_wire::is_retryable_status`. Fresh push CI
  run `53123053894` on `e59a666` completed `success`; both jobs
  (`Build release APK` and `Report APK signer`) passed. The four
  `RUSK_KEYSTORE_*` repository secrets were generated and set for release
  signing. The signer job log shows `Verified using v2 scheme (APK Signature
  Scheme v2): true`, `Number of signers: 1`, `V2 Signer: certificate DN:
  CN=Rusk`, `V2 Signer: certificate SHA-256 digest:
  78a2af37778ff7de5194bc419e2db52f33e217add23016829ac253d8dc728003`,
  `V2 Signer: key algorithm: RSA`, `V2 Signer: key size (bits): 4096`, APK
  `dist/rusk-0.2.0.apk`, size 12,389,518 bytes, SHA-256
  `5eac98479eb1ec78b8f2c510bc47ffc232d5aae03044a5f24eed11ce583ea951`. The
  digest matches the generated release certificate. The same push `Check` run
  `53123053806` also completed `success`.
- **glint**: local `115121e954cfcd23a63bee6d8db8a77490dba1dc`; remote
  `56fc0d4fc81350ebcb8863a31fb7d4464fecb254`. Both `.github/workflows/build.yml`
  and `.github/workflows/release.yml` call the shared `apk-verify.sh` helper
  through `scripts/android-kit.sh`; glint keeps only its expected certificate
  digest `9a06302f720baa40f7a7f554b9d11690178bc9182b1b56f92e1954a1918f3a33`
  locally. Local `cargo test --release -p glint-core -p glint` passes (22 + 18
  = 40) and local selftest passes. Fresh push build run `53123053828` on
  `56fc0d4` completed `success` (engine tests, APK build/signing, shared
  `apk-verify.sh` signature check and artifact upload passed).

### Round 1 historical evidence (on older kit rev `30e07d35…`)

These proofs remain accurate for the older pinned revision
`30e07d3529932f73fcf9513293df6d32c514d463` (local selftest head `7e2cf55`);
they do not by themselves prove the round-2 code rev `49f73ba`.

- **PocoCast**: real CI run `53104564536` (`Build APK`, head `2765854`)
  succeeded; release `v0.5.5` asset `PocoCast-0.5.5.apk` is 23,783,342 bytes,
  SHA-256 `7aa473e45750ff1e599a441889371f5b37a99246056afeec19915dc641669154`.
- **glint**: real CI run `53109597784` (`build.yml` workflow_dispatch, head
  `f9d30e1`) succeeded: engine tests, build selftest, Android engine build,
  release signing key decode, APK build/signing, signature check and artifact
  upload all passed. APK artifact 14,594,203 bytes, SHA-256
  `e2234c98b8a953db40baa93ec047751c8c1736866d4ecf31e54b5ca8ac46d188`.
- **rusk**: workflow `.github/workflows/android-apk.yml` first proven in run
  `53109573713` on head `ff3852f`; job `Build release APK` passed including
  `Build the release APK through android-kit`, signature verification and
  artifact upload. The kit fell back to debug signing in that run because
  `RUSK_KEYSTORE_*` secrets were not set at that time.
- **Parashurama**: workflow `android.yml` fixed in
  `c28b5e7f9750deb71b8cefa0a9d83f5e9f3721ea` (local equivalent `63b9726`:
  explicit Rust targets, hardened NDK detection checking API 26 clang
  wrappers). Real CI run `53109574616` on head `c28b5e7` succeeded: release
  signing key restored, build, APK naming, upload and release publish all
  passed. Older duplicate run `53109482838` also succeeded.

## Commits

- Round 2 kit commit: `a209288` ("Add shared apk-verify helper with
  fake-apksigner tests"), pushed through the patch workflow and amended as
  remote `49f73ba2f3302371f8f32758f92091394965f80a`; it adds
  `bin/apk-verify.sh`, fake-`apksigner` selftests (13 `ok:` checks), README
  docs and updates this STATE's feature list.
- Round 1 kit commits: `7e2cf55` (selftests), `e274d32` (reusable workflow),
  `d22516b`, `7a3e985`; remote proof-time head `75b0f55`.
- The final round-2 `STATE.md` commit is pushed via GitHub integration so push
  CI runs on the final kit head (run ID and conclusion recorded in the final
  report after observation).
