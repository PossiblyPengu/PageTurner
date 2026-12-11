#!/usr/bin/env bash
# One source for every app: apps.json, written out of each app's own feed (Tools/apps.json lists them) and
# published as the rolling `apps-latest` release, so a source added once in AltStore or SideStore lists every
# app and offers each one's newest build. Usage:
#   REPO=owner/repo Tools/publish-apps-source.sh <dir> [altstore.json]
# The second argument is a feed this run has just written (Pageturner's, from the build being published): its
# apps are listed first, ahead of what the published feeds still serve, so a fresh build is never missed.
# SOURCES_TOKEN (a token that can read another app's private feed) is passed through when it is set.
set -euo pipefail
OUT=${1:?Pass the directory to write apps.json in}
OWN=${2:-}
: "${REPO:?Set REPO to owner/repo}"
HERE=$(cd "$(dirname "$0")" && pwd)
TOKEN=${SOURCES_TOKEN:-}
mkdir -p "$OUT"
ARGS=("$HERE/make-apps-source.py" "$HERE/apps.json" "$OUT/apps.json")
if [ -n "$OWN" ]; then ARGS+=(--own "$OWN"); fi
if [ -n "$TOKEN" ]; then ARGS+=(--token "$TOKEN"); fi
python3 "${ARGS[@]}"

TAG="apps-latest"
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$TAG" "$OUT/apps.json" --repo "$REPO" --clobber
  gh release edit "$TAG" --repo "$REPO" --title "Every app — one source" --prerelease
else
  gh release create "$TAG" "$OUT/apps.json" --repo "$REPO" \
    --title "Every app — one source" \
    --notes "One source for every app, written out of each app's own feed." --prerelease
fi
