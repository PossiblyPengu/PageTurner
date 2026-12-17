#!/usr/bin/env python3
"""Write the update feed (update.json) for a built ReadiLeaf.ipa — what Settings → Updates reads to say a newer build
is published. ReadiLeaf is installed with FlareStore (or Sideloadly from a computer): the feed only says which build is newest, what
changed and where its IPA is.

usage: make-update-feed.py <ReadiLeaf.ipa> <download-url> <out.json> [--notes FILE] [--previous FILE]

Every green build on main is a release, and this is their one feed. `download-url` is the immutable URL of *this*
build's IPA (its own release tag), so a row always downloads the build it names. `--previous`
carries the published feed's rows forward (newest first, fifteen at most) so the feed keeps a short history; a row that
points at a rolling alias would download today's IPA under an old build's name, so it is dropped. Only ReadiLeaf's
own builds are carried: a row of the app before it (its IPA named Turnleaf.ipa or Pageturner.ipa) is another install
and is dropped too, and every link kept points at this repository whichever name it was published under. `--notes` is
the "what's new" text.

The version, build number, minimum iOS and bundle id are read from the IPA itself, so the feed can never disagree with
the file it points at. A damaged IPA stops the script before anything is written.

{
  "app": "ReadiLeaf",
  "bundleIdentifier": "io.github.possiblypengu.readileaf",
  "builds": [
    {"version": "2.20.495", "build": 495, "date": "2026-12-12", "notes": "…", "ipa": "https://…/ReadiLeaf.ipa",
     "size": 41234567, "minOSVersion": "17.0"}
  ]
}
"""
import json
import plistlib
import re
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

# ReadiLeaf's own IPA in every release: the app's earlier names built other installs, and their rows are
# dropped; every link left is pointed at this repository.
ASSET = "ReadiLeaf.ipa"


def carried(b, repo):
    """A row of the published feed as it is carried forward: ReadiLeaf's own builds only, their links
    pointed at this repository and their notes under its name."""
    ipa = str(b.get("ipa", ""))
    if ipa.rsplit("/", 1)[-1] != ASSET:
        return None
    if repo:
        ipa = re.sub(r"^https://github\.com/[^/]+/[^/]+/", repo, ipa)
    return dict(b, ipa=ipa, notes=re.sub(r"^(Turnleaf|Pageturner)\b", "ReadiLeaf", str(b.get("notes", ""))))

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

if len(args) < 3:
    sys.exit(__doc__)
ipa, download_url, out = args[0:3]
previous = flags.get("--previous")
notes_file = flags.get("--notes")

with zipfile.ZipFile(ipa) as z:
    damaged = z.testzip()
    if damaged:
        raise ValueError(f"Damaged IPA entry: {damaged}")
    name = next(n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2)
    info = plistlib.loads(z.read(name))
version = info["CFBundleShortVersionString"]
build = int(str(info["CFBundleVersion"]))
bundle = info["CFBundleIdentifier"]
minos = info.get("MinimumOSVersion", "17.0")

notes = f"Build {build}."
if notes_file:
    text = Path(notes_file).read_text().strip()
    if text:
        notes = text[:1200]

row = {
    "version": version,
    "build": build,
    "date": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
    "notes": notes,
    "ipa": download_url,
    "size": Path(ipa).stat().st_size,
    "minOSVersion": minos,
}
builds = [row]
if previous:
    try:
        old = json.loads(Path(previous).read_text())
        repo = "/".join(download_url.split("/")[:5]) + "/" if download_url.startswith("https://github.com/") else ""
        # a build number is one build's, whatever version it was listed under
        seen = {build}
        for b in old.get("builds", []):
            key = int(str(b.get("build", 0)))
            rolling = "/ios-latest/" in b.get("ipa", "") or "/ios-stable/" in b.get("ipa", "")
            kept = carried(b, repo)
            if kept and key not in seen and not rolling:
                seen.add(key)
                builds.append(kept)
            if len(builds) >= 15:
                break
    except Exception as e:
        print(f"warning: could not carry the previous feed forward ({e}) — starting the history fresh", file=sys.stderr)

feed = {"app": "ReadiLeaf", "bundleIdentifier": bundle, "builds": builds}
Path(out).write_text(json.dumps(feed, indent=2) + "\n")
print(f"{bundle} {version} ({build}), {row['size']} bytes, {len(builds)} build(s) -> {out}")
