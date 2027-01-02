# android-kit state

Updated: 2027-01-02 (round 16)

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
  (`kit_ref`, for example `v0.4.0`) or a 40-character commit pin (`kit_commit`),
  validates the pin against the newest kit tag line, checks out android-kit and
  verifies the checkout.
- `.github/workflows/release-sync.yml` and `bin/release-sync.sh`: shared
  read-only release sync guard for app and kit mode.
- `.github/workflows/kit-release-sync.yml`: six-hour kit guard for tag `v0.4.0`.
- `tools/kit-upgrade.sh`: one-command pin upgrade with `--check` and `--help`;
  rewrites the pin file, pin script, callers and README, prints the diff.
- `tools/kit-doctor.sh`: table of app, pinned kit version, newest kit version,
  behind/current, and pin script/caller agreement for a folder of app
  checkouts; `--check` exits non-zero when any app is behind or out of sync.
- CI runs `tests/selftest.sh` on pushes and pull requests.

## Current revision and tests

Current release: `v0.4.0`, annotated tag object
`e64d44446037e4dfa4e4d2254b1ea7e73a0d18af` on tag target
`c3a6c9bc2ed94d29e99ae6a99fa5017e255fd589`; tag-head CI run `53264884189` is
green.
Adopters and current pins are in `docs/ADOPT.md`. `RELEASES.md` lists the
version history. `bash tests/selftest.sh` runs the kit self-tests.

## Earlier rounds

Earlier rounds are recorded in git history and the Round 1-10 reports. The
kit guard checks that tag `v0.4.0` still targets its tag commit.

## Round 13 (2027-01-02)

- `.github/workflows/kit-check.yml` now resolves the pinned ref and the
  newest kit tag (`sort -V`). It fails loudly on an unknown pinned tag and
  when the pin's major.minor line differs from the newest kit tag line; the
  error names both the pinned ref and the newest kit tag. Examples:
  `pinned ref v0.1.0 is far behind newest kit tag v0.2.0 (pinned line v0.1, newest line v0.2); upgrade with docs/UPGRADE.md`
  and `unknown android-kit pinned ref v9.9.9 is not a known tag; newest kit tag is v0.2.0`.
- `docs/UPGRADE.md` added with the exact three upgrade steps and the build
  check for adopters.
- Round 13 code commits: `5d73ec3c14355f759bb1d1adadc89954241a431f`
  (`docs/UPGRADE.md`) and `73209b76296d48747a06fa6612f08122103dcb3f`
  (`kit-check.yml` version guard).
- Green runs on `73209b7`: CI `53249631831` success; `kit-check.yml` on
  `main` `53249819159` success.
- Failure proof runs on deleted test branch `test/kit-version-guard` at
  `73209b7`: old pin `v0.1.0` run `53249834788` failure; unknown pin
  `v9.9.9` run `53249834582` failure.
- Round 13 closed with adopters still on `v0.2.0`; Round 14 cut `v0.3.0` and
  moved every adopter onto it.

## Round 14 (2027-01-02)

- Cut annotated tag `v0.3.0` (tag object
  `a1da65643fc285b3f6440510bd1423adab571f4f`) on commit
  `20c00c867ec26fcbdc9c8e47d6706c08bb8f9668`, which holds the kit-check
  version guard, `docs/UPGRADE.md` and `TEMPLATE.md`. GitHub release `v0.3.0`
  (id `507263055`) has no assets. Tag-head CI run `53251206797` is green.
- Release notes list changes since `v0.2.0`, the exact three-line caller
  snippet, the head commit, the green CI run, and the note that the guard now
  fails an app stuck on an old tag line.
- Adopters moved to `v0.3.0`: rusk `6ed696fc8245459d68221bb986dd521985d21df1`,
  glint `5f5f141255f0cdb65a9e4e8b6940ae3b39d99e46`, PocoCast
  `9f468d4f7b798b099a3a1cbb38009da2c415deaf`, Parashurama
  `1f9af028f4724f85c6d0f28ce7d0e89bfd4e65ef`.
  - rusk: Kit check `53254609142` green; Build and publish release APK
    `53254608985` green; Check `53254608607` green; release-sync guard
    `53255323847` green (release `v0.2.0.17` built from `6ed696f`).
  - glint: Kit check `53254609213` green; build `53254609279` green;
    release-sync guard `53255153917` green (release `v0.3.6.72` built from
    `5f5f141`).
  - PocoCast: Kit check `53254609555` green; Build APK `53254609459` green;
    release-sync guard `53255153373` green (release `v0.5.5.67` built from
    `9f468d4`).
  - Parashurama: Kit check `53254609391` green; apk `53254609462` green;
    release-sync guard `53255172619` green (release `v0.6.0.37` built from
    `1f9af02`).
  - Kit-check logs show `Uses:
    Ron-warrior/android-kit/.github/workflows/kit-check.yml@refs/tags/v0.3.0`,
    `pinned android-kit tag: v0.3.0`, and checked-out commit
    `20c00c867ec26fcbdc9c8e47d6706c08bb8f9668`.
- Guard bite proof: temporary branch `r14-guard-bite` in glint (commit
  `6cc9a76218a721301d46ff2894c63a7a4b3f7348`) set the pin back to `v0.2.0`;
  Kit check run `53254996644` failed with the version error (`android-kit
  pinned ref v0.2.0 is far behind newest kit tag v0.3.0 (pinned line v0.2,
  newest line v0.3); upgrade with docs/UPGRADE.md`). Branch deleted.
- Updated `docs/ADOPT.md`, `RELEASES.md` and this `STATE.md` for `v0.3.0`.

