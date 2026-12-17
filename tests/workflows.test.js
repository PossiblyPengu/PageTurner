import { describe, expect, it } from "vitest";
import { readFileSync, statSync } from "node:fs";
import { resolve } from "node:path";

// ios.yml names what the IPA build reads three times: the push paths and the pull request paths that start a build,
// and the `reads` list main uses to decide whether a branch's IPA is still the build of its commit. One left behind
// when another moves means a change that builds nothing, or a release that is an older commit's IPA.
const root = resolve(import.meta.dirname, "..");
const read = (name) => readFileSync(resolve(root, ".github/workflows", name), "utf8");

// the `paths:` list under one trigger (`push:` or `pull_request:`), as written
function triggerPaths(yml, trigger) {
  const lines = yml.split("\n");
  const at = lines.indexOf(`  ${trigger}:`);
  expect(at, `${trigger}: in the workflow`).toBeGreaterThan(-1);
  const paths = [];
  let inPaths = false;
  for (const line of lines.slice(at + 1)) {
    if (/^ {2}\S/.test(line) || /^\S/.test(line)) break; // the next trigger, or the end of `on:`
    if (/^ {4}paths:/.test(line)) { inPaths = true; continue; }
    if (/^ {4}\S/.test(line)) { inPaths = false; continue; }
    const item = inPaths && line.match(/^ {6}- "([^"]+)"/);
    if (item) paths.push(item[1]);
  }
  return paths;
}

// the `reads=( … )` bash array of the `built` job, in the push paths' own spelling
function readsList(yml) {
  const body = yml.match(/reads=\(([\s\S]*?)\)\n/);
  expect(body, "reads=( … ) in ios.yml").not.toBeNull();
  return body[1].trim().split(/\s+/).map((entry) => {
    const plain = entry.replace(/^'|'$/g, "");
    const excluded = plain.match(/^:\(exclude,glob\)(.+)$/);
    if (excluded) return `!${excluded[1]}`;
    return statSync(resolve(root, plain)).isDirectory() ? `${plain}/**` : plain; // a folder takes all of it, as `Folder/**` does
  });
}

describe("what the iOS build reads", () => {
  const ios = read("ios.yml");
  const push = triggerPaths(ios, "push");

  it("is the same list for a push, a pull request and main's reuse of a branch build", () => {
    expect(push.length).toBeGreaterThan(5);
    expect(triggerPaths(ios, "pull_request")).toEqual(push);
    expect([...readsList(ios)].sort()).toEqual([...push].sort());
  });

  it("names every local action and tool the build runs", () => {
    const build = read("ios-build.yml");
    const used = [
      ...[...build.matchAll(/uses: \.\/(\.github\/actions\/[\w-]+)/g)].map((m) => `${m[1]}/**`),
      ...[...build.matchAll(/\b(Tools\/[\w.-]+\.(?:py|sh|mjs))/g)].map((m) => m[1]),
      ".github/workflows/ios-build.yml",
    ];
    for (const path of new Set(used)) expect(push, `ios.yml's paths name ${path}`).toContain(path);
  });

  it("starts the simulator run for the app's own changes too", () => {
    const sim = triggerPaths(read("ios-sim.yml"), "push");
    const app = push.filter((p) => !p.startsWith(".github/workflows/") && !p.startsWith("Tools/"));
    for (const path of app) expect(sim, `ios-sim.yml's paths name ${path}`).toContain(path);
  });
});
