# Changelog

Notable changes to android-kit, by round.

## Round 9 - 2027-01-02

- Reusable workflow: added `auto-version` (stamps `<versionName>.<run_number>`
  and `versionCode = base * 1000000 + run_number`), `post-build` checks and
  outputs `version_code`, `size` and `commit`.
- Split build and publish into separate jobs: `build` has `contents: read`;
  `publish` has `contents: write`, runs only on `main`, checks out the exact
  built commit, attaches the APK to a release tag targeting that commit, and
  always appends a `Build provenance` block with commit, run, version, asset,
  size and SHA-256. Notes files can use `@VERSION@`, `@COMMIT_SHA@`,
  `@APK_SIZE@`, `@APK_SHA256@` and `@RUN_ID@`.
- `apk-publish.sh`: added `--target REF` (passed to `gh release create`).
- `version.sh`: `set` accepts four-part versions and `--code N`.
- Restored executable mode (`100755`) on `bin/version.sh` and
  `bin/apk-publish.sh` in `511faeb67a4b0f30d563d162653c9062029d504f`.
- Workflow `d06b449f226b9bdf399850695674f10378fd8f85`: upload only the exact
  built APK and its `.sha256` file, verify the downloaded APK's SHA-256 and
  size against the build metadata before publishing, derive the provenance
  asset name from the app and version instead of a masked job output, and
  select the exact APK file to publish. This fixes rusk uploading a tracked
  older `dist/rusk-0.2.0.apk` and empty asset names in rusk/glint bodies.
- All four apps re-pinned to `d06b449f226b9bdf399850695674f10378fd8f85` and
  publish on every push to `main`.

## Round 5 - 2027-01-01

- Reusable workflow: added `gradle-version` (sets up Gradle with
  `gradle/actions/setup-gradle`), `pre-build` (app hook before the APK build),
  `keystore-cache-key`/`keystore-cache-path` (cached signing keystore) and
  `checkout-ref` (app ref to check out). All inputs default to empty and are
  backwards compatible.
- Fixed `engine-artifact-path` to resolve relative paths inside `.engine/`
  (for example `glint-android` -> `.engine/glint-android`).
- `apk-publish.sh`: added `--update-existing` to also edit an existing
  release's title and notes after replacing its asset.
- Selftest covers `--update-existing` and the new workflow inputs.

## Round 4 - 2027-01-01

- Rusk replaced its hand-rolled Android build and setup steps with the shared
  reusable workflow and kit scripts; verification, release readiness and
  publishing stay in a small follow-up job for rebuilds of an existing release.
- Documentation: added the "Use this in 3 steps" adoption section to
  `README.md` and this `CHANGELOG.md`.

## Round 3 - 2027-01-01

- Added `bin/release-readiness.sh` to check the signing certificate and APK
  verification, `versionCode` against the last release, and target SDK.
- Added Gradle and Cargo caching plus the readiness gate to the reusable
  `android-release.yml` workflow; publishing now waits for a new release.
- Re-pinned rusk, glint, PocoCast and Parashurama and proved them with fresh
  remote CI runs.

## Round 2 - 2027-01-01

- Added `bin/apk-verify.sh` with expected signer certificate SHA-256 checks,
  markdown summaries and fake-apksigner tests.

## Round 1 - 2027-01-01

- Initial kit: `bin/version.sh`, `bin/apk-build.sh`, `bin/keystore-from-env.sh`,
  `bin/apk-publish.sh`, reusable
  `.github/workflows/android-release.yml`, selftest and README.
