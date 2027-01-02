# Upgrade an app to a new android-kit tag

A kit pin is one tag everywhere. `kit-check` fails when the pinned tag is
unknown, or when it is on an older major.minor line than the newest kit tag.

## One-command upgrade

From an android-kit checkout run:

```sh
tools/kit-upgrade.sh <app-repo>                # newest tag
tools/kit-upgrade.sh --check <app-repo>        # report behind, change nothing
tools/kit-upgrade.sh <app-repo> <target-tag>   # named tag
```

It writes the same files as the steps below and prints a diff. Use the manual
steps to verify each file by hand.

## Three steps

1. Set `ANDROID_KIT_REF` in `scripts/android-kit.sh` to the new tag, for
   example `ANDROID_KIT_REF="v0.2.0"`. Run `bash scripts/kit-pin.sh`; it must
   print `android-kit <new tag>`.
2. Set the same tag in `.github/workflows/kit-check.yml`:
   `uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@<new tag>`
   and `kit_ref: <new tag>`. Set the same tag in
   `.github/workflows/release-sync.yml` where it pins a kit ref.
3. Commit on a branch, push, and open a pull request. Confirm `Kit check`,
   `Release sync guard`, and the `Android APK` build workflow are green.

## Check the app still builds after the move

The build check is the `Android APK` workflow's build and publish jobs on the
new commit. For a local check, run:

```bash
bash scripts/android-kit.sh build --app <App> --gradle-dir . --mode release
```

The build log must name the new kit tag (or its commit) and the checked-out app
commit. If `kit-check` says the pin is unknown or far behind the newest kit tag,
fix the pin. Do not bypass the check.
