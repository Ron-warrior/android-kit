# android-kit

Shared Android build and release steps for the Android apps: rusk, glint,
PocoCast and Parashurama.

Every app has a Gradle project, builds an arm64 (and for Parashurama also
x86_64) APK, names the release file `<App>-<version>.apk`, and prints its
SHA-256. This repo holds that one set of scripts and one reusable GitHub
Actions workflow so a fix lands in all of them.

Used by: rusk, glint, PocoCast and Parashurama at d06b449f226b9bdf399850695674f10378fd8f85. Every main push auto-versions the APK and publishes it with commit, size and SHA-256 provenance.

## Kits

Other kits: [ai-wire](https://github.com/Ron-warrior/ai-wire),
[os-kit](https://github.com/Ron-warrior/os-kit) and
[web-kit](https://github.com/Ron-warrior/web-kit). See
[docs/KITS-INDEX.md](docs/KITS-INDEX.md) for the full index.

To add this kit's check to an app repository, follow [docs/ADOPT.md](docs/ADOPT.md).

## One-command upgrade

From a kit checkout, upgrade an app with one command:

```sh
tools/kit-upgrade.sh /path/to/app            # upgrade to the newest tag
tools/kit-upgrade.sh --check /path/to/app    # report behind, change nothing
tools/kit-upgrade.sh /path/to/app v0.3.0     # upgrade to a named tag
```

It updates the pin in `scripts/android-kit.sh`, any pin default in
`scripts/kit-pin.sh`, workflow caller refs for android-kit (Kit check, release
sync and build/release callers), and the README Kits line. It prints a unified
diff and does not commit or push. An unknown target tag fails and lists the
tags that exist.

## Use this in 3 steps

1. Get the kit at a pinned commit (or check out the same commit in CI):

   ```sh
   git clone https://github.com/Ron-warrior/android-kit /tmp/android-kit
   git -C /tmp/android-kit checkout d06b449f226b9bdf399850695674f10378fd8f85
   ```

2. From your app repository root, build the release APK:

   ```sh
   /tmp/android-kit/bin/apk-build.sh --app MyApp --mode release
   ```

   Add `--rust-lib <crate>` or `--rust-bin <bin>` for Rust apps, and
   `--gradle-dir .` for a Gradle project at the repository root.

3. Verify the APK and pass the release gate before publishing:

   ```sh
   v=$(/tmp/android-kit/bin/version.sh name android/app/build.gradle)
   /tmp/android-kit/bin/apk-verify.sh --apk "dist/MyApp-$v.apk"
   /tmp/android-kit/bin/release-readiness.sh --app MyApp \
     --apk "dist/MyApp-$v.apk" --gradle-file android/app/build.gradle \
     --expected-target-sdk 34 --first-release
   /tmp/android-kit/bin/apk-publish.sh --app MyApp --version "$v" \
     --tag "v$v" --file "dist/MyApp-$v.apk" --update-existing \
     --target "$(git rev-parse HEAD)"
   ```

   Use your `.gradle` or `.gradle.kts` file path in the commands above. After
   the first release, replace `--first-release` with
   `--last-release-tag vX.Y.Z`; add `--allow-rebuild-current` to rebuild an
   existing version. In CI, call
   `Ron-warrior/android-kit/.github/workflows/android-release.yml@d06b449f226b9bdf399850695674f10378fd8f85`
   with `app: MyApp`, `mode: release`, `publish: true` and `auto-version: true`
   so each run stamps a unique `<versionName>.<run number>` and publishes on
   main only.

## What is in it

- `bin/version.sh` - read, bump or check `versionName`/`versionCode` from
  `app/build.gradle` or `app/build.gradle.kts`. `bump` preserves indentation
  and quote style, increments `versionCode`, and can sync a `Cargo.toml`
  `[package]` version. `set` accepts four-part versions and `--code N` sets a
  specific `versionCode` for per-run builds.
- `bin/apk-build.sh` - optional Rust cross-compile for the NDK (`--rust-lib`
  or `--rust-bin`, one or more ABIs), optional prebuilt engine (`--engine`),
  Gradle debug or release, APK naming, `.sha256` file, and optional release
  signing from a base64 keystore secret. Works with a repo `android/` project
  or a Gradle project in the repo root (`--gradle-dir .`).
- `bin/keystore-from-env.sh` - decode `<PREFIX>_KEYSTORE_BASE64` from CI
  secrets into a mode-600 temporary file and write an env file with the
  variables Gradle reads. Never prints secret values.
- `bin/apk-publish.sh` - attach the APK to a GitHub release as
  `<App>-<version>.apk` with `gh` (create when missing, otherwise upload with
  `--clobber`). With `--update-existing`, an existing release also gets the
  supplied title and notes; `--target REF` makes a new tag point at the exact
  built commit.
- `bin/apk-verify.sh` - find `apksigner` in the newest SDK build-tools folder,
  verify the APK, check an optional expected signer certificate SHA-256 digest,
  print the APK size/SHA-256 and append a markdown summary.
- `bin/apk-sign.sh` - sign an unsigned release APK with `apksigner` using
  keystore path, alias and passwords from `<PREFIX>_KEYSTORE_FILE`,
  `<PREFIX>_KEY_ALIAS`, `<PREFIX>_KEYSTORE_PASSWORD` and optional
  `<PREFIX>_KEY_PASSWORD`; verify the signature, print the APK SHA-256, check
  `versionName`/`versionCode` against `bin/version.sh`, write in place or with
  `--out`, and optionally run `adb install -r`. Passwords are never printed.
- `bin/release-readiness.sh` - release gate before upload or publish: verifies
  the APK and its signer certificate (optional expected SHA-256), checks the
  Gradle `targetSdk` against an expected or minimum value, and requires
  `versionCode` to be higher than the last release (by tag or explicit code).
  `--allow-rebuild-current` accepts an unchanged version already released and
  marks it `new_release=false`, so CI can build it without publishing again.
- `.github/workflows/android-release.yml` - reusable `workflow_call` workflow
  that checks out this kit at a pinned `kit-ref`, installs JDK 17, the Android
  SDK and NDK, Rust targets, decodes the signing key, caches Gradle and Cargo,
  optionally stamps a per-run version (`auto-version`), builds, runs optional
  `post-build` checks and release readiness, and uploads an artifact in a
  least-privilege `contents: read` build job. On `main`, a separate publish job
  with `contents: write` checks out the built commit, verifies the downloaded
  APK matches the build SHA-256 and size, attaches the APK to a release whose
  tag targets that commit, and adds commit, run id, version, asset, size and
  SHA-256 provenance to the body. Outputs `version`, `version_code`, `apk`,
  `sha256`, `size` and `commit`.
- `tests/selftest.sh` - tests that need no Android tools, JDK, Rust or `gh`.
  Fake toolchains on `PATH` exercise builds, multi-ABI, naming, checksums,
  signing env handling, secret redaction, APK verification, release readiness
  and release publishing.

## What does not belong here

- App code, Rust engine code, Gradle dependencies, keystores, signed APKs.
- Signing keys: they stay in each app's repo or GitHub Actions secrets.
- App-only pre/post steps (for example glint's optional QNN SDK staging):
  keep them in the app's wrapper script and call `apk-build.sh` around them.

## Use it

### Version

```sh
# read
bin/version.sh name android/app/build.gradle.kts   # 0.3.6
bin/version.sh code android/app/build.gradle.kts   # 9

# bump: patch -> 0.3.7, versionCode 9 -> 10; --cargo also updates package version
new=$(bin/version.sh bump patch android/app/build.gradle.kts --cargo Cargo.toml)

# set explicitly, keeping versionCode
bin/version.sh set 1.0.0 android/app/build.gradle --no-code

# set a four-part per-run version and an explicit versionCode
bin/version.sh set 1.0.0.42 android/app/build.gradle --code 1000042

# CI guard: fail when Cargo.toml and versionName differ
bin/version.sh check android/app/build.gradle --cargo Cargo.toml
```

Groovy (`versionName '0.6.0'`, `versionCode 5`) and Kotlin
(`versionName = "0.3.6"`, `versionCode = 9`) are both supported.

### Build

```sh
# rusk: Rust library, arm64-v8a, release APK -> dist/rusk-0.2.0.apk
bin/apk-build.sh --app rusk --rust-lib rusk --mode release --api 26

# glint: Rust binary packaged as libglint.so, default android/ dir
bin/apk-build.sh --app glint --rust-bin glint --mode release --api 29

# glint from an engine built in an earlier CI job
bin/apk-build.sh --app glint --engine dist/glint-android --mode release --api 29

# PocoCast: Kotlin only, Gradle project at the repo root
bin/apk-build.sh --app PocoCast --gradle-dir . --mode release

# Parashurama: Rust core in native/, both ABIs
bin/apk-build.sh --app Parashurama --rust-lib parashurama \
    --manifest-path native/Cargo.toml --abis arm64-v8a,x86_64 --mode release

# debug APK -> dist/<App>-<version>-debug.apk (never named like a release)
bin/apk-build.sh --app rusk --rust-lib rusk --mode debug
```

Options:

| Option | Meaning |
| --- | --- |
| `--app NAME` | App name for the output file (required) |
| `--mode debug\|release` | Gradle task and output name (default `debug`) |
| `--rust-lib NAME` | Build `libNAME.so` with cargo (release profile) and copy to jniLibs |
| `--rust-bin NAME` | Build binary `NAME`, install as `lib<engine-name>.so` |
| `--engine PATH` | Install a prebuilt engine binary as `lib<engine-name>.so` |
| `--engine-name NAME` | Name used for the installed `.so` (default app name) |
| `--abis LIST` | Comma-separated ABIs: `arm64-v8a`, `x86_64` (default `arm64-v8a`) |
| `--manifest-path FILE` | Cargo manifest for Rust builds (default `Cargo.toml`) |
| `--api N` | NDK API level for the clang wrapper (default 26) |
| `--gradle-dir DIR` | Gradle project folder (default `android/`, else repo root) |
| `--version-file FILE` | Gradle file to read the version from |
| `--gradle-bin PATH` | Gradle binary (default `android/gradlew` when present, else `gradle`) |
| `--keystore-env PREFIX` | Env prefix for signing variables (default uppercased app name) |
| `--prebuilt-jni DIR` | Copy a prepared `jniLibs` tree before Gradle runs |
| `--out DIR` | Output folder (default `dist`) |
| `--no-sha-file` | Do not write `<apk>.sha256` next to the APK |
| `--ndk DIR` | Android NDK folder (same as `ANDROID_NDK_HOME`) |

Output: `dist/<App>-<version>.apk` for release,
`dist/<App>-<version>-debug.apk` for debug, a `.sha256` file next to it, and
on stdout the APK path, byte size and `sha256sum` line.

Needs JDK 17, Android SDK and (for Rust) the Rust target plus Android NDK.
Tool folders default to `/tmp/tools/{jdk,android-sdk,ndk}`; override
`JAVA_HOME`, `ANDROID_HOME`, `ANDROID_NDK_HOME` and `CARGO_TARGET_DIR`. Run
from the project root. The NDK toolchain is expected under
`$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin`.

### Signing from CI secrets

Names follow the app's Gradle file. For an app that reads `GLINT_KEYSTORE_*`:

```sh
export GLINT_KEYSTORE_BASE64="$(base64 -w0 release.p12)"   # CI secret
export GLINT_KEYSTORE_PASSWORD=...
export GLINT_KEY_ALIAS=glint
export GLINT_KEY_PASSWORD=...

# decode to a private temp file and an env file (for $GITHUB_ENV)
bin/keystore-from-env.sh --prefix ANDROID \
    --out "$RUNNER_TEMP/android-keystore" \
    --env-file "$RUNNER_TEMP/android-keystore.env" \
    --format github --extra-prefix GLINT
cat "$RUNNER_TEMP/android-keystore.env" >> "$GITHUB_ENV"
rm -rf "$RUNNER_TEMP/android-keystore" "$RUNNER_TEMP/android-keystore.env"
```

`--format shell` quotes values for `set -a; . envfile; set +a`.
`--file-var`, `--store-password-var`, `--alias-var` and `--key-password-var`
rename the four variables for apps such as Parashurama whose Gradle reads
`RELEASE_KEYSTORE`, `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_ALIAS` and
`RELEASE_KEY_PASSWORD`. `KEY_ALIAS` defaults to the lowercase prefix and
`KEY_PASSWORD` defaults to the store password.

`apk-build.sh` also accepts `<PREFIX>_KEYSTORE_BASE64` directly in release
mode: it decodes it with the helper, unsets the base64 variable before Gradle
runs, and removes the temporary keystore on exit. Without any signing
variables, Gradle falls back to debug signing and the script prints a notice
(never any secret value).

### Publish

```sh
bin/apk-publish.sh --app PocoCast --version 0.5.5.40 --tag v0.5.5.40 \
    --file dist/PocoCast-0.5.5.40.apk \
    [--title "PocoCast 0.5.5.40"] [--notes-file notes.md] [--draft] [--prerelease] \
    [--update-existing] [--target COMMIT]
```

Uses `gh` with `GH_TOKEN`. Creates the release if the tag has none, otherwise
uploads with `--clobber`. `--update-existing` also runs `gh release edit` with
any supplied `--title` and `--notes-file`, so a rebuilt existing release can
carry new notes. `--target` passes `--target COMMIT` to `gh release create`, so
new tags point at the exact built commit. Prints the asset size and SHA-256.

### Release readiness

Run before uploading or publishing a release:

```sh
last_tag=$(gh release list --limit 1 --json tagName --jq '.[0].tagName // empty')
args=(--app glint --apk dist/glint-0.3.6.apk \
      --gradle-file android/app/build.gradle.kts \
      --expected-target-sdk 35 \
      --expected-cert-sha256 9a06302f720baa40f7a7f554b9d11690178bc9182b1b56f92e1954a1918f3a33 \
      --summary-file "$GITHUB_STEP_SUMMARY" --github-output "$GITHUB_OUTPUT")
if [ -n "$last_tag" ]; then args+=(--last-release-tag "$last_tag"); else args+=(--first-release); fi
bin/release-readiness.sh "${args[@]}"
```

Checks: signing certificate present and APK verified (through `apk-verify.sh`),
`targetSdk` equals `--expected-target-sdk` and/or is at least
`--min-target-sdk`, and `versionCode` is higher than the last release (read
from the Gradle file at `--last-release-tag`, or `--last-version-code`). For a
normal push build of an already released version, add `--allow-rebuild-current`:
it passes only when both `versionName` and `versionCode` match the last release
and writes `new_release=false` for the publish step. Failures print a clear
reason and exit non-zero. `--github-output` writes `version_name`,
`version_code`, `target_sdk`, `cert_sha256`, `last_version_code`,
`new_release` and `result`.

### Sign an unsigned release APK

```sh
RUSK_KEYSTORE_FILE=/secure/rusk.p12 RUSK_KEYSTORE_PASSWORD=... \
RUSK_KEY_ALIAS=rusk RUSK_KEY_PASSWORD=... \
bin/apk-sign.sh --apk dist/rusk-unsigned.apk \
    --gradle-file android/app/build.gradle.kts --prefix RUSK \
    [--out dist/rusk-signed.apk] [--ks-type PKCS12] [--install]
```

`bin/apk-sign.sh` reads the keystore path, alias and passwords from
`<PREFIX>_KEYSTORE_FILE`, `<PREFIX>_KEY_ALIAS`, `<PREFIX>_KEYSTORE_PASSWORD`
and optional `<PREFIX>_KEY_PASSWORD` (prefix defaults to `ANDROID`). It refuses
an APK that already verifies, signs with `apksigner` through `env:` password
references, verifies the signature, prints the APK size, APK SHA-256 and
signer certificate SHA-256, and checks the signed APK's `versionName` and
`versionCode` against `bin/version.sh` on the Gradle file. It writes in place
unless `--out` is given; `--install` then runs `adb install -r`. Passwords are
never printed, including on failure.

### Verify

```sh
# rusk / glint style: verify signature, optionally pin the expected cert digest
bin/apk-verify.sh --apk dist/rusk-0.2.0.apk \
    --expected-cert-sha256 9a06302f720baa40f7a7f554b9d11690178bc9182b1b56f92e1954a1918f3a33 \
    --summary-file "$GITHUB_STEP_SUMMARY"
```

Finds `apksigner` under `${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}/build-tools/*`
(sorted by version, newest last). Accepts `V2 Signer:` and `Signer #1`
certificate SHA-256 digest lines; colons and case are ignored when comparing
`--expected-cert-sha256`. Prints the full `apksigner verify --verbose --print-certs`
output plus the APK path, byte size, SHA-256 and normalized signer digest.
`--summary-file` appends a short `### APK artifact` markdown block.

### Reusable workflow

In an app repo (pin `@<full-sha>`):

```yaml
on:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  apk:
    permissions:
      contents: write
      actions: read
    uses: Ron-warrior/android-kit/.github/workflows/android-release.yml@<full-sha>
    with:
      app: glint
      mode: release
      rust-bin: glint
      api: 29
      platform: "36"
      build-tools: 36.0.0
      keystore-prefix: GLINT
      min-target-sdk: "33"
      auto-version: true
      publish: true
    secrets:
      KEYSTORE_BASE64: ${{ secrets.GLINT_KEYSTORE_BASE64 }}
      KEYSTORE_PASSWORD: ${{ secrets.GLINT_KEYSTORE_PASSWORD }}
      KEY_ALIAS: ${{ secrets.GLINT_KEY_ALIAS }}
      KEY_PASSWORD: ${{ secrets.GLINT_KEY_PASSWORD }}
```

Workflow inputs include `mode`, `gradle-dir`, `version-file`, `rust-lib`,
`rust-bin`, `engine-name`, `engine-artifact`/`engine-artifact-path`,
`manifest-path`, `abis`, `api`, `keystore-prefix`, `signing`
(`auto`/`required`/`none`), `platform`, `build-tools`, `ndk-version`,
`kit-ref`, `out`, `upload-artifact`, `publish`, `release-tag`,
`release-title`, `notes-file`, `draft`, `prerelease`, `cache`,
`readiness`, `target-sdk`, `min-target-sdk`, `expected-cert-sha256`,
`allow-rebuild-current`, `gradle-version`, `pre-build`, `post-build`,
`auto-version`, `keystore-cache-key`/`keystore-cache-path` and `checkout-ref`.
`engine-artifact-path` is relative to the downloaded `.engine/` folder
(for example `glint-android` resolves to `.engine/glint-android`; an
absolute path or a path starting with `.engine/` is used as-is). When
`gradle-version` is non-empty the workflow runs
`gradle/actions/setup-gradle@v4` with that version (and its own cache
disabled). `pre-build` is a shell script run after signing setup and before
`Build the APK`; apps can fetch their wrapper, run tests or create a signing
key there. When `keystore-cache-key` and `keystore-cache-path` are both set,
`actions/cache@v4` saves/restores that keystore before `pre-build`, so a key
created on a cache miss is saved at the end of the job. `checkout-ref` checks
out a specific app ref (empty uses the event ref). With `cache: true` (default) the workflow caches
`~/.gradle/{caches,wrapper}` with `actions/cache@v4` and, for Rust builds,
Cargo with `Swatinem/rust-cache@v2` in the workspace `target` folder (the
workflow sets `CARGO_TARGET_DIR` there). With `readiness: true` (default) it
runs `release-readiness.sh` after the build and before upload/publish;
`target-sdk` defaults to `0` (skips the exact check) and `min-target-sdk`
defaults to `33`, so the default policy fails a release below target SDK 33.
Set `target-sdk` for an exact match and/or raise `min-target-sdk` per app.
`allow-rebuild-current` defaults to `false`; when readiness marks an existing
release as `new_release=false`, a new release is not published unless
`allow-rebuild-current` is `true`. Publishing still requires `publish: true` and
runs only on `refs/heads/main`; the publish job separates `contents: write`
from the read-only build job. With `auto-version: true`, the workflow sets
`versionName` to `<base>.<github.run_number>` and `versionCode` to
`<base> * 1000000 + run_number` before building, so every main push is a new
release. `post-build` is a shell script run after APK metadata is recorded
(with `APK_PATH`, `APK_SHA256`, `APK_SIZE`, `VERSION`, `VERSION_CODE` and
`SOURCE_SHA` in the environment). Release bodies can use the placeholders
`@APK_SIZE@`, `@APK_SHA256@`, `@COMMIT_SHA@`, `@VERSION@` and `@RUN_ID@`; a
`## Build provenance` block naming the built commit, run, version, asset,
size and SHA-256 is always appended. The publish job verifies the downloaded
APK's SHA-256 and size against the build metadata before publishing.
Secrets are
`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS` and `KEY_PASSWORD`
(all optional with `signing: auto`). The workflow passes
`--extra-prefix <keystore-prefix>` to the helper so the app's Gradle env names
work unchanged. A `signing: none` app such as PocoCast (which commits its own
debug keystore) skips decoding entirely. `apk-build.sh` also passes Gradle
`--build-cache` so the cached `~/.gradle/caches` includes task outputs as well
as dependencies.

## Adopting it in an app repo

Pin the kit to a commit. Replace local copies of `apk-build.sh`,
`apk-publish.sh` and `version.sh` with a small wrapper that fetches the kit
at that pin, or call the scripts from a checked-out kit directory, and point
the release workflow at `.github/workflows/android-release.yml@<pin>`. Delete
the old copies once the wrapper works. Note the kit in the app README.

## Test

```sh
bash tests/selftest.sh
```

Runs here with no Android tools. CI runs the same script on every push.

## Limits

- No real Gradle/NDK build runs in the kit's own CI (no Android SDK there);
  the app repos run the first real builds.
- `apk-build.sh` does not bundle an app-specific NDK/clang wrapper beyond the
  NDK's own `aarch64-linux-android<API>-clang` and
  `x86_64-linux-android<API>-clang`.
- `apk-publish.sh` needs the `gh` CLI and a token with `contents: write`.
