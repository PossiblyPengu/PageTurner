import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";

// Each test starts Python once or twice: well under a second, but a busy CI runner is why the budget is
// generous rather than the default 5 s.
vi.setConfig({ testTimeout: 30_000 });

const tool = resolve("Tools/make-apps-source.py");

let dir;
beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), "pt-apps-"));
});
afterEach(() => rmSync(dir, { recursive: true, force: true }));

/** An app as a feed describes it: its own fields, its `versions`, or both. */
const app = (bundle, extra = {}) => ({
  name: bundle,
  bundleIdentifier: bundle,
  developerName: "owner",
  subtitle: "subtitle",
  localizedDescription: "description",
  iconURL: `${bundle}.png`,
  tintColor: "A0532A",
  category: "entertainment",
  ...extra,
});

const write = (name, data) => {
  const path = join(dir, name);
  writeFileSync(path, typeof data === "string" ? data : JSON.stringify(data));
  return path;
};

/** The list of feeds, and the source's own fields, in the manifest's shape (Tools/apps.json). */
const manifest = (feeds) => write("manifest.json", {
  name: "Pengu Apps",
  identifier: "io.github.possiblypengu.apps",
  subtitle: "Pageturner, Manitee and the rest",
  description: "One source for every app.",
  iconURL: "https://example.com/icon.png",
  tintColor: "A0532A",
  website: "https://example.com",
  sourceURL: "https://example.com/apps.json",
  feeds,
});

const run = (feeds, options = {}) => {
  const out = join(dir, "apps.json");
  const args = [tool, manifest(feeds), out];
  if (options.own) args.push("--own", write("own.json", options.own));
  const result = spawnSync("python3", args, { encoding: "utf8" });
  const source = result.status === 0 ? JSON.parse(readFileSync(out, "utf8")) : null;
  return { ...result, source };
};

/** Pageturner's feed, as the build being published writes it. */
const pageTurner = () => ({
  apps: [app("io.github.possiblypengu.pageturner", {
    version: "2.21.0",
    versionDate: "2026-12-08",
    versionDescription: "Build 96.",
    size: 1234,
    downloadURL: "https://github.com/owner/repo/releases/download/ios-latest/Pageturner.ipa",
    versions: [{
      version: "2.21.0",
      buildVersion: "96",
      date: "2026-12-08",
      localizedDescription: "Build 96.",
      downloadURL: "https://github.com/owner/repo/releases/download/ios-build-96/Pageturner.ipa",
      size: 1234,
    }],
  })],
  news: [{
    identifier: "nightly-96",
    title: "Pageturner build 96",
    date: "2026-12-08",
    appID: "io.github.possiblypengu.pageturner",
  }],
});

/** A hand-kept source that lists only its versions. */
const manitee = () => ({
  apps: [app("com.manitee.app", {
    versions: [{
      version: "1.0",
      buildVersion: "1",
      date: "2026-12-07T13:24:44Z",
      localizedDescription: "Initial release.",
      downloadURL: "https://github.com/owner/Manitee/releases/download/v1.0/Manitee.ipa",
      size: 6395461,
      minOSVersion: "26.0",
    }],
  })],
});

// The script needs Python 3, as the CI runner has it. Where the shell has none (Windows' Store alias
// answers but runs nothing), there is nothing here to check.
const hasPython = spawnSync("python3", ["--version"], { encoding: "utf8" }).status === 0;

