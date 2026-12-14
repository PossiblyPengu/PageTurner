#!/usr/bin/env python3
"""Write the one store source (altstore.json) for a built Pageturner.ipa — the feed FlareStore adds, which
AltStore and SideStore read too. It carries **both** channels in one list: every tagged release (stable) and
every green build on main (nightly), newest first, each row saying which it is — so one source added once is
every build, with no second address to add. The app's own Settings → Updates reads `update.json` instead
(`make-update-feed.py`); this is only the source a signing store browses.

usage: make-altstore-source.py <Pageturner.ipa> <owner/repo> <download-url> <out.json> <channel>
                               [--alias-url URL] [--notes FILE] [--previous FILE]... [--news-url URL]
                               [--source-url URL]

`channel` is "stable" (a tagged release) or "nightly" (a green build on main): it is what this build's row is
called, and its news item. `download-url` is the immutable URL of *this* build's IPA (its release tag) — it is
what the new `versions` row keeps. `--alias-url` is the rolling alias (ios-latest / ios-stable) the app-level
fields point at, so the store's own button always fetches the newest build. `--previous` names a published
source to carry rows forward from — give it once per channel, so the one list has both — newest first, ten of
each channel at most, so neither channel can push the other out of the list. A row left on a rolling alias is
dropped, since under an old build's name it would install today's IPA; a row from before the one list said
which it was is labelled with the channel of the feed it came from. `--notes` is the "what's new" text for
this build and its news item. `--news-url` is where a tap on the news item goes. `--source-url` is the feed's
own canonical address. A `--previous` may also be an update feed (`make-update-feed.py`'s update.json, its
`channel` saying which): its rows fill in builds a source missed.

FlareStore's version list shows each row's `version`, its date and its size — not `buildVersion` or the notes —
so `version` carries what tells the rows apart: "2.20.0.484 nightly" for a green build, "2.20.0 stable" for a
release (the app-level `version` is the newest row's). The build number is part of the number, not a word after it:
FlareStore compares versions to choose the newest, and read "2.20.0 nightly 484" as a pre-release of 2.20.0 — older
than "2.20.0 stable", so the release made months before was offered as the newest. "2.20.0.484" is above 2.20.0
however the rest is read, and a later release (2.21.0) is above every nightly before it. AltStore checks `version`
against the IPA and would refuse that; Pageturner is not offered there any more. Dates are full UTC timestamps: a bare date is read as midnight
UTC and shown a day early west of Greenwich (an older row's bare date is taken as noon UTC).

The version, build number, minimum iOS and bundle id are read from the IPA itself, so the source can never
disagree with the file it points at — and the `privacy` map is every NS*UsageDescription key in its Info.plist.
Readers that take only the app-level fields get the newest build; the rest read the `versions` list.

The app is listed as "Pageturner Reader", not "Pageturner": FlareStore's "On the App Store" section matches an
app to the App Store by name, and the App Store's "Pageturner" is another developer's app. No App Store app is
called "Pageturner Reader". The installed app's name on the home screen is unchanged.
"""
import json
import plistlib
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

APP_NAME = "Pageturner Reader"   # the name FlareStore lists the app under; see the docstring

# what each row says it is, so the one list reads as both channels
LABELS = {"stable": "Stable · ", "nightly": "Nightly · "}
# how many rows each channel keeps: neither can crowd the other out of the list
PER_CHANNEL = 10

args, flags, previous = [], {}, []
i = 1
while i < len(sys.argv):
    if sys.argv[i] == "--previous" and i + 1 < len(sys.argv):
        # given once per channel: both feeds' rows go into the one list
        previous.append(sys.argv[i + 1])
        i += 2
    elif sys.argv[i].startswith("--"):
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
date = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def shown(marketing, number, row_as):
    """What FlareStore's list says for a row: the version, (for a green build) its build number as the version's last
    part, and the channel — "2.20.0.484 nightly", "2.20.0 stable"."""
    return f"{marketing}.{number} nightly" if row_as == "nightly" else f"{marketing} stable"


def marketing_of(row):
    """The app's own version in a row's `version`, written any way it has been: "2.20.0", "2.20.0 nightly 484",
    "2.20.0.484 nightly" — the first three parts of its first word."""
    first = (str(row.get("version") or "").split() or [""])[0]
    return ".".join(first.split(".")[:3])


