# Adopt android-kit

## Pin

Pin android-kit to a full 40-character commit. Use the same commit everywhere
the app records its android-kit pin, including the workflow input below.

```sh
git ls-remote https://github.com/Ron-warrior/android-kit refs/heads/main
```

## One-line workflow snippet

Call the reusable `kit-check` workflow from the app repository:

```yaml
uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@v0.1.0
```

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
    uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@v0.1.0
    with:
      kit_commit: <40-character android-kit commit>
      adopter_repo: Ron-warrior/<your-repo>
```

Inputs:

- `kit_commit`: the android-kit commit to check out. It must be 40 lowercase
  hex characters.
- `adopter_repo`: the adopter repository path, for example
  `Ron-warrior/rusk`.

## What the check runs

The workflow checks out `Ron-warrior/android-kit` at exactly `kit_commit`,
verifies `git rev-parse HEAD` matches that commit, and fails loudly with
`::error::` if it does not. It then runs:

```sh
bash tests/selftest.sh
bash bin/apk-build.sh --help >/dev/null
```

## Upgrade the pin

1. Choose the new 40-character android-kit commit and update the app's android-kit pin file or script to it.
2. Set `kit_commit` in `.github/workflows/kit-check.yml` to the same commit.
3. Push and confirm the `Kit check` workflow is green.

| Adopter | Current pin |
| --- | --- |
| rusk | `7dd1fb09fb0729e3b1f506a34421b6748eca6a46` |
| glint | `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2` |
| PocoCast | `7dd1fb09fb0729e3b1f506a34421b6748eca6a46` |
| Parashurama | `7dd1fb09fb0729e3b1f506a34421b6748eca6a46` |

PocoCast and Parashurama pin the check and script helpers at `7dd1fb09fb0729e3b1f506a34421b6748eca6a46`; their existing APK build workflows still call android-kit at `21bb9b7bbc22fde984e85f4a86c54d960ffb32e2`.
