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
    <key>CFBundleShortVersionString</key><string>2.7.110</string>
    <key>CFBundleVersion</key><string>110</string>
    <key>CFBundleIdentifier</key><string>io.github.possiblypengu.readileaf</string>
  </dict></plist>`;
  writeFileSync(join(dir, "ReadiLeaf.ipa"), zipSync({ "Payload/ReadiLeaf.app/Info.plist": strToU8(plist) }));
  writeFileSync(join(dir, "gh"), `#!/usr/bin/env node
import fs from "node:fs";
const args = process.argv.slice(2);
fs.appendFileSync(process.env.RELEASE_LOG, JSON.stringify(args) + "\\n");
if (args[0] === "api") {
  if (process.env.TIP) process.stdout.write(process.env.TIP + "\\n");
  process.exit(0);
}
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
  it("publishes a complete build as a release before replacing the rolling aliases", () => {
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const commands = calls();
    // every green build is a release, tagged with the version the build carries (ios-build.yml: 2.7 and build 110)
    const create = commands.find((c) => c[1] === "create" && c[2] === "v2.7.110");
    expect(create).toBeDefined();
    expect(create).not.toContain("--prerelease");
    expect(create).toContain("ReadiLeaf 2.7.110");
    const publish = commands.findIndex((c) => c[1] === "edit" && c[2] === "v2.7.110");
    expect(commands[publish]).toContain("--latest");
    const rolling = commands.findIndex((c) => c[1] === "upload" && c[2] === "ios-latest");
    expect(publish).toBeGreaterThan(-1);
    expect(rolling).toBeGreaterThan(publish);
    expect(commands.some((c) => c.includes("delete"))).toBe(false);
    const feed = JSON.parse(readFileSync(join(dir, "update.json")));
    // what Settings → Updates reads: the newest build first, its own IPA (never the rolling alias), read off the IPA
    expect(feed.channel).toBeUndefined();
    expect(feed.bundleIdentifier).toBe("io.github.possiblypengu.readileaf");
    expect(feed.builds[0]).toMatchObject({
      version: "2.7.110",
      build: 110,
      ipa: "https://github.com/owner/repo/releases/download/v2.7.110/ReadiLeaf.ipa",
    });
    expect(feed.builds[0].notes).toContain("ReadiLeaf 2.7.110");
    // the one store source FlareStore adds goes out with the app's own feed: this build, its own IPA
    const source = JSON.parse(readFileSync(join(dir, "altstore.json")));
    // FlareStore lists `version`, compares it to choose the newest, and compares it with the installed app's: the
    // build's own version, nothing after it
    expect(source.apps[0].versions[0]).toMatchObject({
      version: "2.7.110",
      buildVersion: "110",
      downloadURL: "https://github.com/owner/repo/releases/download/v2.7.110/ReadiLeaf.ipa",
    });
    expect(source.apps[0].version).toBe("2.7.110");
    // not "ReadiLeaf": FlareStore links that name to another developer's App Store app
    expect(source.apps[0].name).toBe("ReadiLeaf Reader");
    // a full UTC timestamp: a bare date reads as midnight UTC, a day early west of Greenwich
    expect(source.apps[0].versions[0].date).toMatch(/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
    expect(source.apps[0].versions[0].localizedDescription).toMatch(/^ReadiLeaf 2\.7\.110/);
    expect(commands.some((c) => c.some((a) => String(a).includes("altstore.json")))).toBe(true);
  });

  it("tags the release at the build's commit only while it is the branch's tip", () => {
    const tip = run({ TIP: "a".repeat(40) });
    expect(tip.status, tip.stderr).toBe(0);
    const atTip = calls().find((c) => c[1] === "create" && c[2] === "v2.7.110");
    expect(atTip).toContain("--target");
    // a later push moves the tip past the build's commit: the workflow's token cannot tag it (it answers
    // 403), so the tag is made where the branch is and no --target is sent
    const moved = run({ TIP: "b".repeat(40) });
    expect(moved.status, moved.stderr).toBe(0);
    const after = calls()
      .filter((c) => c[1] === "create" && c[2] === "v2.7.110")
      .pop();
    expect(after).not.toContain("--target");
  });

  it("lists the builds from before every build was a release below the releases after them", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
# stands in for the published feeds: write each where -o says
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
case "$out" in
  *altstore*) cat > "$out" <<'JSON'
{"apps":[{"downloadURL":"https://github.com/owner/repo/releases/download/ios-latest/ReadiLeaf.ipa","versions":[
  {"version":"2.7.0 nightly 109","buildVersion":"109","date":"2026-12-12T10:00:00Z","localizedDescription":"Nightly · Build 109.","downloadURL":"https://github.com/owner/repo/releases/download/ios-build-41/ReadiLeaf.ipa"},
  {"version":"2.7.0.108 nightly","buildVersion":"108","date":"2026-12-11T10:00:00Z","localizedDescription":"Nightly · Build 108.","downloadURL":"https://github.com/owner/repo/releases/download/ios-build-40/ReadiLeaf.ipa"},
  {"version":"2.7.0 stable","buildVersion":"13","date":"2026-10-22","localizedDescription":"Stable · Released.","downloadURL":"https://github.com/owner/repo/releases/download/v2.7.0/ReadiLeaf.ipa"},
  {"version":"2.6.0","buildVersion":"100","localizedDescription":"Nightly · Build 100.","downloadURL":"https://github.com/owner/repo/releases/download/ios-latest/ReadiLeaf.ipa"}
]}]}
JSON
  ;;
  *) echo '{"builds":[]}' > "$out" ;;