def stamp(when):
    """A full UTC timestamp: a bare date (an older row's) is taken as noon UTC, its day wherever it is read."""
    when = str(when or "")
    return f"{when}T12:00:00Z" if len(when) == 10 else when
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
    "version": shown(version, build, channel),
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
    """The channel a row says it is: the label this script writes, or None for a row from before it."""
    text = row.get("localizedDescription") or ""
    return next((c for c, label in LABELS.items() if text.startswith(label)), None)


def number(row):
    """A row's build number, as a number to sort by; a row that has none goes last."""
    try:
        return int(str(row.get("buildVersion", 0)))
    except ValueError:
        return 0


def from_update_feed(feed):
    """An update feed's rows as source rows, so a build the source missed is listed again."""
    row_as = feed.get("channel") if feed.get("channel") in LABELS else "nightly"
    return [{
        "version": b.get("version"),
        "buildVersion": str(b.get("build")),
        "date": b.get("date", ""),
        "localizedDescription": LABELS[row_as] + (b.get("notes") or ""),
        "downloadURL": b.get("ipa", ""),
        "size": b.get("size", 0),
        "minOSVersion": b.get("minOSVersion", minos),
    } for b in feed.get("builds", [])]


# a row is one build of one channel: the channels count their builds apart
rows, seen = {}, {(channel, build)}
for path in previous:
    try:
        old = json.loads(Path(path).read_text())
        if "builds" in old:
            # an update feed (update.json): its rows say their channel through the feed's own
            app, feed = {"versions": from_update_feed(old)}, old.get("channel", "nightly")
        else:
            app = (old.get("apps") or [{}])[0]
            # a feed written before the one list said nothing: which it is comes from the channel it published
            feed = "stable" if "/ios-stable/" in (app.get("downloadURL") or "") else "nightly"
        for v in app.get("versions", []):
            row_as = row_channel(v) or feed
            key = (row_as, str(v.get("buildVersion")))
            # rows left on a rolling alias would install today's IPA under an old build's name
            rolling = "/ios-latest/" in v.get("downloadURL", "") or "/ios-stable/" in v.get("downloadURL", "")
            if key in seen or rolling:
                continue
            seen.add(key)
            v = dict(v, version=shown(marketing_of(v), v.get("buildVersion"), row_as), date=stamp(v.get("date")))
            if row_channel(v) is None:
                v["localizedDescription"] = LABELS[feed] + (v.get("localizedDescription") or "")
            rows[key] = v
        old_ids = {n["identifier"] for n in news}
        for n in old.get("news", []):
            if n.get("identifier") not in old_ids:
                old_ids.add(n["identifier"])
                news.append(n)
    except Exception as e:
        print(f"warning: could not carry {path} forward ({e})", file=sys.stderr)

# newest first — by day, then build number — so the one list reads as one, and ten of each channel at most
kept = {channel: 1}
for row in sorted(rows.values(), key=lambda r: (str(r.get("date", ""))[:10], number(r)), reverse=True):
    row_as = row_channel(row)
    if row_as is not None and kept.get(row_as, 0) >= PER_CHANNEL:
        continue
    if row_as is not None:
        kept[row_as] = kept.get(row_as, 0) + 1
    versions.append(row)
news = sorted(news, key=lambda n: n.get("date", ""), reverse=True)[:10]

app = {
    # not plain "Pageturner": FlareStore links an app to the App Store listing of the same name, and another
    # developer's app there is called that. The home screen still says Pageturner (CFBundleDisplayName).
    "name": APP_NAME,
    "bundleIdentifier": bundle,
    "developerName": repo.split("/")[0],
    "subtitle": "Read and listen to your own books",
    "localizedDescription": description,
    "iconURL": f"{raw}/Pageturner/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
    "tintColor": "A0532A",
    "category": "entertainment",
    # no "screenshots": every URL the feed listed pointed at a page the site does not serve
    # readers that take only the app-level fields get the newest build
    "version": entry["version"],
    "versionDate": date,
    "versionDescription": labelled,
    "downloadURL": alias_url,
    "size": size,
    # FlareStore's version list: both channels' builds in one list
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
