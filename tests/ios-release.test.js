import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { mkdtempSync, writeFileSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import process from "node:process";
import { zipSync, strToU8 } from "fflate";

// Each test starts bash, python and a stub `gh` (node) several times: ~2 s on a quiet machine, past the default 5 s on
// a busy CI runner (the first test timed out there once while its neighbours passed).
vi.setConfig({ testTimeout: 30_000 });

let dir;
beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), "pt-release-"));
  const plist = `<?xml version="1.0"?><plist version="1.0"><dict>
    <key>CFBundleShortVersionString</key><string>2.7.0</string>
    <key>CFBundleVersion</key><string>110</string>
    <key>CFBundleIdentifier</key><string>io.github.possiblypengu.pageturner</string>
  </dict></plist>`;
  writeFileSync(join(dir, "Pageturner.ipa"), zipSync({ "Payload/Pageturner.app/Info.plist": strToU8(plist) }));
  writeFileSync(join(dir, "gh"), `#!/usr/bin/env node
import fs from "node:fs";
const args = process.argv.slice(2);
fs.appendFileSync(process.env.RELEASE_LOG, JSON.stringify(args) + "\\n");
if (args[1] === "view") {
  if (args[2] === "ios-latest") process.exit(process.env.ROLLING_EXISTS === "1" ? 0 : 1);
  process.exit(1);
}
if (process.env.FAIL_STEP === args[1] + ":" + args[2]) process.exit(1);
`, { mode: 0o755 });
});
afterEach(() => rmSync(dir, { recursive: true, force: true }));
const run = (extra = {}) => spawnSync("bash", [resolve("Tools/publish-release.sh"), dir, "a".repeat(40), "42"], {
  env: { ...process.env, PATH: `${dir}:${process.env.PATH}`, REPO: "owner/repo", RELEASE_LOG: join(dir, "commands"), ROLLING_EXISTS: "1", ...extra }, encoding: "utf8",
});
const calls = () => readFileSync(join(dir, "commands"), "utf8").trim().split("\n").map(JSON.parse);

// The script hands the update feed to Python, as the runner has it. Where the shell has no
// working python3 (Windows' Store alias answers but runs nothing), there is nothing here to check.
const hasPython = spawnSync("bash", ["-c", "python3 --version"], { encoding: "utf8" }).status === 0;

describe.skipIf(!hasPython)("safe iOS publication", () => {
  it("publishes a complete build before replacing the rolling aliases", () => {
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const commands = calls();
    const publish = commands.findIndex((c) => c[1] === "edit" && c[2] === "ios-build-42");
    const rolling = commands.findIndex((c) => c[1] === "upload" && c[2] === "ios-latest");
    expect(publish).toBeGreaterThan(-1);
    expect(rolling).toBeGreaterThan(publish);
    expect(commands.some((c) => c.includes("delete"))).toBe(false);
    const feed = JSON.parse(readFileSync(join(dir, "update.json")));
    // what Settings → Updates reads: the newest build first, its own IPA (never the rolling alias), read off the IPA
    expect(feed.channel).toBe("nightly");
    expect(feed.bundleIdentifier).toBe("io.github.possiblypengu.pageturner");
    expect(feed.builds[0]).toMatchObject({
      version: "2.7.0",
      build: 110,
      ipa: "https://github.com/owner/repo/releases/download/ios-build-42/Pageturner.ipa",
    });
    expect(feed.builds[0].notes).toContain("Build 42");
    // the one store source FlareStore adds goes out with the app's own feed: this build, its own IPA, its channel said
    const source = JSON.parse(readFileSync(join(dir, "altstore.json")));
    // FlareStore's list shows only `version`, the date and the size: the version says the channel and the build
    expect(source.apps[0].versions[0]).toMatchObject({
      version: "2.7.0 nightly 110",
      buildVersion: "110",
      downloadURL: "https://github.com/owner/repo/releases/download/ios-build-42/Pageturner.ipa",
    });
    expect(source.apps[0].version).toBe("2.7.0 nightly 110");
    // not "Pageturner": FlareStore links that name to another developer's App Store app
    expect(source.apps[0].name).toBe("Pageturner Reader");
    // a full UTC timestamp: a bare date reads as midnight UTC, a day early west of Greenwich
    expect(source.apps[0].versions[0].date).toMatch(/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
    expect(source.apps[0].versions[0].localizedDescription).toMatch(/^Nightly · /);
    expect(commands.some((c) => c.some((a) => String(a).includes("altstore.json")))).toBe(true);
  });

  it("one source lists both channels, newest first, and keeps a row of each", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
# stands in for the published feeds: write each where -o says, by the channel the feed is
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
case "$out" in
  *altstore-stable*) cat > "$out" <<'JSON'
{"apps":[{"downloadURL":"https://github.com/owner/repo/releases/download/ios-stable/Pageturner.ipa","versions":[
  {"version":"2.20.0","buildVersion":"13","localizedDescription":"## Changes since v2.18.0","downloadURL":"https://github.com/owner/repo/releases/download/v2.20.0/Pageturner.ipa"}
]}]}
JSON
  ;;
  *altstore*) cat > "$out" <<'JSON'
{"apps":[{"downloadURL":"https://github.com/owner/repo/releases/download/ios-latest/Pageturner.ipa","versions":[
  {"version":"2.7.0","buildVersion":"109","localizedDescription":"Nightly · Build 109.","downloadURL":"https://github.com/owner/repo/releases/download/ios-build-41/Pageturner.ipa"},
  {"version":"2.7.0","buildVersion":"108","localizedDescription":"Stable · Build 108.","downloadURL":"https://github.com/owner/repo/releases/download/v2.7.0/Pageturner.ipa"},
  {"version":"2.6.0","buildVersion":"100","localizedDescription":"Nightly · Build 100.","downloadURL":"https://github.com/owner/repo/releases/download/ios-latest/Pageturner.ipa"}
]}]}
JSON
  ;;
  *) echo '{"builds":[]}' > "$out" ;;
esac
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const source = JSON.parse(readFileSync(join(dir, "altstore.json")));
    // this build first, then each channel's newest, and the rows left on a rolling alias dropped
    expect(source.apps[0].versions.map((v) => v.buildVersion)).toEqual(["110", "109", "108", "13"]);
    expect(source.apps[0].versions[0].localizedDescription).toMatch(/^Nightly · /);
    // a row from the tagged releases' own feed says which it is, even though that feed never said
    expect(source.apps[0].versions[3].localizedDescription).toMatch(/^Stable · ## Changes since v2\.18\.0/);
    expect(source.apps[0].versions[2].localizedDescription).toMatch(/^Stable · /);
    // what FlareStore shows for each: rows that only differed by build number read apart now
    expect(source.apps[0].versions.map((v) => v.version))
      .toEqual(["2.7.0 nightly 110", "2.7.0 nightly 109", "2.7.0 stable", "2.20.0 stable"]);
  });

  it("fills a build the source missed in from the update feeds, once, its bare date taken as noon UTC", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
case "$out" in
  *altstore-stable*) rm -f "$out"; exit 22 ;;
  *altstore*) cat > "$out" <<'JSON'
{"apps":[{"versions":[
  {"version":"2.7.0","buildVersion":"105","date":"2026-12-10","localizedDescription":"Nightly · Build 105.","downloadURL":"https://github.com/owner/repo/releases/download/ios-build-30/Pageturner.ipa"}
]}]}
JSON
  ;;
  *update-stable*) cat > "$out" <<'JSON'
{"channel":"stable","builds":[{"version":"2.6.0","build":12,"date":"2026-12-01","notes":"Released.","ipa":"https://github.com/owner/repo/releases/download/v2.6.0/Pageturner.ipa","size":5}]}
JSON
  ;;
  *) cat > "$out" <<'JSON'
{"channel":"nightly","builds":[
  {"version":"2.7.0","build":107,"date":"2026-12-12","notes":"Build 107.","ipa":"https://github.com/owner/repo/releases/download/ios-build-40/Pageturner.ipa","size":7},
  {"version":"2.7.0","build":105,"date":"2026-12-10","notes":"Build 105.","ipa":"https://github.com/owner/repo/releases/download/ios-build-30/Pageturner.ipa","size":7}
]}
JSON
  ;;
