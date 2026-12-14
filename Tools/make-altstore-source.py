#!/usr/bin/env python3
"""Write the one store source (altstore.json) for a built Pageturner.ipa — the feed FlareStore adds, which
AltStore and SideStore read too. It carries **both** channels in one list: every tagged release (stable) and
every green build on main (nightly), newest first, each row saying which it is — so one source added once is
every build, with no second address to add. The app's own Settings → Updates reads `update.json` instead
(`make-update-feed.py`); this is only the source a signing store browses.

usage: make-altstore-source.py <Pageturner.ipa> <owner/repo> <download-url> <out.json> <channel>
                               [--alias-url URL] [--notes FILE] [--previous FILE] [--news-url URL]
                               [--source-url URL]

`channel` is "stable" (a tagged release) or "nightly" (a green build on main): it is what this build's row is
called, and its news item. `download-url` is the immutable URL of *this* build's IPA (its release tag) — it is
what the new `versions` row keeps. `--alias-url` is the rolling alias (ios-latest / ios-stable) the app-level
fields point at, so the store's own button always fetches the newest build. `--previous` merges the published
source's rows forward — newest first, ten of each channel at most, so neither channel can push the other out of
the list; a row left on a rolling alias is dropped, since under an old build's name it would install today's
IPA. `--notes` is the "what's new" text for this build and its news item. `--news-url` is where a tap on the
news item goes. `--source-url` is the feed's own canonical address.

The version, build number, minimum iOS and bundle id are read from the IPA itself, so the source can never
disagree with the file it points at — and the `privacy` map is every NS*UsageDescription key in its Info.plist,
because AltStore checks the list against the download and refuses a mismatch.
SideStore reads the app-level fields, AltStore the `versions` list; both are written.
"""
import json
import plistlib
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

# what each row says it is, so the one list reads as both channels
LABELS = {"stable": "Stable · ", "nightly": "Nightly · "}
# how many rows each channel keeps: neither can crowd the other out of the list
PER_CHANNEL = 10

args, flags = [], {}
i = 1
while i < len(sys.argv):
    if sys.argv[i].startswith("--"):
        if i + 1 < len(sys.argv):
            flags[sys.argv[i]] = sys.argv[i + 1]
        i += 2
    else:
        args.append(sys.argv[i])
        i += 1

if len(args) < 5:
    sys.exit(__doc__)
ipa, repo, download_url, out, channel = args[0:5]
if channel not in LABELS:
    sys.exit(f"channel must be stable or nightly, not {channel!r}")
alias_url = flags.get("--alias-url", download_url)
previous = flags.get("--previous")
news_url = flags.get("--news-url", f"https://github.com/{repo}/releases")
source_url = flags.get("--source-url")
notes_file = flags.get("--notes")

with zipfile.ZipFile(ipa) as z:
    damaged = z.testzip()
    if damaged:
        raise ValueError(f"Damaged IPA entry: {damaged}")
    name = next(n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2)
    info = plistlib.loads(z.read(name))
version = info["CFBundleShortVersionString"]
build = str(info["CFBundleVersion"])
bundle = info["CFBundleIdentifier"]
minos = info.get("MinimumOSVersion", "17.0")
# AltStore checks this map against the installed IPA and refuses a mismatch — take the real keys.
privacy = {k: v for k, v in info.items() if k.startswith("NS") and k.endswith("UsageDescription")}

size = Path(ipa).stat().st_size
date = datetime.now(timezone.utc).strftime("%Y-%m-%d")
raw = f"https://raw.githubusercontent.com/{repo}/main"
description = (
    "A reader and audiobook player for your own book files — EPUB, PDF, comics and audiobooks — with neural and "
    "device read-aloud voices and word, line and sentence highlighting. BookMaster tracks your reading."
)
notes = f"Build {build}. See the repository for what changed."
if notes_file:
    text = Path(notes_file).read_text().strip()
    if text:
        notes = text[:1200]
labelled = LABELS[channel] + notes
first_line = next((l for l in notes.splitlines() if l.strip() and not l.startswith("#")), "")
caption = (first_line or f"{version} · build {build}")[:140]

entry = {
    "version": version,
    "buildVersion": build,
    "date": date,
    "localizedDescription": labelled,
    "downloadURL": download_url,
    "size": size,
    "minOSVersion": minos,
}
versions = [entry]
news = [{
    "title": f"Pageturner {version} — {channel} build {build}",
    "identifier": f"{channel}-{build}",
    "caption": caption,
    "date": date,
    "notify": channel == "stable",
    "url": news_url,
    "appID": bundle,
}]


def row_channel(row):
    """The channel a published row came from: the label this script writes, or None for a row from before it."""
    text = row.get("localizedDescription") or ""
    return next((c for c, label in LABELS.items() if text.startswith(label)), None)


if previous:
    try:
        old = json.loads(Path(previous).read_text())
        seen = {(version, build)}
        kept = {channel: 1}
        for v in old.get("apps", [{}])[0].get("versions", []):
            key = (v.get("version"), str(v.get("buildVersion")))
            # rows left on the rolling alias would install today's IPA under an old build's name
            rolling = "/ios-latest/" in v.get("downloadURL", "") or "/ios-stable/" in v.get("downloadURL", "")
            if key in seen or rolling:
                continue
            row = row_channel(v)
            if row is not None and kept.get(row, 0) >= PER_CHANNEL:
                continue
            seen.add(key)
            if row is not None:
                kept[row] = kept.get(row, 0) + 1
            versions.append(v)
        old_ids = {n["identifier"] for n in news}
        for n in old.get("news", []):
            if n.get("identifier") not in old_ids:
                old_ids.add(n["identifier"])
                news.append(n)
            if len(news) >= 10:
                break
    except Exception as e:
        print(f"warning: could not merge previous source ({e}) — starting the history fresh", file=sys.stderr)

app = {
    "name": "Pageturner",
    "bundleIdentifier": bundle,
    "developerName": repo.split("/")[0],
    "subtitle": "Read and listen to your own books",
    "localizedDescription": description,
    "iconURL": f"{raw}/Pageturner/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
    "tintColor": "A0532A",
    "category": "entertainment",
    # no "screenshots": every URL the feed listed pointed at a page the site does not serve
    # SideStore reads these…
    "version": version,
    "versionDate": date,
    "versionDescription": labelled,
    "downloadURL": alias_url,
    "size": size,
    # …AltStore reads this, and it is the one list both channels' builds are in
    "versions": versions,
    "appPermissions": {"entitlements": [], "privacy": privacy},
}
source = {
    "name": "Pageturner",
    "identifier": f"{bundle}.source",
    "subtitle": "Released and green builds",
    "description": "Every tagged release of Pageturner and every green build on main, newest first in one "
                   "list — each row says which it is.",
    "iconURL": f"{raw}/Pageturner/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
    "tintColor": "A0532A",
    "website": f"https://github.com/{repo}",
    "apps": [app],
    "news": news,
}
if source_url:
    source["sourceURL"] = source_url   # re-fetch the feed from its canonical address
Path(out).write_text(json.dumps(source, indent=2) + "\n")
print(f"{bundle} {version} ({build}) {channel}, {size} bytes, {len(versions)} version(s), privacy {sorted(privacy)} -> {out}")
