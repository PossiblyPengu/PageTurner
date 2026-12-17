#!/usr/bin/env python3
"""Write the store source (altstore.json) for a built ReadiLeaf.ipa — the feed FlareStore adds. Every green build on
main is a release, and this is their one list: newest first, each row the build's own version, so one source added
once is every build. The app's own Settings → Updates reads `update.json` instead (`make-update-feed.py`); this is only
the source a signing store browses.

usage: make-altstore-source.py <ReadiLeaf.ipa> <owner/repo> <download-url> <out.json>
                               [--alias-url URL] [--notes FILE] [--previous FILE]... [--news-url URL]
                               [--source-url URL]

`download-url` is the immutable URL of *this* build's IPA (its release tag) — it is what the new `versions` row keeps.
`--alias-url` is the rolling alias (ios-latest) the app-level fields point at, so the store's own button always fetches
the newest build. `--previous` names a published source to carry rows forward from — newest first, fifteen at most. A row
left on a rolling alias is dropped, since under an old build's name it would install today's IPA. Only ReadiLeaf's own
builds are carried: a row of the app before it (its IPA named Turnleaf.ipa or Pageturner.ipa) is another install and
is dropped too, and every row and news item kept points at this repository and calls the app ReadiLeaf. `--notes` is the
"what's new" text for this build and its news item. `--news-url` is where a tap on the news item goes. `--source-url`
is the feed's own canonical address. A `--previous` may also be an update feed (`make-update-feed.py`'s update.json):
its rows fill in builds a source missed.

Each build's version is its own — 2.20.495, the project's major.minor and the build number (`ios-build.yml`) — so it is
the `version` FlareStore lists, compares to choose the newest, and compares with the version the installed app reports.
Rows from before every build was a release are relabelled to sort below the builds after them: a nightly then was
"2.20.0 nightly 490" or "2.20.0.490 nightly", read by FlareStore as a pre-release of 2.20.0 and offered below the
months-old "2.20.0 stable" — it is listed as 2.20.0.490 now, and a tagged release of then as its plain version
(2.20.0). Dates are full UTC timestamps: a bare date is read as midnight UTC and shown a day early west of Greenwich
(an older row's bare date is taken as noon UTC).

The version, build number, minimum iOS and bundle id are read from the IPA itself, so the source can never
disagree with the file it points at — and the `privacy` map is every NS*UsageDescription key in its Info.plist.
Readers that take only the app-level fields get the newest build; the rest read the `versions` list.

The app is listed as "ReadiLeaf Reader", not "ReadiLeaf": FlareStore's "On the App Store" section matches an
app to the App Store by name, and the App Store's "ReadiLeaf" is another developer's app. No App Store app is
called "ReadiLeaf Reader". The installed app's name on the home screen is unchanged.
"""
import json
import plistlib
import re
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

APP_NAME = "ReadiLeaf Reader"   # the name FlareStore lists the app under; see the docstring

# ReadiLeaf's own IPA in every release: the app's earlier names built other installs, so their rows and
# news are dropped; what is kept points at this repository and calls the app ReadiLeaf.
ASSET = "ReadiLeaf.ipa"
REPO_PREFIX = re.compile(r"^https://github\.com/[^/]+/[^/]+/")


def moved(url, repo):
    """A link published under an earlier repository name, pointed at this one."""
    return REPO_PREFIX.sub(f"https://github.com/{repo}/", str(url)) if repo else str(url)


def named(text):
    """A text that opens under one of the app's earlier names, opening under this one."""
    return re.sub(r"^(Turnleaf|Pageturner)\b", "ReadiLeaf", str(text))


# what a row from before every build was a release says it was: a tagged release, or a green build between them
OLD_LABELS = {"stable": "Stable · ", "nightly": "Nightly · "}
# how many builds the list keeps
KEEP = 15

args, flags, previous = [], {}, []
i = 1
while i < len(sys.argv):
    if sys.argv[i] == "--previous" and i + 1 < len(sys.argv):
        previous.append(sys.argv[i + 1])
        i += 2
    elif sys.argv[i].startswith("--"):
        if i + 1 < len(sys.argv):
            flags[sys.argv[i]] = sys.argv[i + 1]
        i += 2
    else:
        args.append(sys.argv[i])
        i += 1

if len(args) < 4:
    sys.exit(__doc__)
ipa, repo, download_url, out = args[0:4]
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


def old_label(row):
    """What a row from before every build was a release says it was ("stable" or "nightly"), or None for a release."""
    text = row.get("localizedDescription") or ""
    return next((c for c, label in OLD_LABELS.items() if text.startswith(label)), None)


def listed_as(row):
    """The version FlareStore lists for a row. A release's is its own, its last part its build number (2.20.495). A
    nightly from before every build was one carried 2.20.0 for every build — written "2.20.0 nightly 484",
    "2.20.0.484 nightly", or plain "2.20.0" in the update feed — and is 2.20.0.484 now; a tagged release of then is its
    plain version, "2.20.0 stable" → 2.20.0."""
    first = (str(row.get("version") or "").split() or [""])[0]
    parts = first.split(".")
    marketing = ".".join(parts[:3])
    build = str(row.get("buildVersion"))
    label = old_label(row)
    if label == "stable":
        return marketing
    if len(parts) > 3:
        return ".".join(parts[:4])   # listed as 2.20.0.484 already
    if label == "nightly" or (len(parts) == 3 and parts[2] != build):
        return f"{marketing}.{build}"
    return marketing


