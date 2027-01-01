# android-kit state

Updated: 2027-01-01 (round 6)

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

## Round 3 baseline revision and tests

Round 5 current revision is recorded in the Round 5 section below.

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

The patch-workflow push did not trigger push CI; the STATE update was later
pushed through GitHub integration. No CI run ID is recorded in this file for
that historical STATE head.

## Adopters and real CI proofs

### Round 3 re-pin (historical)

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
  CI was dispatched on the final `main`; that historical run's ID is not
  recorded in this file.
- **glint**: local `e35d093039b75b02560066150348f1f208e4e25d`; remote applied
  patch commit `d6672e90b70fb34ccf484665d741967eb1a2503d` (workflow commit
  `f3a3dce`). `scripts/android-kit.sh` pins `f979299...`; `build.yml` and
  `release.yml` add Gradle caching and call `release-readiness.sh` with
  expected target SDK 35 and certificate digest
  `9a06302f720baa40f7a7f554b9d11690178bc9182b1b56f92e1954a1918f3a33`.
  Local `cargo test --locked --workspace` and `scripts/selftest.sh` pass.
  Fresh `build` CI was dispatched on the final `main`; that historical run's ID
  is not recorded in this file.
- **PocoCast**: local `c6b9ef2509afc7d8c127ced19bed8ec01ca59b7d`; remote
  applied patch commit `97df7e3bf525dd5e0d484094cc4b5d68f7a9feb5` (workflow
  commit `65cf78b`). `scripts/android-kit.sh` pins `f979299...`; `build.yml`
  has `actions/cache` Gradle caching, runs
  `scripts/android-kit.sh readiness ... --expected-target-sdk 33` and only
  publishes when `steps.readiness.outputs.new_release == 'true'`. Fresh
  `Build APK` CI was dispatched on the final `main` (fresh remote CI
  requirement); that historical run's ID is not recorded in this file.
- **Parashurama**: local `41c40947f735fcae1a3ea389dfef9ec35af548f0`; remote
  applied patch commit `fc20865b94f22170b9ac4bd30359af1e83e4bef7` (workflow
  commit `53fae16`). `scripts/android-kit.sh` and `.github/workflows/android.yml`
  checkout ref pin `f979299...`; `android.yml` has Cargo and Gradle caches and
  runs `release-readiness.sh --expected-target-sdk 36 ...` directly from the
  kit checkout. Fresh `Android APK` CI was dispatched on the final `main`;
  that historical run's ID is not recorded in this file.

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
  `e598e78...`). This STATE update was pushed through the GitHub integration
  on top of that revision. Because the STATE commit changes the head and the
  CI run cannot name its own commit, that historical STATE head and run ID are
  not recorded in this file; later entries below record newer kit heads and
  run IDs.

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

## Round 5 (2027-01-01)

- `README.md` Used by line (real repositories):
  `Used by: rusk, glint, PocoCast, Parashurama.`
- `CHANGELOG.md` has the Round 5 entry. Backward-compatible reusable-workflow
  additions:
  `gradle-version` (sets up Gradle via `gradle/actions/setup-gradle@v4` when
  non-empty), `pre-build` (shell hook after signing setup and before the APK
  build), `keystore-cache-key`/`keystore-cache-path` (keystore cache restored
  before decode/pre-build, so Parashurama reuses its cached signing key), and
  `checkout-ref` (optional app ref checkout). `engine-artifact-path` now
  resolves relative paths inside `.engine/` (for example `glint-android` ->
  `.engine/glint-android`) while preserving absolute and `.engine/` paths.
- `bin/apk-publish.sh` adds `--update-existing` to edit an existing release's
  supplied title/notes after clobbering its asset, so a rebuild of an existing
  version can refresh its release body. `tests/selftest.sh` covers the new flag
  and workflow inputs; local selftest passed all 14 checks and YAML validation
  passed 17/17. The kit CI workflow also accepts `workflow_dispatch`.
- Round 4 history above is kept intact.
- Round 5 actions and evidence:
  - Round 5 code + README `Used by` commit/head: `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`
    (adds the Round 5 workflow input changes and removes the temporary
    `.github/workflows/apply-patch.yml`; `README.md`, `CHANGELOG.md`,
    `bin/apk-publish.sh` and `tests/selftest.sh` were applied in the preceding
    commit `0b2f68bad7d0e121a53f21c1d5e976c51f24436a`).
  - Round 5 workflow/code head pinned by glint, PocoCast and Parashurama:
    `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2` (the Round 5 kit commit before
    this STATE update). The README `Used by` line landed in the preceding
    commit `0b2f68bad7d0e121a53f21c1d5e976c51f24436a`. Rusk remains on its
    Round 4 pin `b20b2594e8351e0a4d8c7d4d43c85984aae46186`.
  - Final workflow/code commit: `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`
    (Round 5 workflow inputs plus removal of the temporary
    `.github/workflows/apply-patch.yml`). Kit CI run on that commit:
    `53185144207` (conclusion: completed/success, on head
    `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`).
  - Final STATE commit follows separately on top of
    `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`, with its own observed CI run.
  - Kit revision of the verified Round 5 code/workflow head (recorded by
    this STATE update): `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`.
  - Kit CI run observed on `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`:
    `53185144207` (conclusion: `completed/success`).
  - Kit README `Used by` verification: all six remote files at
    `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2` (`.github/workflows/android-release.yml`,
    `.github/workflows/ci.yml`, `bin/apk-publish.sh`, `tests/selftest.sh`,
    `README.md`, `CHANGELOG.md`) match local `work/android-kit` copies
    byte-for-byte, and `.github/workflows/apply-patch.yml` returns HTTP 404;
    commit author and committer are both `Ron-warrior
    <101867299+Ron-warrior@users.noreply.github.com>`.
