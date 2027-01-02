# Adopt android-kit

## Pin

Pin android-kit to the `v0.3.0` tag or a full 40-character commit.
Tag `v0.3.0` targets commit `20c00c867ec26fcbdc9c8e47d6706c08bb8f9668`.
Use the same pin everywhere the app records its android-kit pin, including the
workflow input below.

```sh
git ls-remote https://github.com/Ron-warrior/android-kit refs/heads/main
```

## One-line workflow snippet

Call the reusable `kit-check` workflow from the app repository:

```yaml
uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@v0.3.0
with:
  kit_ref: v0.3.0
```

`adopter_repo` is optional; the workflow uses the caller repository when it is
omitted. Commit pins still work with `kit_commit: <40-character commit>`.

A minimal app workflow looks like this:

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
    uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@v0.3.0
    with:
      kit_ref: v0.3.0
      adopter_repo: Ron-warrior/<your-repo>
```

Inputs:

- `kit_ref`: version tag to check out, for example `v0.3.0`.
- `kit_commit`: full 40-character lowercase hex commit (alternative to `kit_ref`).
- `adopter_repo`: adopter repository path (optional; defaults to the caller repo).

Set exactly one of `kit_ref` or `kit_commit`.

## What the check runs

The workflow checks out `Ron-warrior/android-kit` at the tag or commit and
verifies that `git rev-parse HEAD` matches the tag target or pinned commit. It
fails loudly with `::error::` on a mismatch. It also fails when the pinned tag
is on an older major.minor line than the newest kit tag or is unknown. It then
runs:

```sh
bash tests/selftest.sh
bash bin/apk-build.sh --help >/dev/null
```

## Upgrade the pin

1. Choose the new tag or commit and update the app's pin file or script (`scripts/android-kit.sh`, workflow call and `kit-ref`) to it.
2. Set `kit_ref` (or `kit_commit`) in `.github/workflows/kit-check.yml` to the same pin.
3. Push and confirm the `Kit check` workflow is green.

Pin files: `scripts/android-kit.sh` (wrapper pin) and `.github/workflows/kit-check.yml`.
Pin script: `scripts/kit-pin.sh`.

## New app template

Copy the four files from [TEMPLATE.md](TEMPLATE.md) and replace the named
placeholders.

| Kit | Version | Tag | Head commit |
| --- | --- | --- | --- |
| android-kit | 0.3.0 | `v0.3.0` | `20c00c867ec26fcbdc9c8e47d6706c08bb8f9668` |

| Adopter | Current pin | Kind |
| --- | --- | --- |
| rusk | `v0.3.0` | tag |
| glint | `v0.3.0` | tag |
| PocoCast | `v0.3.0` | tag |
| Parashurama | `v0.3.0` | tag |

All adopters pin android-kit at `v0.3.0` in their kit-check workflow, build
workflow and wrapper script.

## Release sync guard

`.github/workflows/kit-release-sync.yml` runs every six hours and on manual
`workflow_dispatch`. It calls the shared android-kit release guard in kit mode.
It fails when release tag `v0.3.0` no longer targets
`20c00c867ec26fcbdc9c8e47d6706c08bb8f9668`, when the tag target is not in
`main` history, or when `main` CI has a red check.

Read the failure from the `::error::release-sync:` lines in the job log or the
job summary. To fix a moved tag, restore `v0.3.0` to
`20c00c867ec26fcbdc9c8e47d6706c08bb8f9668`. To move the pin, update the pin
commit and the tag together, then update the adopter pins and docs.