esac
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const { versions } = JSON.parse(readFileSync(join(dir, "altstore.json"))).apps[0];
    // a nightly of then carried its release's version for every build, and FlareStore read the words after it as a
    // pre-release: it is listed with its build number as the version's last part now, and the release of then as its
    // own version — all below this release; the row left on a rolling alias is dropped
    expect(versions.map((v) => v.version)).toEqual(["2.7.110", "2.7.0.109", "2.7.0.108", "2.7.0"]);
    expect(versions.map((v) => v.buildVersion)).toEqual(["110", "109", "108", "13"]);
    expect(versions[3].date).toBe("2026-10-22T12:00:00Z");
  });

  it("fills a build the source missed in from the update feed, once, its bare date taken as noon UTC", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
case "$out" in
  *altstore*) cat > "$out" <<'JSON'
{"apps":[{"versions":[
  {"version":"2.7.0.105 nightly","buildVersion":"105","date":"2026-12-10","localizedDescription":"Nightly · Build 105.","downloadURL":"https://github.com/owner/repo/releases/download/ios-build-30/ReadiLeaf.ipa"}
]}]}
JSON
  ;;
  *) cat > "$out" <<'JSON'
{"channel":"nightly","builds":[
  {"version":"2.7.109","build":109,"date":"2026-12-13","notes":"ReadiLeaf 2.7.109.","ipa":"https://github.com/owner/repo/releases/download/v2.7.109/ReadiLeaf.ipa","size":7},
  {"version":"2.7.0","build":107,"date":"2026-12-12","notes":"Build 107.","ipa":"https://github.com/owner/repo/releases/download/ios-build-40/ReadiLeaf.ipa","size":7},
  {"version":"2.7.0","build":105,"date":"2026-12-10","notes":"Build 105.","ipa":"https://github.com/owner/repo/releases/download/ios-build-30/ReadiLeaf.ipa","size":7}
]}
JSON
  ;;
esac
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const { versions } = JSON.parse(readFileSync(join(dir, "altstore.json"))).apps[0];
    // 109 and 107 were only in the update feed; 105 was in both and is listed once. A release keeps its own version;
    // a nightly of then (its version's last part not its build) is listed with its build number after it.
    expect(versions.map((v) => v.version)).toEqual(["2.7.110", "2.7.109", "2.7.0.107", "2.7.0.105"]);
    expect(versions[2]).toMatchObject({ date: "2026-12-12T12:00:00Z", buildVersion: "107" });
  });

  it("carries the published history forward, newest first, and drops rows that point at a rolling alias", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
# stands in for the published feed: write it where -o says
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
cat > "$out" <<'JSON'
{"builds":[{"version":"2.6.0","build":100,"ipa":"https://github.com/owner/repo/releases/download/ios-build-41/ReadiLeaf.ipa"},
           {"version":"2.6.0","build":99,"ipa":"https://github.com/owner/repo/releases/download/ios-latest/ReadiLeaf.ipa"},
           {"version":"2.7.0","build":110,"ipa":"https://github.com/owner/repo/releases/download/ios-build-40/ReadiLeaf.ipa"}]}
JSON
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const feed = JSON.parse(readFileSync(join(dir, "update.json")));
    expect(feed.builds.map((b) => b.build)).toEqual([110, 100]);
    expect(feed.builds[0].ipa).toContain("/v2.7.110/");
  });

  it("drops the app's earlier names from the update feed and points the rest at this repository", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
case "$out" in
  *altstore*) echo '{"apps":[{"versions":[]}],"news":[]}' > "$out" ;;
  *) cat > "$out" <<'JSON'
{"builds":[
  {"version":"2.6.0","build":100,"date":"2026-12-10","notes":"Turnleaf 2.6.0 · abc","ipa":"https://github.com/owner/Turnleaf/releases/download/v2.6.0/Turnleaf.ipa","size":7},
  {"version":"2.7.108","build":108,"date":"2026-12-11","notes":"Turnleaf 2.7.108 · ghi","ipa":"https://github.com/owner/Turnleaf/releases/download/v2.7.108/ReadiLeaf.ipa","size":7}
]}
JSON
  ;;