describe.skipIf(!hasPython)("one source for every app", () => {
  it("lists this build's Pageturner first, then each feed's apps", () => {
    const result = run([write("manitee.json", manitee())], { own: pageTurner() });
    expect(result.status, result.stderr).toBe(0);
    const source = result.source;
    expect(source.apps.map((a) => a.bundleIdentifier))
      .toEqual(["io.github.possiblypengu.pageturner", "com.manitee.app"]);
    expect(source.featuredApps).toEqual(["io.github.possiblypengu.pageturner"]);
    expect(source.name).toBe("Pengu Apps");
    expect(source.sourceURL).toBe("https://example.com/apps.json");
    // a feed with only its versions still gets the fields AltStore reads
    const listed = source.apps[1];
    expect([listed.version, listed.versionDate, listed.versionDescription, listed.downloadURL, listed.size])
      .toEqual(["1.0", "2026-12-07T13:24:44Z", "Initial release.",
        "https://github.com/owner/Manitee/releases/download/v1.0/Manitee.ipa", 6395461]);
    expect(source.apps[0].versions[0].downloadURL)
      .toBe("https://github.com/owner/repo/releases/download/ios-build-96/Pageturner.ipa");
  });

  it("makes the row SideStore reads for a feed that lists only the app's fields", () => {
    const fields = {
      apps: [app("com.only.fields", {
        version: "3.0",
        versionDate: "2026-12-01",
        versionDescription: "Third.",
        downloadURL: "https://example.com/Only.ipa",
        size: 99,
      })],
    };
    const result = run([write("fields.json", fields)]);
    expect(result.status, result.stderr).toBe(0);
    expect(result.source.apps[0].versions).toEqual([{
      version: "3.0",
      date: "2026-12-01",
      localizedDescription: "Third.",
      downloadURL: "https://example.com/Only.ipa",
      size: 99,
    }]);
  });

  it("lists an app once when a feed still serves the build in hand", () => {
    const result = run([write("pageturner.json", pageTurner())], { own: pageTurner() });
    expect(result.status, result.stderr).toBe(0);
    expect(result.source.apps.map((a) => a.bundleIdentifier)).toEqual(["io.github.possiblypengu.pageturner"]);
    expect(result.source.apps[0].downloadURL)
      .toBe("https://github.com/owner/repo/releases/download/ios-latest/Pageturner.ipa");
  });

  it("lists the nightly and the stable builds of one app together, newest first", () => {
    const stable = {
      apps: [app("io.github.possiblypengu.pageturner", {
        versions: [{
          version: "2.20.0",
          buildVersion: "95",
          date: "2026-12-01",
          localizedDescription: "Stable 2.20.",
          downloadURL: "https://github.com/owner/repo/releases/download/v2.20.0/Pageturner.ipa",
          size: 1200,
        }],
      })],
    };
    const result = run([write("stable.json", stable)], { own: pageTurner() });
    expect(result.status, result.stderr).toBe(0);
    const listed = result.source.apps.filter((a) => a.bundleIdentifier === "io.github.possiblypengu.pageturner");
    expect(listed).toHaveLength(1);
    expect(listed[0].versions.map((v) => v.buildVersion)).toEqual(["96", "95"]);
  });

  it("leaves a feed it cannot read out, and says so", () => {
    const result = run([join(dir, "missing.json"), write("manitee.json", manitee())]);
    expect(result.status, result.stderr).toBe(0);
    expect(result.stderr).toContain("missing.json");
    expect(result.source.apps.map((a) => a.bundleIdentifier)).toEqual(["com.manitee.app"]);
  });

  it("drops an app with nothing to download, and fails when none is left", () => {
    const result = run([write("nameless.json", {
      apps: [{ name: "No file", bundleIdentifier: "com.no.file" }],
    })]);
    expect(result.status).not.toBe(0);
    expect(result.stderr).toContain("com.no.file");
    expect(run([]).status).not.toBe(0);
    expect(run([write("none.json", { title: "not a feed" })]).status).not.toBe(0);
  });

  it("merges the news newest first, ten at most", () => {
    const older = {
      apps: [app("com.older.app", { downloadURL: "https://example.com/older.ipa" })],
      news: Array.from({ length: 12 }, (_, i) => ({
        identifier: `older-${i}`,
        date: `2025-01-${String(i + 1).padStart(2, "0")}`,
      })),
    };
    const newer = {
      apps: [app("com.newer.app", { downloadURL: "https://example.com/newer.ipa" })],
      news: [
        { identifier: "nightly-96", date: "2026-12-08" },
        // a news item two feeds carry is announced once
        { identifier: "older-5", date: "2025-01-06" },
      ],
    };
    const result = run([write("older.json", older), write("newer.json", newer)]);
    expect(result.status, result.stderr).toBe(0);
    expect(result.source.news).toHaveLength(10);
    expect(result.source.news[0].identifier).toBe("nightly-96");
    expect(result.source.news.filter((n) => n.identifier === "older-5")).toHaveLength(1);
  });
});