def stamp(when):
    """A full UTC timestamp: a bare date (an older row's) is taken as noon UTC, its day wherever it is read."""
    when = str(when or "")
    return f"{when}T12:00:00Z" if len(when) == 10 else when


def number(row):
    """A row's build number, as a number to sort by; a row that has none goes last."""
    try:
        return int(str(row.get("buildVersion", 0)))
    except ValueError:
        return 0


raw = f"https://raw.githubusercontent.com/{repo}/main"
description = (
    "A reader and audiobook player for your own book files — EPUB, PDF, comics and audiobooks — with neural and "
    "device read-aloud voices and word, line and sentence highlighting. BookMaster tracks your reading."
)
notes = f"ReadiLeaf {version}. See the repository for what changed."
if notes_file:
    text = Path(notes_file).read_text().strip()
    if text:
        notes = text[:1200]
first_line = next((l for l in notes.splitlines() if l.strip() and not l.startswith("#")), "")
caption = (first_line or f"ReadiLeaf {version}")[:140]

entry = {
    "version": version,
    "buildVersion": build,
    "date": date,
    "localizedDescription": notes,
    "downloadURL": download_url,
    "size": size,
    "minOSVersion": minos,
}
versions = [entry]
news = [{
    "title": f"ReadiLeaf {version}",
    "identifier": f"release-{build}",
    "caption": caption,
    "date": date,
    # FlareStore says when a source has a new release itself (each reader chooses how, in its settings)
    "notify": False,
    "url": news_url,
    "appID": bundle,
}]


def from_update_feed(feed):
    """An update feed's rows as source rows, so a build the source missed is listed again. A feed from before every
    build was a release said which channel it was, and its rows say so too."""
    label = OLD_LABELS.get(feed.get("channel"), "")
    return [{
        "version": b.get("version"),
        "buildVersion": str(b.get("build")),
        "date": b.get("date", ""),
        "localizedDescription": label + (b.get("notes") or ""),
        "downloadURL": b.get("ipa", ""),
        "size": b.get("size", 0),
        "minOSVersion": b.get("minOSVersion", minos),
    } for b in feed.get("builds", [])]


# a row is one build: listed once, under the version it is listed as
rows, seen = {}, {(version, build)}
for path in previous:
    try:
        old = json.loads(Path(path).read_text())
        if "builds" in old:
            app = {"versions": from_update_feed(old)}
        else:
            app = (old.get("apps") or [{}])[0]
        for v in app.get("versions", []):
            listed = listed_as(v)
            key = (listed, str(v.get("buildVersion")))
            url = str(v.get("downloadURL", ""))
            # rows left on a rolling alias would install today's IPA under an old build's name,
            # and rows of the app's earlier names install another app altogether
            rolling = "/ios-latest/" in url or "/ios-stable/" in url
            if key in seen or rolling or not listed or url.rsplit("/", 1)[-1] != ASSET:
                continue
            seen.add(key)
            rows[key] = dict(v, version=listed, date=stamp(v.get("date")),
                             downloadURL=moved(url, repo),
                             localizedDescription=named(v.get("localizedDescription") or ""))
        old_ids = {n["identifier"] for n in news}
        for n in old.get("news", []):
            # news of the app's earlier names is another install's
            if n.get("identifier") not in old_ids and n.get("appID") == bundle:
                old_ids.add(n["identifier"])
                news.append(dict(n, title=named(n.get("title") or ""), url=moved(n.get("url") or "", repo)))
    except Exception as e:
        print(f"warning: could not carry {path} forward ({e})", file=sys.stderr)

# newest first — by day, then build number — fifteen at most, so the oldest go first
versions += sorted(rows.values(), key=lambda r: (str(r.get("date", ""))[:10], number(r)), reverse=True)[:KEEP - 1]
news = sorted(news, key=lambda n: n.get("date", ""), reverse=True)[:10]

app = {
    # not plain "ReadiLeaf": FlareStore links an app to the App Store listing of the same name, and another
    # developer's app there is called that. The home screen still says ReadiLeaf (CFBundleDisplayName).
    "name": APP_NAME,
    "bundleIdentifier": bundle,
    "developerName": repo.split("/")[0],
    "subtitle": "Read and listen to your own books",
    "localizedDescription": description,
    "iconURL": f"{raw}/ReadiLeaf/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
    "tintColor": "A0532A",
    "category": "entertainment",
    # no "screenshots": every URL the feed listed pointed at a page the site does not serve
    # readers that take only the app-level fields get the newest build
    "version": version,
    "versionDate": date,
    "versionDescription": notes,
    "downloadURL": alias_url,
    "size": size,
    # FlareStore's version list: every build, newest first
    "versions": versions,
    "appPermissions": {"entitlements": [], "privacy": privacy},
}
source = {
    "name": "ReadiLeaf",
    "identifier": f"{bundle}.source",
    "subtitle": "Every build is a release",
    "description": "Every green build of ReadiLeaf is a release with a version of its own, newest first.",
    "iconURL": f"{raw}/ReadiLeaf/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
    "tintColor": "A0532A",
    "website": f"https://github.com/{repo}",
    "apps": [app],
    "news": news,
}
if source_url:
    source["sourceURL"] = source_url   # re-fetch the feed from its canonical address
Path(out).write_text(json.dumps(source, indent=2) + "\n")
print(f"{bundle} {version} ({build}), {size} bytes, {len(versions)} version(s), privacy {sorted(privacy)} -> {out}")
