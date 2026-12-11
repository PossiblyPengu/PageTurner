#!/usr/bin/env python3
"""Write the one source that lists every app (apps.json), out of each app's own AltStore / SideStore feed.

usage: make-apps-source.py <manifest.json> <out.json> [--own FEED] [--token TOKEN]

`manifest.json` (`Tools/apps.json`) carries the source's own fields — its name, identifier, subtitle,
description, icon, tint, website and canonical `sourceURL` — and `feeds`: each app's own feed, in the order
the apps are listed. A feed is fetched over https (with `--token`, for one in a private repository), or
read from disk when it is a path.

`--own` is a feed this run has just written (Pageturner's, from the build being published): its apps come
first and replace any a feed carries with the same bundle id, so the build in hand is listed rather than
the one a feed still serves. A feed that cannot be read is left out with a warning — one app's outage
never empties the source — and an app that names no bundle id, or no file to download, is left out too.

Each app keeps what its own feed said. AltStore reads the app-level fields and SideStore the `versions`
rows, and a feed that carries only one of the two would otherwise be listed with the other missing: the
fields are filled from the newest row, and an app that lists only the fields gets the row too. `news` is
every feed's, newest first, ten at most, so the source says what changed across all of them.
"""
import json
import sys
import urllib.request
from pathlib import Path

args, flags = [], {}
i = 1
while i < len(sys.argv):
    if sys.argv[i].startswith("--"):
        flags[sys.argv[i]] = sys.argv[i + 1] if i + 1 < len(sys.argv) else ""
        i += 2
    else:
        args.append(sys.argv[i])
        i += 1

manifest_path, out = args[0:2]
manifest = json.loads(Path(manifest_path).read_text())
token = flags.get("--token") or ""


def read(where):
    """One feed, from its address or from disk."""
    if where.startswith(("http://", "https://")):
        request = urllib.request.Request(where, headers={"User-Agent": "pageturner-apps-source"})
        if token:
            request.add_header("Authorization", f"Bearer {token}")
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.loads(response.read().decode("utf-8"))
    return json.loads(Path(where).read_text())


def filled(app):
    """An app entry both apps read: what AltStore takes from the app and SideStore from its newest row, so
    a feed that lists only one of them is not listed with the other missing."""
    app = dict(app)
    rows = [row for row in (app.get("versions") or []) if isinstance(row, dict) and row.get("downloadURL")]
    if not rows and app.get("downloadURL"):
        # only the app's own fields: the row SideStore's version list needs is made from them
        pairs = (("version", "version"), ("buildVersion", "buildVersion"), ("versionDate", "date"),
                 ("versionDescription", "localizedDescription"), ("downloadURL", "downloadURL"),
                 ("size", "size"), ("minOSVersion", "minOSVersion"))
        rows = [{key: app[name] for name, key in pairs if app.get(name) is not None}]
    if rows:
        # a feed lists its rows newest first
        newest = rows[0]
        for key, from_row in (("version", "version"), ("versionDate", "date"),
                              ("versionDescription", "localizedDescription"),
                              ("downloadURL", "downloadURL"), ("size", "size")):
            if app.get(key) is None and newest.get(from_row) is not None:
                app[key] = newest[from_row]
        app["versions"] = rows
    return app


apps, listed, by_bundle = [], set(), {}
news, announced = [], set()


def take(feed, where):
    """What one feed adds: its apps, and its news."""
    for app in feed.get("apps") or []:
        if not isinstance(app, dict) or not app.get("bundleIdentifier"):
            continue
        entry = filled(app)
        if not entry.get("downloadURL"):
            print(f"warning: {entry['bundleIdentifier']} in {where} names no file to download — left out",
                  file=sys.stderr)
            continue
        if entry["bundleIdentifier"] in listed:
            # the same app from another channel: its builds join the list, newest first
            first = by_bundle[entry["bundleIdentifier"]]
            seen = {(v.get("version"), str(v.get("buildVersion"))) for v in first.get("versions", [])}
            for row in entry.get("versions", []):
                if (row.get("version"), str(row.get("buildVersion"))) not in seen:
                    first.setdefault("versions", []).append(row)
            first["versions"].sort(key=lambda row: str(row.get("date") or ""), reverse=True)
            continue
        listed.add(entry["bundleIdentifier"])
        by_bundle[entry["bundleIdentifier"]] = entry
        apps.append(entry)
    for item in feed.get("news") or []:
        if not isinstance(item, dict) or not item.get("identifier") or item["identifier"] in announced:
            continue
        announced.add(item["identifier"])
        news.append(item)


if flags.get("--own"):
    try:
        take(read(flags["--own"]), flags["--own"])
    except Exception as e:
        print(f"warning: {flags['--own']} could not be read ({e}) — this build is not listed first",
              file=sys.stderr)

for where in manifest.get("feeds") or []:
    try:
        take(read(where), where)
    except Exception as e:
        print(f"warning: {where} could not be read ({e}) — its apps are left out", file=sys.stderr)

if not apps:
    raise SystemExit("no app could be read from any feed")

news.sort(key=lambda item: str(item.get("date") or ""), reverse=True)
source = {
    "name": manifest.get("name", "Apps"),
    "identifier": manifest.get("identifier", "io.github.possiblypengu.apps"),
    "subtitle": manifest.get("subtitle", ""),
    "description": manifest.get("description", ""),
    "iconURL": manifest.get("iconURL", ""),
    "tintColor": manifest.get("tintColor", "A0532A"),
    "website": manifest.get("website", ""),
    "featuredApps": [apps[0]["bundleIdentifier"]],
    "apps": apps,
    "news": news[:10],
}
if manifest.get("sourceURL"):
    source["sourceURL"] = manifest["sourceURL"]   # SideStore: re-fetch the feed from its canonical address
Path(out).parent.mkdir(parents=True, exist_ok=True)
Path(out).write_text(json.dumps(source, indent=2) + "\n")
print(f"{len(apps)} app(s): {', '.join(app['bundleIdentifier'] for app in apps)} -> {out}")
