#!/usr/bin/env bash
# Attach an APK to a GitHub release, named <App>-<version>.apk.
#
#   apk-publish.sh --app PocoCast --version 0.5.5 --tag v0.5.5 --file dist/PocoCast-0.5.5.apk \
#                  [--title "PocoCast 0.5.5"] [--notes-file notes.md] [--draft] [--prerelease]
#
# Uses the GitHub CLI (gh) and its GH_TOKEN environment. Creates the release
# when the tag has none, then replaces the asset of the same name. Prints the
# file size and SHA-256.
set -euo pipefail

APP="" VERSION="" TAG="" FILE="" TITLE="" NOTES_FILE="" DRAFT=0 PRERELEASE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --app) APP=${2:?}; shift 2 ;;
        --version) VERSION=${2:?}; shift 2 ;;
        --tag) TAG=${2:?}; shift 2 ;;
        --file) FILE=${2:?}; shift 2 ;;
        --title) TITLE=${2:?}; shift 2 ;;
        --notes-file) NOTES_FILE=${2:?}; shift 2 ;;
        --draft) DRAFT=1; shift ;;
        --prerelease) PRERELEASE=1; shift ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done
for v in APP VERSION TAG FILE; do
    [ -n "${!v}" ] || { echo "missing --$(echo "$v" | tr 'A-Z' 'a-z')" >&2; exit 2; }
done
case "$APP$VERSION$TAG" in
    */*|*$'\n'*) echo "app, version and tag must not contain '/' or newlines" >&2; exit 2 ;;
esac
[ -f "$FILE" ] || { echo "no such APK: $FILE" >&2; exit 1; }
if [ -n "$NOTES_FILE" ] && [ ! -f "$NOTES_FILE" ]; then
    echo "no such notes file: $NOTES_FILE" >&2; exit 1
fi
command -v gh >/dev/null || { echo "gh (GitHub CLI) is not installed" >&2; exit 1; }
TITLE=${TITLE:-"$APP $VERSION"}

ASSET="${APP}-${VERSION}.apk"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$FILE" "$tmp/$ASSET"
echo "size: $(stat -c %s "$tmp/$ASSET") bytes"
sha256sum "$tmp/$ASSET"

if gh release view "$TAG" >/dev/null 2>&1; then
    gh release upload "$TAG" "$tmp/$ASSET" --clobber
else
    args=(release create "$TAG" "$tmp/$ASSET" --title "$TITLE")
    if [ -n "$NOTES_FILE" ]; then
        args+=(--notes-file "$NOTES_FILE")
    else
        args+=(--generate-notes)
    fi
    [ "$DRAFT" -eq 1 ] && args+=(--draft)
    [ "$PRERELEASE" -eq 1 ] && args+=(--prerelease)
    gh "${args[@]}"
fi
echo "published $ASSET on release $TAG"
