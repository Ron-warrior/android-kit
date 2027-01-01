# Changelog

Notable changes to android-kit, by round.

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

- Initial kit: `bin/version.sh`, `bin/apk-build.sh`,
  `bin/keystore-from-env.sh`, `bin/apk-publish.sh`, reusable
  `.github/workflows/android-release.yml`, selftest and README.
