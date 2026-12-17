# Backup format (v1)

A ReadiLeaf backup is one zip holding `data.json` plus every book file and
cover. The web app (`docs/js/backup.js`) and the iOS app
(`ReadiLeaf/Library/BackupStore.swift`) write and read the same v1
container, so a library moves between them. `tests/backup-contract.test.js`
pins the format with a checked-in golden archive,
`tests/fixtures/backup-v1.zip`.

**Rule:** a v1 backup must keep restoring forever. Any incompatible change
bumps the index to `v: 2`, updates both writers and both readers in the same
change, updates this document, and adds a v2 fixture. Adding an optional field
both readers ignore is not incompatible; changing or removing an existing field
is.

## Zip layout

| Entry | Contents |
| --- | --- |
| `data.json` | The index below. It is written first so a person unzipping by hand finds it at the top. |
| `files/<key>` | One book payload per file key, percent-encoded with `encodeURIComponent` (e.g. `files/file%3Ak3j9x2`). |
| `covers/<book id>` | A cover image for a book whose record says `hasCover: true`. iOS also accepts `covers/<book id>.jpg`. |

- Entries are **stored, not deflated** (`compression method 0`): books and audio
  are already compressed, and the archive is assembled by reference so a
  multi-gigabyte library is never copied into memory. Readers still inflate old
  deflated backups.
- `files/` is optional in an iOS backup: with **Settings → Backup → Include book files** off (the default)
  it is empty, and the backup holds the books' records, covers, reading log and settings only. A book restored
  without its file comes back as one kept without one (`fileRemoved`), with its place, notes and shelves — its
  file can be given back afterwards (`relink`, or a download from Google Drive). The web export always includes
  the files.
- A file key must decode to a plain name: no `/`, no `..`. iOS drops such an
  entry rather than writing outside its staging directory (zip-slip), and the
  web keys (`file:<id>`, `file:<id>:<n>`) never contain either.
- The web export percent-encodes keys; the iOS export writes raw file names.
  iOS decodes with `removingPercentEncoding` and falls back to the raw name, so
  it reads both. The web reader calls `decodeURIComponent` and skips an entry
  that throws, so an iOS file name containing `%` (for example
  `100% done.epub`) is not restorable on the web.

## `data.json`

| Field | Type | Meaning |
| --- | --- | --- |
| `v` | `1` (number) | Format version. A value above 1 is "made by a newer version"; anything else is a damaged index. Both readers refuse it. |
| `app` | `"readileaf"` (or `"pageturner"`, the app's former name, in backups made before the rename) | Identifies the archive. Any other value is not a ReadiLeaf backup. Both readers accept the former name. |
| `exportedAt` | number | Milliseconds since 1970. Informational; no reader acts on it. |
| `books` | array of records | Required, may be empty. See below. |
| `fileMeta` | object | `{ [fileKey]: { name, size, type } }`. `size` must equal the entry's byte length; `name` is the original file name (iOS uses its extension); `type` is the MIME type. |
| `kv` | object | Web settings and the shelf list (`collections`), minus `watch:` keys. **Web-only today** — iOS ignores it. |
| `readingLog` | array | iOS-only: reading sittings for stats and streaks. The web ignores it. |
| `preferences` | string | iOS-only: the app's own settings — reader theme and type, goals, appearance, audio and read-aloud, voices — as a base64 property list, restored with the books. A credential (the Keychain holds those), a security-scoped folder bookmark and BookMaster's account, shelf and queue are never in it. A backup from before it existed restores without them. The web ignores it. |
| `filesIncluded` | bool | iOS-only: false when the backup was made without the book files (the default). Informational — a restore works from the entries that are there. The web ignores it. |
| `platform` | `"ios"` | iOS-only. Present, every record is decoded as a native `Book`; absent, records are web records (detected by `fileKey`/`fileKeys`). The web ignores it. |

## Book records

Web records are the web library's own objects with `coverBlob` removed.

| Field | Type | Required by | Notes |
| --- | --- | --- | --- |
| `id` | string | web restore | Also names the cover entry. A record without a non-empty string id is skipped. |
| `title`, `author` | string | iOS web-restore | Missing title becomes "Imported book"; author becomes "". |
| `fileKey` | string | one of the two | First payload key. |
| `fileKeys` | string[] | one of the two | Every payload key, in reading/playback order. Multi-file audiobooks use it. A record whose keys are not all present is skipped. |
| `fileName` | string | iOS | Original name(s); audiobooks join them with ", ". Used for the restored file's extension. |
| `progress` | `{ fraction: number, positionSec: number }` | — | `fraction` is 0–1 and clamped by iOS; `positionSec` is seconds into the audio. iOS also accepts a bare number as `fraction` from older exports. |
| `addedAt`, `lastOpenedAt` | number | — | Milliseconds since 1970 (iOS also reads seconds). `lastOpenedAt` may be `null`. |
| `desc`, `year`, `isbn` | string | — | Description, publication year, ISBN. |
| `identifiers` | object | — | `{ isbn10?, isbn13?, open_library? }`. |
| `collections` | string[] | — | Shelf names this book belongs to. |
| `hasCover` | boolean | — | Whether `covers/<id>` exists. |
| `kind`, `format`, `fileSize`, `pageCount`, `needsMeta`, `audio` | — | — | Web display/playback fields, carried through unchanged. `audio` holds `{ chapters: [{ title, fileIndex, start, end }], durationSec }`; iOS ignores it when restoring a web record (playback starts from `progress`). |

Native records (iOS export) are `Book` JSON with `id` as a UUID string,
`fileName`/`fileNames`, and the same web-compatible fields added on top
(`kind`, `format`, `fileKey`, `fileKeys`, `hasCover`, `desc`, `isbn`,
`identifiers`, `addedAt`, `lastOpenedAt` in ms, `progress`). The `platform:
"ios"` index flag is what routes them to the native decoder; the web app can
still restore them because they carry `id` and file keys.

## Known asymmetries

Documented rather than fixed, because changing them changes behaviour on an
existing side:

1. **`kv` is not restored on iOS.** Shelf *membership* travels per book
   (`collections`), but the shelf list/order and web settings stay in `kv`, which
   iOS ignores. iOS backups do not contain `kv` at all.
2. **`readingLog` is not restored on the web.** Sessions are an iOS feature; the
   web ignores the field and its own export omits it.
3. **Duplicate handling differs.** The web restores by `putBook(id)`, so
   restoring the same backup twice overwrites rather than duplicating. iOS skips
   a native record whose UUID is already present, and skips a web record whose
   title, author and file count match an existing book.
4. **A web record's `id` is not reused on iOS.** iOS mints a new UUID for a
   restored web book; only the cover lookup and the web's own restore use the
   original id.
5. **Audiobook chapters are not rebuilt on iOS** from a web backup; the resume
   position is (`positionSec`).
6. **Raw iOS file names are not always web-safe.** iOS writes `files/<name>`
   unencoded; a name containing `%` fails the web reader's
   `decodeURIComponent`, which skips that payload and then the book. Web-written
   backups are safe on both sides.

## Changing the format

1. Write the change on both sides, keeping v1 readable.
2. Update this document and the tables above.
3. Update `tests/backup-contract.test.js` and, for a shape change, regenerate
   `tests/fixtures/backup-v1.zip` (stored entries, `data.json` first, synthetic
   content only, under 20 KB).
4. Bump `v` only when an old reader would misread a new file.