esac
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const feed = JSON.parse(readFileSync(join(dir, "update.json")));
    // a Turnleaf IPA is another install and is dropped; a ReadiLeaf build published under the old
    // repository name stays, pointed at this repository
    expect(feed.builds.map((b) => b.build)).toEqual([110, 108]);
    expect(feed.builds[1].ipa).toBe("https://github.com/owner/repo/releases/download/v2.7.108/ReadiLeaf.ipa");
    expect(feed.builds[1].notes).toContain("ReadiLeaf 2.7.108");
  });

  it("drops the app's earlier names from the store source, pointing everything else at ReadiLeaf", () => {
    writeFileSync(join(dir, "curl"), `#!/usr/bin/env bash
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
case "$out" in
  *altstore*) cat > "$out" <<'JSON'
{"apps":[{"versions":[
  {"version":"2.6.0","buildVersion":"100","date":"2026-12-10T10:00:00Z","localizedDescription":"Turnleaf 2.6.0 · abc","downloadURL":"https://github.com/owner/Turnleaf/releases/download/v2.6.0/Turnleaf.ipa"},
  {"version":"2.5.0","buildVersion":"99","date":"2026-12-09T10:00:00Z","localizedDescription":"Pageturner 2.5.0 · def","downloadURL":"https://github.com/owner/PageTurner/releases/download/v2.5.0/Pageturner.ipa"},
  {"version":"2.7.108","buildVersion":"108","date":"2026-12-11T10:00:00Z","localizedDescription":"ReadiLeaf 2.7.108 · ghi","downloadURL":"https://github.com/owner/Turnleaf/releases/download/v2.7.108/ReadiLeaf.ipa"}
]}],
 "news":[
  {"title":"Turnleaf 2.6.0","identifier":"release-100","date":"2026-12-10T10:00:00Z","url":"https://github.com/owner/Turnleaf/releases","appID":"io.github.possiblypengu.turnleaf"},
  {"title":"ReadiLeaf 2.7.108","identifier":"release-108","date":"2026-12-11T10:00:00Z","url":"https://github.com/owner/Turnleaf/releases","appID":"io.github.possiblypengu.readileaf"}
 ]}
JSON
  ;;
  *) echo '{"builds":[]}' > "$out" ;;
esac
`, { mode: 0o755 });
    const result = run();
    expect(result.status, result.stderr).toBe(0);
    const source = JSON.parse(readFileSync(join(dir, "altstore.json")));
    const { versions } = source.apps[0];
    expect(versions.map((v) => v.version)).toEqual(["2.7.110", "2.7.108"]);
    expect(versions[1].downloadURL).toBe("https://github.com/owner/repo/releases/download/v2.7.108/ReadiLeaf.ipa");
    expect(source.news.map((n) => n.title)).toEqual(["ReadiLeaf 2.7.110", "ReadiLeaf 2.7.108"]);
    expect(source.news[1].url).toBe("https://github.com/owner/repo/releases");
  });

  it.each(["create:v2.7.110", "edit:v2.7.110"])("does not touch the working release when %s fails", (step) => {
    expect(run({ FAIL_STEP: step }).status).toBe(1);
    expect(calls().some((c) => c[2] === "ios-latest")).toBe(false);
  });

  it("retains the published build when an alias upload fails", () => {
    expect(run({ FAIL_STEP: "upload:ios-latest" }).status).toBe(1);
    expect(calls().some((c) => c[1] === "edit" && c[2] === "v2.7.110")).toBe(true);
    expect(calls().some((c) => c.includes("delete"))).toBe(false);
  });

  it("creates the rolling release on a first publication", () => {
    const result = run({ ROLLING_EXISTS: "0" });
    expect(result.status, result.stderr).toBe(0);
    expect(calls().some((c) => c[1] === "create" && c[2] === "ios-latest")).toBe(true);
  });

  it("rejects an IPA whose version is not a release's before making release requests", () => {
    const plist = `<?xml version="1.0"?><plist version="1.0"><dict>
    <key>CFBundleShortVersionString</key><string>2.7.0 beta</string>
    <key>CFBundleVersion</key><string>110</string>
    <key>CFBundleIdentifier</key><string>io.github.possiblypengu.readileaf</string>
  </dict></plist>`;
    writeFileSync(join(dir, "ReadiLeaf.ipa"), zipSync({ "Payload/ReadiLeaf.app/Info.plist": strToU8(plist) }));
    expect(run().status).not.toBe(0);
    expect(() => calls()).toThrow();
  });

  it("rejects a damaged IPA before making release requests", () => {
    writeFileSync(join(dir, "ReadiLeaf.ipa"), "not a zip");
    expect(run().status).not.toBe(0);
    expect(() => calls()).toThrow();
  });
});