- Round 5 adoptions:
  - **glint**: `build.yml` and `release.yml` now call the android-kit reusable
    workflow at pinned revision `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`; glint's Gradle
    project wrappers use the kit scripts, engine job and ai-wire stay
    unchanged, and version `0.3.6` / `versionCode` 9 is rebuilt without a bump.
    Release publish uses `apk-publish.sh --update-existing` to update the
    v0.3.6 asset and notes. Round 5 release rebuild run `53187678182`
    (`completed/success`) produced APK `glint-0.3.6.apk`, size `42206425`,
    SHA-256
    `d9290ee430950fadd9e9c722dbb9960b4972f2d6332b4474675cc83bea0bc5e7`;
    release id `504583546` was updated in place at `2027-01-01T19:31:54Z`,
    single asset id `985497034` `glint-0.3.6.apk` size `42206425` updated
    `19:31:53Z`, title `Glint v0.3.6`, version remains
    `0.3.6`/`versionCode 9`. Push `build.yml` fix commit
    `19f933f50bdff4e9e116afb1ccdb42d7494d604c` changed `permissions` to
    `contents: write` (the release workflow was not weakened); push `build`
    run `53205972860` completed success (`engine` + `apk / build`). Round 6
    commits `33d30f13af423a9ad2cfcfa5ed26b5e84cbd8550` (kit-check workflow) and
    `c2dfd9c013207690190de34ad4f7d51c29b8931a` (kit-pin script) make glint's
    final head `c2dfd9c013207690190de34ad4f7d51c29b8931a`: `build` run
    `53206820563` success (`engine` + `apk / build`) and `Kit check` run
    `53206820104` success (job `kit-check`).
  - **PocoCast**: `build.yml` now calls the android-kit reusable workflow; its
    `pre-build` hook runs `scripts/bootstrap.sh`, copies the committed
    `signing/debug.keystore` and runs `:airplay:testDebugUnitTest`; app
    AirPlay/casting code and Gradle signing config are unchanged. PocoCast head
    `af621e99c6aad285aa685c55992cfedce8f17b51`; `Build APK` CI run
    `53187681721` (conclusion: `completed/success`, run_number 56, single job
    `164705579625` success); AirPlay test result: pre-build step succeeded
    (bootstrap, debug keystore copy, `:airplay:testDebugUnitTest`); artifact
    `PocoCast-apk` id `18420188716`; publish step skipped because
    `allow-rebuild-current` gives `new_release=false`; release `v0.5.5`
    unchanged (release id `468115855` updated `2027-01-01T10:02:32Z`, single
    asset id `983037348` `PocoCast-0.5.5.apk` size `23783342`, digest
    `sha256:ecf73e054a523089e8c504a8bcbdbfe0eb20ed2f89dd5621b101407ee3327bce`).
    APK `PocoCast-0.5.5.apk` size `23783342`, SHA-256
    `27dd06cfab0670108c41fb4398f62ca33acd1f945be109b5967b36e1d4969c32`.
    Artifact downloaded via integration and unzipped: `PocoCast-0.5.5.apk`
    measured 23783342 bytes and its SHA-256 matched the `.sha256` file; the
    publish step was skipped and the `v0.5.5` release asset stayed unchanged
    (baseline digest `ecf73e05...`, size 23783342).
  - **Parashurama**: `android.yml` now calls the android-kit reusable workflow
    with `rust-lib: parashurama`, ABIs `arm64-v8a,x86_64`, API 26, platform and
    target SDK 36, build-tools `36.0.0`, NDK `27.2.12479018`, Gradle `8.11.1`, manifest
    `native/Cargo.toml`, and its cached signing key via
    `keystore-cache-key: parashurama-signing-key-v1` at
    `android/release.jks`; a separate publish job verifies both native ABIs in
    the APK and publishes the build-number prerelease. Parashurama head
    `309e1ebceffb70a36bd50bbdb25581b131a4baf2`; `Android APK` CI run
    `53188897768` (conclusion: `completed/success`, run_number 28, attempt 1;
    build job `164709409642` success); publish job `164710321075` in run
    `53188897768`; both native libs verified: that publish job's step
    `Check both ABIs and name the APK` succeeded under
    `set -euo pipefail`; it ran `unzip -l` then
    `grep -Fq 'lib/arm64-v8a/libparashurama.so'` and
    `grep -Fq 'lib/x86_64/libparashurama.so'`, so both libraries are present;
    log lists both `Parashurama-0.6.0.apk` and `Parashurama-build-28.apk` at
    `7500248` bytes;
    prerelease tag `build-28-1`, asset `Parashurama-build-28.apk`, size
    `7500248`; release id `506831705`, title `Parashurama build 28`,
    prerelease `true`, single asset id `985526220`, digest
    `sha256:0e7d2882c3c328c0cb1a6c4d39f021af5a9c367fcf14d979983a9763b9433833`,
    asset updated `2027-01-01T19:38:53Z`, release updated
    `2027-01-01T19:38:54Z`; signing key cache result: hit; Actions cache
    `parashurama-signing-key-v1` id `12932794830` ref `refs/heads/main` size
    `2744` created `2026-12-29T16:31:42.787674Z`, `last_accessed_at`
    `2027-01-01T19:37:52.304268Z` (restore step before pre-build in run
    `53188897768`), so existing `android/release.jks` was restored.
  - **rusk**: remains an adopter on its Round 4 workflow/pin; Round 5 cleanup
    fixed `android/README.md` wording (`An APK is attached`; `The same APK`
    removed) at commit `fc98daf4f8e54dbfaee272e8c9e421ecb281a34a` (parent
    `0e89d928608fcc68a24fd83570b123ace0d5f9f4` is the temporary patch workflow
    commit; the README was applied via that temporary patch workflow), and the
    temporary `.github/workflows/apply-patch.yml` was deleted in commit
    `c7d875dbbc6bb8ae5205d296961537fca4fe0530` (Round 5 head
    `c7d875dbbc6bb8ae5205d296961537fca4fe0530`). Workflow-run queries via
    GitHub integration: head `fc98daf4f8e54dbfaee272e8c9e421ecb281a34a` returned
    `total_count` 0 (its GITHUB_TOKEN push started no workflows); head
    `c7d875dbbc6bb8ae5205d296961537fca4fe0530` returned only `Check` run
    `53183831935` completed/success. No `Android APK` or `Attach APK to release`
    workflow ran. The latest release `v0.2.0` (release id
    `503164901`, updated `2027-01-01T17:38:16Z`) has a single unchanged asset id
    `984831706` `rusk-0.2.0.apk`, size `12382990`, updated
    `2027-01-01T16:58:38Z`, digest
    `sha256:a35106e3dc502ea17f29e93e9c513c8f8fdb352e0b16a9890f1142ee2f9ce1b3`,
    with no legacy `rusk-arm64.apk`; verified via GitHub integration after both
    cleanup commits. Both cleanup commits
    `fc98daf4f8e54dbfaee272e8c9e421ecb281a34a` and
    `c7d875dbbc6bb8ae5205d296961537fca4fe0530` have author and committer
    `Ron-warrior <101867299+Ron-warrior@users.noreply.github.com>`, verified
    via integration commit objects.

