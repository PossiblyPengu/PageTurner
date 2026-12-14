#!/usr/bin/env bash
# Publishes a green build on main: its own release (ios-build-<run>, the IPA, update.json and altstore.json), then the
# rolling `ios-latest` release that pageturner.pages.dev/Pageturner-beta.ipa, /update-nightly.json and
# /flarestore.json point at — the one store source, carrying the stable releases among its rows.
set -euo pipefail

OUT=${1:?Pass the directory containing Pageturner.ipa}
SHA=${2:?Pass the build commit}
RUN=${3:?Pass the build run id}
: "${REPO:?Set REPO to owner/repo}"
[[ "$RUN" =~ ^[0-9]+$ ]] || { echo "Invalid build run id" >&2; exit 1; }

TAG="ios-build-$RUN"
URL="https://github.com/$REPO/releases/download/$TAG/Pageturner.ipa"
FEED="https://github.com/$REPO/releases/download/ios-latest/update.json"

# the published feed carries the history forward; a missing one just means this is the first
PREV="$OUT/update-prev.json"
curl -sfL "$FEED" -o "$PREV" 2>/dev/null || rm -f "$PREV"

NOTES="$OUT/release-notes.md"
{
  echo "Build $RUN · ${SHA:0:7}"
  git log --no-merges --pretty='- %s' -3 "$SHA" 2>/dev/null || true
} > "$NOTES"
cat > "$NOTES.release" <<NOTES
Pageturner from [run $RUN](https://github.com/$REPO/actions/runs/$RUN), commit [${SHA:0:7}](https://github.com/$REPO/commit/$SHA). Unsigned: install it with FlareStore (the source https://pageturner.pages.dev/flarestore.json), or with Sideloadly from a computer.

**This build's IPA:** $URL
NOTES

python3 "$(dirname "$0")/make-update-feed.py" "$OUT/Pageturner.ipa" "$URL" "$OUT/update.json" nightly \
  --notes "$NOTES" $([ -f "$PREV" ] && printf '%s' "--previous $PREV")

# The store source FlareStore adds (the format AltStore and SideStore read too): one source, one address,
# carrying this build and every tagged release — the rows already published are carried forward from both
# channels' own feeds, each row saying which channel it is.
ALT_FEED="https://github.com/$REPO/releases/download/ios-latest/altstore.json"
ALT_PREV="$OUT/altstore-prev.json"
ALT_STABLE="$OUT/altstore-stable.json"
curl -sfL "$ALT_FEED" -o "$ALT_PREV" 2>/dev/null || rm -f "$ALT_PREV"
curl -sfL "https://github.com/$REPO/releases/download/ios-stable/altstore.json" -o "$ALT_STABLE" 2>/dev/null || rm -f "$ALT_STABLE"
# the update feeds too: their rows fill in any build the source missed (this build's feed was just written)
STABLE_FEED="$OUT/update-stable.json"
curl -sfL "https://github.com/$REPO/releases/download/ios-stable/update.json" -o "$STABLE_FEED" 2>/dev/null || rm -f "$STABLE_FEED"
python3 "$(dirname "$0")/make-altstore-source.py" "$OUT/Pageturner.ipa" "$REPO" "$URL" "$OUT/altstore.json" nightly \
  --source-url "$ALT_FEED" \
  --notes "$NOTES" \
  $([ -f "$ALT_PREV" ] && printf '%s' "--previous $ALT_PREV") \
  $([ -f "$ALT_STABLE" ] && printf '%s' "--previous $ALT_STABLE") \
  --previous "$OUT/update.json" \
  $([ -f "$STABLE_FEED" ] && printf '%s' "--previous $STABLE_FEED")

# Publish the complete build before touching the rolling release. The feed's rows point at build-specific IPAs, so a
# failed replacement there cannot break them.
if DRAFT=$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq .isDraft 2>/dev/null); then
  if [ "$DRAFT" = true ]; then
    gh release upload "$TAG" "$OUT/Pageturner.ipa" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" --clobber
  fi
else
  gh release create "$TAG" "$OUT/Pageturner.ipa" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" \
    --title "Pageturner — build $RUN" --notes-file "$NOTES.release" --prerelease --draft --target "$SHA"
fi
gh release edit "$TAG" --repo "$REPO" --draft=false

if gh release view ios-latest --repo "$REPO" >/dev/null 2>&1; then
  gh release upload ios-latest "$OUT/Pageturner.ipa" --repo "$REPO" --clobber
  gh release upload ios-latest "$OUT/update.json" --repo "$REPO" --clobber
  gh release upload ios-latest "$OUT/altstore.json" --repo "$REPO" --clobber
  gh release edit ios-latest --repo "$REPO" --title "Pageturner — latest build" --notes-file "$NOTES.release" --prerelease
else
  gh release create ios-latest "$OUT/Pageturner.ipa" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" \
    --title "Pageturner — latest build" --notes-file "$NOTES.release" --prerelease --target "$SHA"
fi