esac
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const { versions } = JSON.parse(readFileSync(join(dir, "altstore.json"))).apps[0];
    // 107 was only in the update feed; 105 was in both and is listed once; the stable feed's release is there too
    expect(versions.map((v) => v.version))
      .toEqual(["2.7.0 nightly 110", "2.7.0 nightly 107", "2.7.0 nightly 105", "2.6.0 stable"]);
    expect(versions[1]).toMatchObject({ date: "2026-12-12T12:00:00Z", localizedDescription: "Nightly · Build 107." });
    expect(versions[3]).toMatchObject({ buildVersion: "12", localizedDescription: "Stable · Released." });
  });

  it("carries the published history forward, newest first, and drops rows that point at a rolling alias", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
# stands in for the published feed: write it where -o says
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
cat > "$out" <<'JSON'
{"builds":[{"version":"2.6.0","build":100,"ipa":"https://github.com/owner/repo/releases/download/ios-build-41/Pageturner.ipa"},
           {"version":"2.6.0","build":99,"ipa":"https://github.com/owner/repo/releases/download/ios-latest/Pageturner.ipa"},
           {"version":"2.7.0","build":110,"ipa":"https://github.com/owner/repo/releases/download/ios-build-40/Pageturner.ipa"}]}
JSON
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const feed = JSON.parse(readFileSync(join(dir, "update.json")));
    expect(feed.builds.map((b) => b.build)).toEqual([110, 100]);
    expect(feed.builds[0].ipa).toContain("ios-build-42");
  });

  it.each(["create:ios-build-42", "edit:ios-build-42"])("does not touch the working release when %s fails", (step) => {
    expect(run({ FAIL_STEP: step }).status).toBe(1);
    expect(calls().some((c) => c[2] === "ios-latest")).toBe(false);
  });

  it("retains the published build when an alias upload fails", () => {
    expect(run({ FAIL_STEP: "upload:ios-latest" }).status).toBe(1);
    expect(calls().some((c) => c[1] === "edit" && c[2] === "ios-build-42")).toBe(true);
    expect(calls().some((c) => c.includes("delete"))).toBe(false);
  });

  it("creates the rolling release on a first publication", () => {
    const result = run({ ROLLING_EXISTS: "0" });
    expect(result.status, result.stderr).toBe(0);
    expect(calls().some((c) => c[1] === "create" && c[2] === "ios-latest")).toBe(true);
  });

  it("rejects a damaged IPA before making release requests", () => {
    writeFileSync(join(dir, "Pageturner.ipa"), "not a zip");
    expect(run().status).not.toBe(0);
    expect(() => calls()).toThrow();
  });
});