## Round 15 (2027-01-02)

- Added `tools/kit-upgrade.sh` (POSIX shell, no new dependencies): takes an
  app repo folder and target kit ref (newest tag by default), finds the pin
  in the pin file and pin script, rewrites the pin file, pin script default,
  kit-check caller ref, release-sync caller ref and README Kits line, prints
  a short diff, lists existing tags and refuses unknown targets, and supports
  `--check` (changes nothing, exits non-zero when behind) and `--help`.
  Covered in `tests/selftest.sh`.
- Split the oversized android-kit selftest body into
  `tests/selftest.d/{10-basics,20-toolchains,30-release,40-readiness-workflow}.sh`;
  `tests/selftest.sh` sources them and then runs the kit-upgrade test block.
  Local `bash tests/selftest.sh` passes.
- Added identical `docs/KITS-INDEX.md` (blob
  `2c064bc1f0616cdb10d166c9979c362f4ae86208`) and the README
  "One-command upgrade" section.
- Pass 1 commit `52f9abd44d8709bd25d7f747af7ee5db1c5eecaf`; CI run
  `53263192246` green.
- Proof on temporary branch `r15-upgrade-proof` in PocoCast (app main
  `9f468d4f7b798b099a3a1cbb38009da2c415deaf` unchanged; rollback commit
  `ffd36dbca6f00b7b3829d1b263615c5cdad64ac9`, upgraded commit
  `d057f3854b97dc9bf910733ecddd9cfaa832899b` whose tree equals app main):
  `--check` exited 1 with `behind: ... pins android-kit v0.2.0; target is
  v0.3.0`; upgrade exited 0 and diffed `scripts/android-kit.sh`,
  `.github/workflows/build.yml`, `.github/workflows/kit-check.yml`,
  `.github/workflows/release-sync.yml` and `README.md`; `scripts/kit-pin.sh`
  printed `android-kit v0.3.0`; Kit check run `53264067757` green. Branch
  deleted. No new tag cut; newest tag remains `v0.3.0`.
- Updated `RELEASES.md` and this `STATE.md` for Round 15.

## Round 16 (2027-01-02)

- Cut annotated tag `v0.4.0` (tag object
  `e64d44446037e4dfa4e4d2254b1ea7e73a0d18af`) on commit
  `c3a6c9bc2ed94d29e99ae6a99fa5017e255fd589`, which holds
  `tools/kit-upgrade.sh`, `docs/KITS-INDEX.md`, the README "One-command
  upgrade" section, `docs/UPGRADE.md` and the kit-check version guard.
  GitHub release `v0.4.0` (id `507349277`) has no assets. Tag-head CI run
  `53264884189` is green.
- Release notes list what changed since `v0.3.0`, the three-line caller
  snippet, the head commit, the green CI run, and the one-line upgrade
  command `tools/kit-upgrade.sh <app-repo>`.
- Added `tools/kit-doctor.sh` (executable): takes a folder of app checkouts,
  prints table `APP PINNED NEWEST STATUS AGREE` (app, pinned kit version,
  newest kit version, behind/current, pin script and both callers agree),
  and supports `--check` (exits non-zero when any app is behind or out of
  sync). Added to `tests/selftest.sh`; `bash tests/selftest.sh` passes and
  prints `ok: kit-doctor`.
- Moved all four adopters to `v0.4.0` with the kit tool itself from the exact
  `v0.4.0` checkout (`work/r16/kits/android-kit/tools/kit-upgrade.sh`); logs
  in `work/r16/logs/*android-kit.log`. No tool bug found.
  - rusk `d09b9a798b796b9f418bfe5c3c46fc659978be0c`: Kit check `53267020000`
    green; Android APK build/publish `53267020051` green; release-sync guard
    `53267901946` green.
  - glint `46820e1d19e0212fabc61fc989245b4f4a40d2cd`: Kit check `53267020240`
    green; build `53267020296` green; release-sync guard `53267901784` green.
  - Parashurama `6ea84c11603fc53602f49b2532c4b3aca05b9028`: Kit check
    `53267019657` green; Android APK build/publish `53267019570` green;
    release-sync guard `53267901774` green.
  - PocoCast `01a17d2b8c3340c1a34cfcb8dc0893f9a2601283`: Kit check
    `53267020323` green; Build APK `53267020398` green; release-sync guard
    `53267901880` green.
  - Kit-check logs for all four show `Uses:
    Ron-warrior/android-kit/.github/workflows/kit-check.yml@refs/tags/v0.4.0
    (e64d44446037e4dfa4e4d2254b1ea7e73a0d18af)`, `pinned android-kit tag:
    v0.4.0`, and `checked out commit:
    c3a6c9bc2ed94d29e99ae6a99fa5017e255fd589`.
- Doctor proof on the real multi-app copies in
  `work/r16/doctor-proof/apps`: table showed Parashurama, PocoCast, glint and
  rusk all `v0.4.0 v0.4.0 current yes`, exit 0, `--check` exit 0. Rolled
  PocoCast back to `v0.3.0` with the tool; table showed `PocoCast v0.3.0
  v0.4.0 behind yes` and `--check` exited 1. Reverted PocoCast to `v0.4.0`
  with the tool; table showed all current and `--check` exited 0. Logs
  `work/r16/doctor-proof/pococsast-v030-upgrade.log` and
  `pococsast-v040-revert.log`.
- Required-check gap on rusk and Parashurama left untouched for Rohan to
  decide.
- Updated `docs/ADOPT.md`, `RELEASES.md`, `STATE.md` and `docs/KITS-INDEX.md`
  for `v0.4.0`.
