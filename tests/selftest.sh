#!/usr/bin/env bash
# Self-test for android-kit: syntax checks and version parsing. Needs no Android tools.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for f in "$ROOT"/bin/*.sh; do bash -n "$f"; done
echo "syntax ok"

cat > "$tmp/build.gradle.kts" <<'EOF'
android {
    defaultConfig {
        applicationId = "ai.glint.app"
        versionCode = 7
        versionName = "0.3.4"
    }
}
EOF
cat > "$tmp/build.gradle" <<'EOF'
android {
    defaultConfig {
        versionCode 12
        versionName "0.9.1"
    }
}
EOF

[ "$(bash "$ROOT/bin/version.sh" name "$tmp/build.gradle.kts")" = "0.3.4" ]
[ "$(bash "$ROOT/bin/version.sh" code "$tmp/build.gradle.kts")" = "7" ]
[ "$(bash "$ROOT/bin/version.sh" name "$tmp/build.gradle")" = "0.9.1" ]
[ "$(bash "$ROOT/bin/version.sh" code "$tmp/build.gradle")" = "12" ]
echo "version parse ok"

if bash "$ROOT/bin/version.sh" name "$tmp/nope" >/dev/null 2>&1; then
    echo "missing file did not fail" >&2
    exit 1
fi
bash "$ROOT/bin/apk-build.sh" --help >/dev/null
bash "$ROOT/bin/apk-publish.sh" --help >/dev/null
echo "android-kit selftest passed"
