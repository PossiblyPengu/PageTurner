/**
 * backup-contract.test.js — the cross-platform backup format, pinned.
 *
 * A backup made by the web app must restore in the iOS app and the other way
 * round, so this test freezes one small, synthetic v1 backup
 * (`tests/fixtures/backup-v1.zip`) and checks it against both sides:
 *
 *   - the web restore path (`docs/js/backup.js`) states the guards it applies
 *     before touching IndexedDB (app id, v === 1, data.json, book ids, file keys);
 *   - the iOS path (`BackupStore.stage` / `.restoreWeb`, `Library/BackupStore.swift`)
 *     states the record fields it reads. Those expectations are encoded here in
 *     JavaScript — there is no Swift toolchain in the Node test run — so the
 *     field list is quoted from the Swift source beside each assertion.
 *
 * If an incompatible change is made, bump `v` in both writers, update
 * `docs/backup-format.md`, and regenerate the fixture. A v1 backup is expected
 * to keep restoring forever; this test is what keeps that promise honest.
 */
import { readFileSync } from "node:fs";

import { unzipSync, zipSync, strToU8 } from "fflate";
import { describe, expect, it } from "vitest";

import { restoreBackup } from "../docs/js/backup.js";
import { readZip } from "../docs/js/zip.js";

const FIXTURE = new URL("./fixtures/backup-v1.zip", import.meta.url);
const fixtureBytes = readFileSync(FIXTURE);
const entries = unzipSync(new Uint8Array(fixtureBytes));
const data = JSON.parse(new TextDecoder().decode(entries["data.json"]));

const entryNames = Object.keys(entries);
const fileKeysOf = (rec) => rec.fileKeys ?? (rec.fileKey ? [rec.fileKey] : []);
const isPlainObject = (v) => !!v && typeof v === "object" && !Array.isArray(v);
const finite = (v) => typeof v === "number" && Number.isFinite(v);

/** The web export writes `files/<encodeURIComponent(key)>`; iOS decodes the
 *  same way (`removingPercentEncoding`) and refuses names with "/" or "..". */
const fileEntryName = (key) => `files/${encodeURIComponent(key)}`;

/** Build an in-memory backup for the guards that reject one. The web app's
 *  reader handles stored entries; fflate's level 0 mirrors that. */
const backupFile = (index, extra = {}) => {
  const zip = zipSync({
    ...(index ? { "data.json": [strToU8(JSON.stringify(index)), { level: 0 }] } : {}),
    ...extra,
  });
  return new File([zip], "backup.zip", { type: "application/zip" });
};

describe("backup v1 fixture — index", () => {
  it("is a small synthetic archive with data.json first and stored entries", async () => {
    expect(fixtureBytes.length).toBeLessThan(20 * 1024);
    expect(entryNames[0]).toBe("data.json");

    // the app's own zip reader, not fflate: this is what restoreBackup sees
    const read = await readZip(new File([fixtureBytes], "backup-v1.zip"));
    expect(read.map((e) => e.name)).toEqual(entryNames);
    expect(read.every((e) => e.method === 0)).toBe(true);
  });

  it("declares a v1 Pageturner index", () => {
    expect(data.v).toBe(1);
    expect(data.app).toBe("pageturner");
    expect(finite(data.exportedAt)).toBe(true);
    expect(Array.isArray(data.books)).toBe(true);
    expect(data.books.length).toBeGreaterThan(0);
    expect(isPlainObject(data.fileMeta)).toBe(true);
    expect(isPlainObject(data.kv)).toBe(true);

    // a web export has no index-level platform; iOS uses its absence to route
    // records through restoreWeb (BackupFiles.isNative, platform: nil)
    expect(data.platform).toBeUndefined();
  });
});

