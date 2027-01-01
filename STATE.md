# android-kit state

Updated: 2027-01-01 (round 4)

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
  and env file, shell/github formats, extra env prefixes, no secret output.
- `bin/apk-publish.sh`: `gh` release create/upload `--clobber`, asset
  `<App>-<version>.apk`, title/notes/draft/prerelease options, SHA-256 print.
- `bin/apk-verify.sh`: locate `apksigner` in newest build-tools, verify and
  print signer certificate digest, optional expected digest check, summary file.
- **round 3 `bin/release-readiness.sh`**: release readiness gate that checks
  the signing certificate is present (and matches `--expected-cert-sha256`
  when given), the APK is valid and verified via `apk-verify.sh`, `versionCode`
  is higher than the last release tag version (or same version allowed with
  `--allow-rebuild-current`, else `--first-release`), and target SDK meets the
  expected/minimum target (`--expected-target-sdk`, `--min-target-sdk`). It
  writes a Markdown summary, GitHub outputs including `new_release=true|false`,
  and fails with a clear reason.
- **round 3 `.github/workflows/android-release.yml`**: reusable
  `workflow_call` workflow with SDK/NDK/Rust setup, Gradle caching hooks,
  keystore decoding from secrets, readiness gate enabled by default
  (`min-target-sdk: "33"`), artifact upload, and release publish gated on
  readiness unless readiness is explicitly disabled.
- Adopter workflows use `actions/cache` for Gradle (`~/.gradle/caches`,
  `~/.gradle/wrapper`) and `Swatinem/rust-cache` for Cargo.
- CI runs `tests/selftest.sh` on pushes and pull requests.

## Current revision and tests

Round 3 remote kit code rev:
`f979299909a5bfa73f4440910aeff7172e909261` (local `20fcd50`). Remote
reusable workflow commit:
`e598e78b18b7c5af5fd93b0703929ed5335c7b93` (local workflow commit `69e1ea2`).
Kit CI run `53155501886` passed on `e598e78`.

`bash tests/selftest.sh` passes on 2027-01-01 (Ubuntu 24.04, bash/coreutils
only) and includes `release-readiness`, `reusable workflow`, version
parse/bump/set/check/Cargo sync, keystore-from-env permissions/escaping/secret
redaction/failures, fake-toolchain apk builds, apk-publish and apk-verify
cases. No real Android SDK, JDK, Rust, Gradle or `gh` is used in the selftest.

The patch-workflow push did not trigger push CI, so this STATE update is
pushed through the GitHub integration and starts a fresh CI run on the final
kit head; its run ID and conclusion are recorded in the final report.

## Adopters and real CI proofs

### Round 3 re-pin (current)

All four adopters now pin `f979299909a5bfa73f4440910aeff7172e909261`.

- **rusk**: local `19e4e86c3a511717b3379764b5348ed6859c3e21`; remote applied
  patch commit `301a06aa26b88178c1ba7664530b7071572298ba` (workflow commit
  `d755dff`). `scripts/android-kit.sh` pins `f979299...`. `android-apk.yml`
  uses Gradle and Rust caches, builds a fresh signed APK via
  `scripts/build_android.sh`, verifies it with
  `apk-verify.sh --expected-cert-sha256 78a2af...728003` and runs
  `release-readiness.sh --expected-target-sdk 34 ...`. `release-apk.yml` also
  builds fresh, verifies the release certificate and runs readiness before
  uploading. Local `cargo test --release --locked --workspace` passes
  (145 passed, 2 ignored) and `scripts/selftest.sh` passes. Fresh `Android APK`
  CI was dispatched on the final `main`; result in final report.
- **glint**: local `e35d093039b75b02560066150348f1f208e4e25d`; remote applied
  patch commit `d6672e90b70fb34ccf484665d741967eb1a2503d` (workflow commit
  `f3a3dce`). `scripts/android-kit.sh` pins `f979299...`; `build.yml` and
  `release.yml` add Gradle caching and call `release-readiness.sh` with
  expected target SDK 35 and certificate digest
  `9a06302f720baa40f7a7f554b9d11690178bc9182b1b56f92e1954a1918f3a33`.
  Local `cargo test --locked --workspace` and `scripts/selftest.sh` pass.
  Fresh `build` CI was dispatched on the final `main`; result in final report.
