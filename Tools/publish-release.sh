#!/usr/bin/env bash
# Publishes a green build on main as a release of its own: every green build is one. It is tagged with the version
# ios-build.yml gave it (v2.20.495: the project's major.minor and the build number), carries the IPA, update.json and
# altstore.json, and becomes GitHub's "Latest" release. Then the rolling `ios-latest` release — which
# readileaf.pages.dev/ReadiLeaf.ipa, /update.json and /flarestore.json point at — takes the same three files.
set -euo pipefail

OUT=${1:?Pass the directory containing ReadiLeaf.ipa}
SHA=${2:?Pass the build commit}
RUN=${3:?Pass the build run id}
: "${REPO:?Set REPO to owner/repo}"
[[ "$RUN" =~ ^[0-9]+$ ]] || { echo "Invalid build run id" >&2; exit 1; }

# the release is named by the version the build carries, read off the IPA itself (a damaged one stops here, before
# anything is published)
VERSION=$(python3 -I - "$OUT/ReadiLeaf.ipa" <<'PY'
import plistlib, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    name = next(n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2)
    print(plistlib.loads(z.read(name))["CFBundleShortVersionString"])
PY
)
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "Invalid version in the IPA: $VERSION" >&2; exit 1; }

TAG="v$VERSION"
URL="https://github.com/$REPO/releases/download/$TAG/ReadiLeaf.ipa"
FEED="https://github.com/$REPO/releases/download/ios-latest/update.json"

# the published feed carries the history forward; a missing one just means this is the first
PREV="$OUT/update-prev.json"
curl -sfL "$FEED" -o "$PREV" 2>/dev/null || rm -f "$PREV"

NOTES="$OUT/release-notes.md"
{
  echo "ReadiLeaf $VERSION · ${SHA:0:7}"
  git log --no-merges --pretty='- %s' -3 "$SHA" 2>/dev/null || true
} > "$NOTES"
cat > "$NOTES.release" <<NOTES
ReadiLeaf $VERSION from [run $RUN](https://github.com/$REPO/actions/runs/$RUN), commit [${SHA:0:7}](https://github.com/$REPO/commit/$SHA). Unsigned: install it with FlareStore (the source https://readileaf.pages.dev/flarestore.json), or with Sideloadly from a computer.

**This release's IPA:** $URL
NOTES

python3 "$(dirname "$0")/make-update-feed.py" "$OUT/ReadiLeaf.ipa" "$URL" "$OUT/update.json" \
  --notes "$NOTES" $([ -f "$PREV" ] && printf '%s' "--previous $PREV")

# The store source FlareStore adds: one source, one address, every release newest first — the rows already published
# are carried forward, and the update feed's fill in any build the source missed (this build's feed was just written).
ALT_FEED="https://github.com/$REPO/releases/download/ios-latest/altstore.json"
ALT_PREV="$OUT/altstore-prev.json"
curl -sfL "$ALT_FEED" -o "$ALT_PREV" 2>/dev/null || rm -f "$ALT_PREV"
python3 "$(dirname "$0")/make-altstore-source.py" "$OUT/ReadiLeaf.ipa" "$REPO" "$URL" "$OUT/altstore.json" \
  --source-url "$ALT_FEED" \
  --notes "$NOTES" \
  $([ -f "$ALT_PREV" ] && printf '%s' "--previous $ALT_PREV") \
  --previous "$OUT/update.json"

# Publish the complete release before touching the rolling one. The feed's rows point at each release's own IPA, so a
# failed replacement there cannot break them. The tag is made at the build's commit while that is the branch's tip: the
# workflow's token cannot tag a commit a later push has moved past (it answers 403), and then the tag is made where
# the branch is now.
TIP=$(gh api "repos/$REPO/commits/main" --jq .sha 2>/dev/null || true)
TARGET=""
if [ "$TIP" = "$SHA" ]; then TARGET=$SHA; fi
if DRAFT=$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq .isDraft 2>/dev/null); then
  if [ "$DRAFT" = true ]; then
    gh release upload "$TAG" "$OUT/ReadiLeaf.ipa" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" --clobber
  fi
else
  gh release create "$TAG" "$OUT/ReadiLeaf.ipa" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" \
    --title "ReadiLeaf $VERSION" --notes-file "$NOTES.release" --draft ${TARGET:+--target "$TARGET"}
fi
gh release edit "$TAG" --repo "$REPO" --draft=false --latest

if gh release view ios-latest --repo "$REPO" >/dev/null 2>&1; then
  gh release upload ios-latest "$OUT/ReadiLeaf.ipa" --repo "$REPO" --clobber
  gh release upload ios-latest "$OUT/update.json" --repo "$REPO" --clobber
  gh release upload ios-latest "$OUT/altstore.json" --repo "$REPO" --clobber
  gh release edit ios-latest --repo "$REPO" --title "ReadiLeaf — latest release ($VERSION)" --notes-file "$NOTES.release" --prerelease
else
  gh release create ios-latest "$OUT/ReadiLeaf.ipa" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" \
    --title "ReadiLeaf — latest release ($VERSION)" --notes-file "$NOTES.release" --prerelease --target "$SHA"
fi
