# New app template

Copy these four files into a new app repository. Replace `<APP_REPO>` with the
repository in `OWNER/NAME` form (for example `Ron-warrior/MyApp`); the command
examples in the wrapper comments use `<APP_NAME>` and `<VERSION>` as examples.
Keep the kit pin at `v0.2.0` everywhere and make the scripts executable. Push to
`main` and confirm `Kit check` and `Release sync guard` are green.

`Release sync guard` uses android-kit's app-mode guard, so the app must publish
an `.apk` release asset with commit, size and SHA-256 provenance.

## 1. Pin file: `scripts/android-kit.sh`

```bash
#!/usr/bin/env bash
# Run a script from the shared android-kit at the pinned tag.
#
#   scripts/android-kit.sh version name app/build.gradle.kts
#   scripts/android-kit.sh build --app <APP_NAME> --gradle-dir . --mode release
#   scripts/android-kit.sh publish --app <APP_NAME> --version <VERSION> \
#       --tag v<VERSION> --file dist/<APP_NAME>-<VERSION>.apk
#
# The kit is downloaded once from GitHub and cached under
# ${XDG_CACHE_HOME:-$HOME/.cache}/android-kit/<pin>. Set ANDROID_KIT_CACHE to
# change the cache root, or ANDROID_KIT_DIR to use a local checkout.
set -euo pipefail

ANDROID_KIT_REF="v0.2.0"
ANDROID_KIT_URL="https://github.com/Ron-warrior/android-kit/archive/${ANDROID_KIT_REF}.tar.gz"

[ $# -ge 1 ] || {
    echo "usage: $0 <version|build|publish|readiness|keystore-from-env> [args...]" >&2
    exit 2
}
script=$1
shift
case "$script" in
    version) kit_file="version.sh" ;;
    build) kit_file="apk-build.sh" ;;
    publish) kit_file="apk-publish.sh" ;;
    readiness) kit_file="release-readiness.sh" ;;
    keystore-from-env) kit_file="keystore-from-env.sh" ;;
    *) echo "unknown android-kit script: $script" >&2; exit 2 ;;
esac

if [ -n "${ANDROID_KIT_DIR:-}" ]; then
    kit_dir=$ANDROID_KIT_DIR
else
    cache_root="${ANDROID_KIT_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/android-kit}"
    kit_dir="$cache_root/$ANDROID_KIT_REF"
    if [ ! -f "$kit_dir/bin/$kit_file" ]; then
        mkdir -p "$cache_root"
        tmp=$(mktemp -d "$cache_root/.download.XXXXXX")
        trap 'rm -rf "$tmp"' EXIT
        curl -fsSL "$ANDROID_KIT_URL" -o "$tmp/kit.tar.gz"
        tar -xzf "$tmp/kit.tar.gz" -C "$tmp"
        src=""
        for dir in "$tmp"/android-kit-*; do
            if [ -d "$dir" ]; then
                src="$dir"
                break
            fi
        done
        [ -n "$src" ] || {
            echo "android-kit archive did not unpack a kit folder" >&2
            exit 1
        }
        [ -f "$src/bin/$kit_file" ] || {
            echo "android-kit archive did not contain bin/$kit_file" >&2
            exit 1
        }
        rm -rf "$kit_dir"
        mv "$src" "$kit_dir"
        rm -rf "$tmp"
        trap - EXIT
    fi
fi

kit_script="$kit_dir/bin/$kit_file"
[ -f "$kit_script" ] || { echo "no android-kit script: $kit_script" >&2; exit 1; }
exec bash "$kit_script" "$@"
```

## 2. Pin script: `scripts/kit-pin.sh`

```bash
#!/usr/bin/env bash
# Print the android-kit pin from scripts/android-kit.sh.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
pin=$(sed -n 's/^ANDROID_KIT_REF="\([^"]*\)"$/\1/p' "$root/scripts/android-kit.sh" | head -n 1)
if [ -z "$pin" ]; then
    echo "kit-pin: ANDROID_KIT_REF not found in scripts/android-kit.sh" >&2
    exit 1
fi
if [[ ! "$pin" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z]+)*$ && ! "$pin" =~ ^[0-9a-f]{40}$ ]]; then
    echo "kit-pin: bad android-kit pin: $pin" >&2
    exit 1
fi
printf 'android-kit %s\n' "$pin"
```

## 3. Kit-check caller: `.github/workflows/kit-check.yml`

```yaml
name: Kit check

on:
  push:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  kit-check:
    uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@v0.2.0
    with:
      kit_ref: v0.2.0
      adopter_repo: <APP_REPO>
```

## 4. Release-sync caller: `.github/workflows/release-sync.yml`

```yaml
name: Release sync guard

on:
  schedule:
    - cron: "17 */6 * * *"
  workflow_dispatch:
    inputs:
      release_tag:
        description: Optional release tag to check instead of the newest release
        required: false
        default: ""

permissions:
  contents: read
  checks: read
  statuses: read

jobs:
  guard:
    uses: Ron-warrior/android-kit/.github/workflows/release-sync.yml@v0.2.0
    with:
      mode: app
      repo: <APP_REPO>
      release_tag: ${{ inputs.release_tag }}
      kit_ref: v0.2.0
```