- **PocoCast**: local `c6b9ef2509afc7d8c127ced19bed8ec01ca59b7d`; remote
  applied patch commit `97df7e3bf525dd5e0d484094cc4b5d68f7a9feb5` (workflow
  commit `65cf78b`). `scripts/android-kit.sh` pins `f979299...`; `build.yml`
  has `actions/cache` Gradle caching, runs
  `scripts/android-kit.sh readiness ... --expected-target-sdk 33` and only
  publishes when `steps.readiness.outputs.new_release == 'true'`. Fresh
  `Build APK` CI was dispatched on the final `main` (fresh remote CI
  requirement); result in final report.
- **Parashurama**: local `41c40947f735fcae1a3ea389dfef9ec35af548f0`; remote
  applied patch commit `fc20865b94f22170b9ac4bd30359af1e83e4bef7` (workflow
  commit `53fae16`). `scripts/android-kit.sh` and `.github/workflows/android.yml`
  checkout ref pin `f979299...`; `android.yml` has Cargo and Gradle caches and
  runs `release-readiness.sh --expected-target-sdk 36 ...` directly from the
  kit checkout. Fresh `Android APK` CI was dispatched on the final `main`;
  result in final report.

### Round 2 / round 1 historical evidence (older kit revs)

- Round 2 kit rev `49f73ba...`: PocoCast CI `53104564536` (round 1, rev
  `30e07d3...`), Parashurama `53123053506`, rusk `53123053894` (signed APK,
  signer cert SHA-256 `78a2af...728003`, APK 12,389,518 bytes), glint
  `53123053828`.
- Round 1 glint CI `53109597784`, rusk `53109573713`, Parashurama
  `53109574616`.

## Commits

- Round 3 kit commit: `f979299909a5bfa73f4440910aeff7172e909261` (local
  `20fcd50`) - `bin/release-readiness.sh`, cache/readiness workflow, selftest
  and README updates. Local workflow commit `69e1ea2`.
- Round 2 kit commit: `49f73ba2f3302371f8f32758f92091394965f80a` - shared
  `apk-verify.sh` and fake-apksigner selftests.
- Round 1 kit commits: `7e2cf55`, `e274d32`, `d22516b`, `7a3e985`.

## Round 4 (2027-01-01)

- Docs commit: `b20b2594e8351e0a4d8c7d4d43c85984aae46186` (local equivalent
  `5cae9a0`), documentation Round 4 on top of kit code rev
  `f979299909a5bfa73f4440910aeff7172e909261` and reusable workflow commit
  `e598e78b18b7c5af5fd93b0703929ed5335c7b93`; adds the short "Use this in 3
  steps" section to `README.md` and `CHANGELOG.md`.
- Adopter: Rusk replaced its hand-rolled Android build and setup steps with the
  shared reusable `android-release.yml` workflow and kit scripts. Its
  `android-apk.yml` and `release-apk.yml` call the reusable workflow at the
  pinned kit ref; the release publish job uses `apk-verify.sh`,
  `release-readiness.sh` and `apk-publish.sh` in place for a rebuild of
  `v0.2.0`; `vm-ui-test.sh` and `ui-proof.sh` build through
  `scripts/build_android.sh`.
- Rusk keeps version `0.2.0` (`versionCode` 2), signer certificate SHA-256
  `78a2af37778ff7de5194bc419e2db52f33e217add23016829ac253d8dc728003`,
  and asset `rusk-0.2.0.apk`.
- Local checks: `bash tests/selftest.sh` passed all 14 checks;
  Rusk selftest/version checks passed (`version 0.2.0 matches Cargo.toml`);
  YAML validation passed 17/17. Real APK rebuild and release publish need
  GitHub CI (no Android SDK/JDK/NDK here).
- Final Round 4 kit revision before this STATE commit:
  `b20b2594e8351e0a4d8c7d4d43c85984aae46186` (the README and CHANGELOG
  Round 4 docs commit on top of kit code `f979299...` and workflow commit
  `e598e78...`). This STATE update is pushed through the GitHub integration
  on top of that revision. Because the STATE commit changes the head and the
  CI run cannot name its own commit, the final STATE head SHA and the CI run
  ID/conclusion on that head are recorded in the Round 4 report rather than
  in this file.

## Adoption (Round 4)

- Rusk pins android-kit at
  `b20b2594e8351e0a4d8c7d4d43c85984aae46186` in `scripts/android-kit.sh`,
  both Rusk workflows and docs.
- Rusk fresh CI:
  - `Android APK` run `53168699832` completed success on commit
    `978a4d9ef10bd954df8b96c7283130ae474ff478`.
  - `Attach APK to release` run `53169248565` completed success on commit
    `9ec73c4ccc40c3778b246a4da76692a84cc2087a`; rebuilt and replaced asset
    `rusk-0.2.0.apk` on release `v0.2.0`.