describe("backup v1 fixture — every book record", () => {
  it.each(data.books.map((rec) => [rec.id, rec]))("%s carries the fields iOS reads", (_, rec) => {
    // BackupStore.restoreWeb requires a title, author and a non-empty key list
    // (or a record is skipped); the web restore skips a record with no string id.
    expect(typeof rec.id).toBe("string");
    expect(rec.id.length).toBeGreaterThan(0);
    expect(typeof rec.title).toBe("string");
    expect(rec.title.length).toBeGreaterThan(0);
    expect(typeof rec.author).toBe("string");

    const keys = fileKeysOf(rec);
    expect(keys.length).toBeGreaterThan(0);
    for (const key of keys) {
      expect(typeof key).toBe("string");
      expect(key.length).toBeGreaterThan(0);
    }
    if (rec.fileKeys !== undefined) {
      expect(Array.isArray(rec.fileKeys)).toBe(true);
      expect(rec.fileKeys).toEqual(keys);
    }
    if (rec.fileKey !== undefined) expect(keys[0]).toBe(rec.fileKey);

    // both writers name the original file here; iOS reads it from fileMeta for
    // the restored file's extension
    expect(typeof rec.fileName).toBe("string");
    expect(rec.fileName.length).toBeGreaterThan(0);

    // timestamps are milliseconds on the web (iOS writes the same; its reader
    // accepts seconds too, StoredDate.read)
    expect(finite(rec.addedAt)).toBe(true);
    if (rec.lastOpenedAt !== undefined && rec.lastOpenedAt !== null) {
      expect(finite(rec.lastOpenedAt)).toBe(true);
    }

    // progress is { fraction, positionSec } in both writers; iOS also accepts a
    // bare number from an older export
    expect(isPlainObject(rec.progress)).toBe(true);
    expect(finite(rec.progress.fraction)).toBe(true);
    expect(rec.progress.fraction).toBeGreaterThanOrEqual(0);
    expect(rec.progress.fraction).toBeLessThanOrEqual(1);
    expect(finite(rec.progress.positionSec)).toBe(true);
    expect(rec.progress.positionSec).toBeGreaterThanOrEqual(0);

    // the remaining optional details iOS maps onto Book (desc, year, ISBN,
    // identifiers, collections) — typed whenever present
    if (rec.desc !== undefined) expect(typeof rec.desc).toBe("string");
    if (rec.year !== undefined) expect(typeof rec.year).toBe("string");
    if (rec.isbn !== undefined) expect(typeof rec.isbn).toBe("string");
    if (rec.identifiers !== undefined) expect(isPlainObject(rec.identifiers)).toBe(true);
    if (rec.collections !== undefined) {
      expect(Array.isArray(rec.collections)).toBe(true);
      expect(rec.collections.every((c) => typeof c === "string")).toBe(true);
    }

    // the web app's own display fields, carried through unchanged
    expect(["book", "audio"]).toContain(rec.kind);
    expect(typeof rec.format).toBe("string");
    expect(typeof rec.hasCover).toBe("boolean");
  });
});

describe("backup v1 fixture — payloads", () => {
  it("has a file entry and metadata for every key a book references", () => {
    const referenced = new Set();

    for (const rec of data.books) {
      for (const key of fileKeysOf(rec)) {
        referenced.add(key);
        const name = fileEntryName(key);
        expect(entryNames).toContain(name);

        // iOS refuses a key that decodes to a path (zip-slip): web keys are
        // `file:<id>` / `file:<id>:<n>`, so they never do
        const decoded = decodeURIComponent(name.slice("files/".length));
        expect(decoded).toBe(key);
        expect(decoded).not.toContain("/");
        expect(decoded).not.toContain("..");

        const meta = data.fileMeta[key];
        expect(isPlainObject(meta)).toBe(true);
        expect(typeof meta.name).toBe("string");
        expect(meta.name.length).toBeGreaterThan(0);
        expect(typeof meta.type).toBe("string");
        expect(Number.isInteger(meta.size)).toBe(true);
        expect(meta.size).toBe(entries[name].length);
      }
    }

    // the export writes a fileMeta entry only for files it carries
    expect(Object.keys(data.fileMeta).sort()).toEqual([...referenced].sort());
  });

  it("stores a cover under covers/<book id> only where hasCover says so", () => {
    for (const rec of data.books) {
      const name = `covers/${rec.id}`;
      if (rec.hasCover) {
        expect(entryNames).toContain(name);
        // PNG magic — a real image, so the web restore's shrinkCover can read it
        expect([...entries[name].slice(0, 8)]).toEqual([137, 80, 78, 71, 13, 10, 26, 10]);
      } else {
        expect(entryNames).not.toContain(name);
      }
    }
  });

  it("keeps book files intact byte for byte", () => {
    const ebook = new TextDecoder().decode(entries["files/file%3Ak3j9x2"]);
    expect(ebook).toBe("GOLDEN-FIXTURE-EPUB\n");
    expect(new TextDecoder().decode(entries["files/file%3Am8p2q7%3A0"])).toBe("GOLDEN-AUDIO-ONE\n");
    expect(new TextDecoder().decode(entries["files/file%3Am8p2q7%3A1"])).toBe("GOLDEN-AUDIO-TWO\n");
  });
});

describe("backup v1 fixture — restore guards", () => {
  // The guards below run before restoreBackup touches IndexedDB, so the real
  // function can be called in Node. The v1 fixture itself cannot be restored
  // here (putBook/putFile need a browser); the fixture's shape is checked above.

  it("accepts a v1 index with no books (the guard passes, nothing to write)", async () => {
    const empty = backupFile({ v: 1, app: "pageturner", books: [] });
    await expect(restoreBackup(empty)).resolves.toEqual({ books: 0, skipped: 0 });
  });

  it("refuses a backup from a newer app version", async () => {
    const future = backupFile({ v: 2, app: "pageturner", books: [] });
    await expect(restoreBackup(future)).rejects.toThrow(/newer version of Pageturner/);
  });

  it("refuses a damaged or missing index version", async () => {
    const damaged = backupFile({ app: "pageturner", books: [] });
    await expect(restoreBackup(damaged)).rejects.toThrow(/index version is damaged/);
  });

  it("refuses a zip that is not a Pageturner backup", async () => {
    const foreign = backupFile({ v: 1, app: "another-app", books: [] });
    await expect(restoreBackup(foreign)).rejects.toThrow(/isn't a Pageturner backup/);

    const noIndex = backupFile(null, { "files/file%3Ax": strToU8("x") });
    await expect(restoreBackup(noIndex)).rejects.toThrow(/missing data.json/);
  });
});
