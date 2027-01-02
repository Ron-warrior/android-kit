#!/usr/bin/env bash
# Self-test for android-kit. Needs only bash, coreutils and base64: no Android
# SDK, JDK, Rust, Gradle or gh. Fake toolchains on PATH exercise the scripts.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }

expect_fail() {
    local what=$1; shift
    if "$@" >/dev/null 2>&1; then
        fail "$what did not fail"
    fi
}


for part in "$ROOT"/tests/selftest.d/*.sh; do
    . "$part"
done

# ---- kit-upgrade ----------------------------------------------------------
sh -n "$ROOT/tools/kit-upgrade.sh" || fail "syntax: tools/kit-upgrade.sh"
[ -x "$ROOT/tools/kit-upgrade.sh" ] || fail "not executable: tools/kit-upgrade.sh"
sh "$ROOT/tools/kit-upgrade.sh" --help | grep -q 'usage: tools/kit-upgrade.sh' || fail "tool --help missing usage"

mkdir -p "$tmp/up-remote-work"
git -C "$tmp/up-remote-work" init -q
git -C "$tmp/up-remote-work" config user.email selftest@example.test
git -C "$tmp/up-remote-work" config user.name selftest
printf 'one\n' > "$tmp/up-remote-work/marker"
git -C "$tmp/up-remote-work" add marker
git -C "$tmp/up-remote-work" commit -qm one
git -C "$tmp/up-remote-work" tag v0.1.0
printf 'two\n' >> "$tmp/up-remote-work/marker"
git -C "$tmp/up-remote-work" commit -qam two
git -C "$tmp/up-remote-work" tag -a v0.2.0 -m v0.2.0
git init --bare -q "$tmp/up-remote.git"
git -C "$tmp/up-remote-work" push -q "$tmp/up-remote.git" HEAD:refs/heads/main --tags

up="$tmp/up-app"
mkdir -p "$up/scripts" "$up/.github/workflows"
cat > "$up/scripts/android-kit.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
ANDROID_KIT_REF="v0.1.0"
printf 'android-kit %s\n' "$ANDROID_KIT_REF"
EOF
cat > "$up/scripts/kit-pin.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
expected="v0.1.0"
pin=$(sed -n 's/^ANDROID_KIT_REF="\([^"]*\)"$/\1/p' "$root/scripts/android-kit.sh" | head -n 1)
[ -n "$pin" ] || pin=$expected
printf 'android-kit %s\n' "$pin"
EOF
cat > "$up/.github/workflows/kit-check.yml" <<'EOF'
name: Kit check
jobs:
  kit-check:
    uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@v0.1.0
    with:
      kit_ref: v0.1.0
      adopter_repo: Ron-warrior/TestApp
EOF
cat > "$up/.github/workflows/release-sync.yml" <<'EOF'
name: Release sync guard
jobs:
  guard:
    uses: Ron-warrior/android-kit/.github/workflows/release-sync.yml@v0.1.0
    with:
      mode: app
      repo: Ron-warrior/TestApp
      kit_ref: v0.1.0
EOF
cat > "$up/.github/workflows/build.yml" <<'EOF'
name: Build
jobs:
  apk:
    uses: Ron-warrior/android-kit/.github/workflows/android-release.yml@v0.1.0
    with:
      kit-ref: "v0.1.0"
      app: TestApp
EOF
cat > "$up/README.md" <<'EOF'
# TestApp

## Kits

This app pins android-kit at the `v0.1.0` tag.

## Status

Old note outside the Kits section says v0.1.0 stays untouched.
EOF
up_snapshot() { ( cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum ); }

before=$(up_snapshot "$up")
if KIT_UPGRADE_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-upgrade.sh" --check "$up" >"$tmp/up-check.out" 2>"$tmp/up-check.err"; then
    fail "kit-upgrade --check passed on a behind app"
fi
grep -q 'behind' "$tmp/up-check.err" || fail "kit-upgrade --check did not report behind"
[ "$before" = "$(up_snapshot "$up")" ] || fail "kit-upgrade --check changed files"

if KIT_UPGRADE_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-upgrade.sh" "$up" v9.9.9 >"$tmp/up-bad.out" 2>"$tmp/up-bad.err"; then
    fail "kit-upgrade accepted an unknown tag"
fi
grep -q 'v9.9.9' "$tmp/up-bad.err" || fail "kit-upgrade unknown tag error omits target"
grep -q 'v0.1.0' "$tmp/up-bad.err" || fail "kit-upgrade unknown tag error omits existing tag v0.1.0"
grep -q 'v0.2.0' "$tmp/up-bad.err" || fail "kit-upgrade unknown tag error omits existing tag v0.2.0"
[ "$before" = "$(up_snapshot "$up")" ] || fail "kit-upgrade unknown tag changed files"

cp -a "$up" "$tmp/up-app-explicit"
up_diff=$(KIT_UPGRADE_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-upgrade.sh" "$up")
printf '%s\n' "$up_diff" | grep -q '^diff --git a/scripts/android-kit.sh b/scripts/android-kit.sh' || fail "kit-upgrade did not print a diff"
printf '%s\n' "$up_diff" | grep -q '^+.*v0.2.0' || fail "kit-upgrade diff does not show the new tag"
grep -q '^ANDROID_KIT_REF="v0.2.0"$' "$up/scripts/android-kit.sh" || fail "kit-upgrade pin file not rewritten"
grep -q '^expected="v0.2.0"$' "$up/scripts/kit-pin.sh" || fail "kit-upgrade pin script default not rewritten"
grep -q 'kit-check.yml@v0.2.0' "$up/.github/workflows/kit-check.yml" || fail "kit-upgrade kit-check caller not rewritten"
grep -q 'kit_ref: v0.2.0' "$up/.github/workflows/kit-check.yml" || fail "kit-upgrade kit-check kit_ref not rewritten"
grep -q 'release-sync.yml@v0.2.0' "$up/.github/workflows/release-sync.yml" || fail "kit-upgrade release-sync caller not rewritten"
grep -q 'android-release.yml@v0.2.0' "$up/.github/workflows/build.yml" || fail "kit-upgrade build caller not rewritten"
grep -q 'kit-ref: "v0.2.0"' "$up/.github/workflows/build.yml" || fail "kit-upgrade build kit-ref not rewritten"
grep -q 'pins android-kit at the `v0.2.0` tag' "$up/README.md" || fail "kit-upgrade README line not rewritten"
grep -q 'Old note outside the Kits section says v0.1.0 stays untouched' "$up/README.md" || fail "kit-upgrade changed README outside Kits section"
[ "$(bash "$up/scripts/kit-pin.sh")" = 'android-kit v0.2.0' ] || fail "kit-pin.sh does not report upgraded pin"
KIT_UPGRADE_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-upgrade.sh" --check "$up" >/dev/null || fail "kit-upgrade --check failed after upgrade"

KIT_UPGRADE_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-upgrade.sh" "$tmp/up-app-explicit" v0.2.0 >/dev/null || fail "kit-upgrade explicit target failed"
[ "$(bash "$tmp/up-app-explicit/scripts/kit-pin.sh")" = 'android-kit v0.2.0' ] || fail "kit-upgrade explicit target did not rewrite pin"
ok "kit-upgrade"

# ---- kit-doctor -----------------------------------------------------------
sh -n "$ROOT/tools/kit-doctor.sh" || fail "syntax: tools/kit-doctor.sh"
[ -x "$ROOT/tools/kit-doctor.sh" ] || fail "not executable: tools/kit-doctor.sh"
sh "$ROOT/tools/kit-doctor.sh" --help | grep -q 'usage: tools/kit-doctor.sh' || fail "tool --help missing usage"

doc="$tmp/doc-folder"
mkdir -p "$doc"
write_doc_app() {
    _app=$1
    _pin=$2
    rm -rf "$_app"
    mkdir -p "$_app/scripts" "$_app/.github/workflows"
    cat > "$_app/scripts/android-kit.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
ANDROID_KIT_REF="$_pin"
printf 'android-kit %s\n' "\$ANDROID_KIT_REF"
EOF
    cat > "$_app/scripts/kit-pin.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
pin=$(sed -n 's/^ANDROID_KIT_REF="\([^"]*\)"$/\1/p' "$root/scripts/android-kit.sh" | head -n 1)
[ -n "$pin" ] || exit 1
printf 'android-kit %s\n' "$pin"
EOF
    for _wf in kit-check release-sync build; do
        case "$_wf" in
            kit-check)
                cat > "$_app/.github/workflows/kit-check.yml" <<'EOF'
name: Kit check
jobs:
  kit-check:
    uses: Ron-warrior/android-kit/.github/workflows/kit-check.yml@PIN
    with:
      kit_ref: PIN
EOF
                ;;
            release-sync)
                cat > "$_app/.github/workflows/release-sync.yml" <<'EOF'
name: Release sync guard
jobs:
  guard:
    uses: Ron-warrior/android-kit/.github/workflows/release-sync.yml@PIN
    with:
      kit_ref: PIN
EOF
                ;;
            build)
                cat > "$_app/.github/workflows/build.yml" <<'EOF'
name: Build
jobs:
  apk:
    uses: Ron-warrior/android-kit/.github/workflows/android-release.yml@PIN
    with:
      kit-ref: "PIN"
EOF
                ;;
        esac
        sed -i "s/PIN/$_pin/g" "$_app/.github/workflows/$_wf.yml"
    done
}

doc_snapshot() { ( cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum ); }

mkdir -p "$doc/notes"
write_doc_app "$doc/app-a" v0.2.0
write_doc_app "$doc/app-b" v0.1.0
before=$(doc_snapshot "$doc")

KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" "$doc" >"$tmp/doc.out" ||
    fail "kit-doctor failed on a valid folder"
grep -q 'APP.*PINNED.*NEWEST.*STATUS.*AGREE' "$tmp/doc.out" || fail "kit-doctor table header missing"
grep -Eq '^app-a[[:space:]]+v0\.2\.0[[:space:]]+v0\.2\.0[[:space:]]+current[[:space:]]+yes$' "$tmp/doc.out" ||
    fail "kit-doctor did not mark app-a current and agreeing"
grep -Eq '^app-b[[:space:]]+v0\.1\.0[[:space:]]+v0\.2\.0[[:space:]]+behind[[:space:]]+yes$' "$tmp/doc.out" ||
    fail "kit-doctor did not mark app-b behind and agreeing"
if grep -q '^notes' "$tmp/doc.out"; then
    fail "kit-doctor listed a non-app folder"
fi
[ "$before" = "$(doc_snapshot "$doc")" ] || fail "kit-doctor changed files"

if KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" --check "$doc" >"$tmp/doc-check.out" 2>&1; then
    fail "kit-doctor --check passed with a behind app"
fi
[ "$before" = "$(doc_snapshot "$doc")" ] || fail "kit-doctor --check changed files"

# Revert app-b to the newest tag; the whole folder is current and --check is green.
write_doc_app "$doc/app-b" v0.2.0
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" "$doc" >"$tmp/doc-all.out" ||
    fail "kit-doctor failed after revert"
grep -Eq '^app-b[[:space:]]+v0\.2\.0[[:space:]]+v0\.2\.0[[:space:]]+current[[:space:]]+yes$' "$tmp/doc-all.out" ||
    fail "kit-doctor did not mark reverted app-b current"
if grep -q 'behind' "$tmp/doc-all.out"; then
    fail "kit-doctor still reports behind after revert"
fi
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" --check "$doc" >/dev/null ||
    fail "kit-doctor --check failed when every app is current"

# Caller or pin disagreement is flagged, including both required callers.
write_doc_app "$doc/app-c" v0.2.0
sed -i 's#kit-check.yml@v0.2.0#kit-check.yml@v0.1.0#' "$doc/app-c/.github/workflows/kit-check.yml"
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" "$doc" >"$tmp/doc-c.out" ||
    fail "kit-doctor failed on kit-check disagreement"
grep -Eq '^app-c[[:space:]]+v0\.2\.0[[:space:]]+v0\.2\.0[[:space:]]+current[[:space:]]+no$' "$tmp/doc-c.out" ||
    fail "kit-doctor did not flag kit-check caller disagreement"
if KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" --check "$doc" >/dev/null 2>&1; then
    fail "kit-doctor --check passed when kit-check caller disagrees"
fi

write_doc_app "$doc/app-c" v0.2.0
sed -i 's/kit_ref: v0.2.0/kit_ref: v0.1.0/' "$doc/app-c/.github/workflows/release-sync.yml"
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" "$doc" >"$tmp/doc-c.out" ||
    fail "kit-doctor failed on release-sync disagreement"
grep -Eq '^app-c[[:space:]]+v0\.2\.0[[:space:]]+v0\.2\.0[[:space:]]+current[[:space:]]+no$' "$tmp/doc-c.out" ||
    fail "kit-doctor did not flag release-sync caller disagreement"

write_doc_app "$doc/app-c" v0.2.0
sed -i 's/kit-ref: "v0.2.0"/kit-ref: "v0.1.0"/' "$doc/app-c/.github/workflows/build.yml"
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" "$doc" >"$tmp/doc-c.out" ||
    fail "kit-doctor failed on build caller disagreement"
grep -Eq '^app-c[[:space:]]+v0\.2\.0[[:space:]]+v0\.2\.0[[:space:]]+current[[:space:]]+no$' "$tmp/doc-c.out" ||
    fail "kit-doctor did not flag build caller disagreement"

write_doc_app "$doc/app-c" v0.2.0
rm "$doc/app-c/.github/workflows/release-sync.yml"
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" "$doc" >"$tmp/doc-c.out" ||
    fail "kit-doctor failed on missing caller"
grep -Eq '^app-c[[:space:]]+v0\.2\.0[[:space:]]+v0\.2\.0[[:space:]]+current[[:space:]]+no$' "$tmp/doc-c.out" ||
    fail "kit-doctor did not flag a missing caller"

write_doc_app "$doc/app-c" v0.2.0
sed -i 's/ANDROID_KIT_REF="v0.2.0"/ANDROID_KIT_REF="v0.1.0"/' "$doc/app-c/scripts/android-kit.sh"
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" "$doc" >"$tmp/doc-c.out" ||
    fail "kit-doctor failed on pin file disagreement"
grep -Eq '^app-c[[:space:]]+v0\.1\.0[[:space:]]+v0\.2\.0[[:space:]]+behind[[:space:]]+no$' "$tmp/doc-c.out" ||
    fail "kit-doctor did not flag pin file/caller disagreement"
rm -rf "$doc/app-c"
KIT_DOCTOR_REMOTE="$tmp/up-remote.git" sh "$ROOT/tools/kit-doctor.sh" --check "$doc" >/dev/null ||
    fail "kit-doctor --check not green after cleanup"
ok "kit-doctor"


echo "android-kit selftest passed"