## Round 6 (2027-01-01)

- `README.md` Used by line now names the pinned adopter commits:
  `Used by: rusk at b20b2594e8351e0a4d8c7d4d43c85984aae46186, glint, PocoCast and Parashurama at 21bb9b7bbc22fde984e85f4a86c54d960ffb32e2.`
- README `Used by` commit: `68bbb702dd4439c974c3744a449d4d6ca1bbc4aa`; `CI` run
  `53207739058` completed `success`.
- Final head `e87bffc1f88aa4ca3724f048c0bc02e5d8386474` adds the CI `head` job
  that reports the current kit head commit; `CI` run `53208142011` completed
  `success` (`selftest` and `head` jobs both success).
- Rusk Round 6 commits: Android README build-step fix
  `056b23732867807b5446d241ad573919a78b4a4a`, kit-check workflow
  `f204a42f82d38c278211009f16fe0dc18489a1cd`, kit-pin script
  `0f1a4ecefd73ad00c76cbf1bf7c8bf9fee1179e6` (final Rusk head).
  - README commit `056b23732867807b5446d241ad573919a78b4a4a`: `Check` run
    `53206817889` completed `success`; `Android APK` run `53206818299`
    completed `success`; `Attach APK to release` run `53206818280` completed
    `success` (publish job success), which rebuilt and replaced release asset
    `rusk-0.2.0.apk` (size `12382990`, new digest
    `sha256:28cdb0d8f06d17624a39932bf7bb52856f7658c28aaaf614e8b8ad89afbfb144`,
    updated `2027-01-01T22:09:35Z`; release title and notes unchanged).
  - Final Rusk head `0f1a4ecefd73ad00c76cbf1bf7c8bf9fee1179e6`: `Check` run
    `53206826067` completed `success`; `Kit check` run `53206826103`
    completed `success` (job `kit-check`), which fetches android-kit at pinned
    commit `b20b2594e8351e0a4d8c7d4d43c85984aae46186`, verifies it, and runs
    `tests/selftest.sh` and `bin/apk-build.sh --help`; `scripts/kit-pin.sh`
    reports the pinned android-kit commit and ai-wire commit
    `ea478eebe43ff91a473d2a9781041c0081b43ecc`.
