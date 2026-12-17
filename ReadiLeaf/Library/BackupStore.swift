import Foundation
import ReadiumZIPFoundation
import UniformTypeIdentifiers

/// Export/restore the library as a single zip (`data.json` + `files/` + `covers/`; the
/// layout is in `docs/backup-format.md`). iOS records are marked `platform: "ios"`; the
/// restore path also understands the backups the old web app made and maps their records
/// onto native `Book`s.
@MainActor
final class BackupStore {
    enum BackupError: LocalizedError {
        case notAZip, missingIndex, foreign, futureVersion, missingPayload, damagedIndex
        /// The book is already in the library — not an error, but it counts as skipped.
        case alreadyHaveIt

        var errorDescription: String? {
            switch self {
            case .notAZip: return "That file isn't a ReadiLeaf backup (not a zip)."
            case .missingIndex: return "Not a ReadiLeaf backup (missing data.json)."
            case .foreign: return "That zip isn't a ReadiLeaf backup."
            case .futureVersion: return "This backup was made by a newer version of ReadiLeaf."
            case .missingPayload: return "A book's file wasn't in the backup."
            case .damagedIndex: return "The backup's index is damaged."
            case .alreadyHaveIt: return "This book is already in the library."
            }
        }
    }

    /// (restored, skipped, whether the archive's settings came with it)
    typealias RestoreResult = (restored: Int, skipped: Int, settings: Bool)

    /// What a backup just taken holds: the archive for the share sheet, how many books went into it, whether the book
    /// files came too, and how big it is — so the reader is told what they have, not only handed a file.
    struct Export: Sendable {
        let url: URL
        let books: Int
        let files: Bool
        let bytes: Int
    }

    /// What an archive holds, read before anything is restored: the books in it, whether they came with their files, and
    /// whether the settings did. `Identifiable` so the sheet that says it is a presentation of its own.
    struct Contents: Identifiable, Sendable {
        let id = UUID()
        let books: Int
        let files: Bool
        let preferences: Bool
        let exportedAt: Date?
    }

    private let library: LibraryStore
    private let fm = FileManager.default

    init(library: LibraryStore) { self.library = library }

    /// The bytes a chunked read of the archive's `data.json` gathers: `extract` calls its provider off the main thread,
    /// so they are held in a class rather than a captured `var` (which Swift 6 refuses as concurrent mutation).
    private final class Bytes: @unchecked Sendable {
        private var data = Data()
        private let lock = NSLock()

        func append(_ chunk: Data) {
            lock.lock()
            defer { lock.unlock() }
            data.append(chunk)
        }

        var value: Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    /// Whether a backup carries the book files too (Settings → Backup). Off: they are the big part of a library, they
    /// are already in Files or Google Drive, and a backup is small and quick without them.
    nonisolated static let includeFilesKey = "backup-include-files"

    /// The `app` values this build reads: its own, and the Pageturner backups made before the app was renamed (the same
    /// v1 container, so they restore like any other).
    nonisolated static let ownApps: Set<String> = ["readileaf", "pageturner"]

    static var includesFiles: Bool { UserDefaults.standard.bool(forKey: includeFilesKey) }

    // MARK: - Preferences

    /// Every preference the app keeps — the reader's theme, type, goals, appearance, audio, read-aloud voices — as one
    /// plist, base64 in the index. What belongs to this phone or to an account stays out: a folder's security-scoped
    /// bookmark (it means nothing on another phone), BookMaster's own account, shelf and queue, and anything that names
    /// a credential, which the Keychain holds and a backup never carries.
    static func preferences() -> String? {
        var kept: [String: Any] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() where carries(key) {
            kept[key] = value
        }
        guard !kept.isEmpty,
              let data = try? PropertyListSerialization.data(fromPropertyList: kept, format: .binary, options: 0)
        else { return nil }
        return data.base64EncodedString()
    }

    /// A preference that can travel.
    static func carries(_ key: String) -> Bool {
        guard !key.hasPrefix("Apple"), !key.hasPrefix("NS") else { return false }
        let lowered = key.lowercased()
        for word in ["token", "secret", "password", "keychain", "credential", "bookmark",
                      "bm-user", "bm-shelf", "bm-queue", "account"] where lowered.contains(word) {
            return false
        }
        return true
    }

    /// Put a backup's preferences back. A value this build doesn't know is kept anyway (a newer build's): the settings
    /// are read again the next time a book is opened.
    static func applyPreferences(_ base64: String) {
        guard let data = Data(base64Encoded: base64),
              let values = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else { return }
        let defaults = UserDefaults.standard
        for (key, value) in values where carries(key) { defaults.set(value, forKey: key) }
    }

    private var booksDir: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Books", isDirectory: true)
    }

    // MARK: - Export

    /// Writes `readileaf-backup-<date>.zip` into the temp directory and
    /// returns it for the share sheet, with what went into it. Entries are stored, not compressed —
    /// ebooks and audio already are, so deflating buys nothing.
    func exportBackup() async throws -> Export {
        // snapshot everything the detached worker needs while on MainActor
        let books = library.books
        // the book files only when asked for: they are the big part of a library, and the reader keeps them in Files
        // or Google Drive — a book restored without its file comes back whole, and is given it after
        let withFiles = Self.includesFiles
        let files: [(name: String, url: URL)] = withFiles
            ? books.flatMap { b in library.fileURLs(for: b).map { ($0.lastPathComponent, $0) } }
            : []
        let covers: [(name: String, url: URL)] = books.map {
            ($0.id.uuidString, library.coverURL(for: $0))
        }
        let bookData = books.compactMap { b -> [String: Any]? in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            guard let d = try? encoder.encode(b),
                  var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
            else { return nil }
            // The documented backup shape: fileKeys point at the files/ entries,
            // dates become ms, progress is the {fraction, positionSec} shape.
            let names = b.fileNames.isEmpty ? [b.fileName] : b.fileNames
            o["kind"] = b.isAudio ? "audio" : "book"
            o["format"] = b.ext.uppercased()
            o["fileKey"] = b.fileName
            o["fileKeys"] = names
            o["hasCover"] = fm.fileExists(atPath: library.coverURL(for: b).path)
            // the backup format's names for the same details
            if let blurb = b.bookDescription { o["desc"] = blurb }
            var identifiers: [String: String] = [:]
            if let isbn = b.isbn { o["isbn"] = isbn; identifiers[isbn.count == 10 ? "isbn10" : "isbn13"] = isbn }
            if let olid = b.openLibraryId { identifiers["open_library"] = olid }
            if !identifiers.isEmpty { o["identifiers"] = identifiers }
            o["addedAt"] = Int(b.addedAt.timeIntervalSince1970 * 1000)
            if let lo = b.lastOpenedAt {
                o["lastOpenedAt"] = Int(lo.timeIntervalSince1970 * 1000)
            }
            o["progress"] = [
                "fraction": b.progression ?? 0,
                "positionSec": b.audioPosition ?? 0,
            ]
            return o
        }
        // the sittings behind the stats, streaks and pace — on a new phone they would otherwise start again at nothing
        let logEncoder = JSONEncoder()
        logEncoder.dateEncodingStrategy = .secondsSince1970
        let readingLog: Any = (try? logEncoder.encode(ReadingLog.shared.sessions))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? []
        // the settings, read here on the main thread and carried into the archive below
        let preferences = Self.preferences() ?? ""
        let stamp = ISO8601DateFormatter.string(
            from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        let dest = fm.temporaryDirectory.appendingPathComponent("readileaf-backup-\(stamp).zip")

        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try? fm.removeItem(at: dest)
            let archive = try await Archive(url: dest, accessMode: .create)

            var fileMeta: [String: [String: Any]] = [:]
            var entries: [(name: String, url: URL)] = []
            var coverEntries: [(name: String, url: URL)] = []
            for f in files where fm.fileExists(atPath: f.url.path) {
                let size = (try? f.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let mime = UTType(filenameExtension: f.url.pathExtension)?.preferredMIMEType ?? ""
                fileMeta[f.name] = ["name": f.name, "size": size, "type": mime]
                entries.append(("files/\(f.name)", f.url))
            }
            for c in covers where fm.fileExists(atPath: c.url.path) {
                coverEntries.append(("covers/\(c.name)", c.url))
            }

            let index: [String: Any] = [
                "v": 1,
                "app": "readileaf",
                "platform": "ios",
                "exportedAt": Int(Date().timeIntervalSince1970 * 1000),
                "books": bookData,
                "fileMeta": fileMeta,
                "readingLog": readingLog,
                // everything a reader had set up — the goals, the theme, the voices — so a new install isn't bare
                "preferences": preferences,
                // false when the book files were left out: a restore then keeps each book without its file
                "filesIncluded": withFiles,
            ]
            let indexData = try JSONSerialization.data(withJSONObject: index, options: .prettyPrinted)
            try await archive.addEntry(
                with: "data.json", type: .file,
                uncompressedSize: Int64(indexData.count),
                provider: { position, size in
                    // called once per chunk (16 KiB by default): hand back that slice only
                    let from = Int(position)
                    return indexData.subdata(in: from..<min(from + size, indexData.count))
                }
            )
            for (name, url) in entries + coverEntries {
                try await archive.addEntry(with: name, fileURL: url, compressionMethod: .none)
            }
            AppPrefs.lastBackupAt = Date().timeIntervalSince1970
            // what it took, for the page that gives the file to the share sheet
            let bytes = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Export(url: dest, books: bookData.count, files: !entries.isEmpty, bytes: bytes)
        }.value
    }

    // MARK: - What an archive holds

    /// Reads what a backup holds without restoring anything: its books, whether they came with their files, whether the
    /// settings did, and when it was made. The archive is read again on restore — this is only what the reader is told
    /// before it replaces anything. Off the main thread: a big library's index takes a moment to read.
    func contents(of url: URL) async throws -> Contents {
        try await Task.detached(priority: .userInitiated) { try await Self.read(url) }.value
    }

    /// The archive's `data.json`, opened and checked the way `stage` does it — on a worker, never on the main thread.
    private nonisolated static func read(_ url: URL) async throws -> Contents {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let archive = try? await Archive(url: url, accessMode: .read) else { throw BackupError.notAZip }
        guard let entry = try? await archive.get("data.json") else { throw BackupError.missingIndex }
        let bytes = Bytes()
        let checksum = try await archive.extract(entry, bufferSize: 64 * 1024) { bytes.append($0) }
        guard checksum == entry.checksum else { throw BackupError.damagedIndex }
        guard let index = try? JSONSerialization.jsonObject(with: bytes.value) as? [String: Any],
              Self.ownApps.contains(index["app"] as? String ?? "")
        else { throw BackupError.missingIndex }
        if let v = index["v"] as? Int, v > 1 { throw BackupError.futureVersion }
        guard (index["v"] as? Int) == 1 else { throw BackupError.damagedIndex }
        let books = (index["books"] as? [[String: Any]]) ?? []
        let stamp = (index["exportedAt"] as? Int).map { Date(timeIntervalSince1970: Double($0) / 1000) }
        return Contents(
            books: books.count,
            // a backup made before the book files were an option carries them, as the web app's did
            files: (index["filesIncluded"] as? Bool) ?? true,
            preferences: !((index["preferences"] as? String) ?? "").isEmpty,
            exportedAt: stamp)
    }

    // MARK: - Import

    /// Restores a backup made by this app or by the old web app. Books merge into the
    /// library — a book already present is skipped, not duplicated.
    func importBackup(_ url: URL) async throws -> RestoreResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let tmp = fm.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        // stage the archive off the main thread — failures can't orphan
        // copies because nothing lands in Books/ until a record maps cleanly
        let staged = try await Task.detached(priority: .userInitiated) {
            try await self.stage(url, into: tmp)
        }.value

        var restored = 0
        var skipped = 0
        for rec in staged.books {
            do {
                if BackupFiles.isNative(platform: staged.platform, record: rec) {
                    try restoreNative(rec, staged: staged)
                } else {
                    try restoreWeb(rec, staged: staged)
                }
                restored += 1
            } catch {
                skipped += 1
            }
        }
        if restored > 0 { library.restoreFinished() }
        // the sittings come back too — merged, so restoring onto the same phone counts none twice
        if let log = staged.readingLog { ReadingLog.shared.merge(log) }
        // and the settings: goals, theme, voices and the rest, which a new install would otherwise start from nothing
        if let preferences = staged.preferences { Self.applyPreferences(preferences) }
        return (restored, skipped, staged.preferences != nil)
    }

    private struct Staged {
        var platform: String?
        var books: [[String: Any]]
        var fileMeta: [String: [String: Any]]
        var files: [String: URL]    // entry name → extracted file
        var covers: [String: URL]
        /// The reading log's sittings, as JSON (a backup from before it was kept, or from the web, has none).
        var readingLog: Data?
        /// The settings the backup carries, base64 (a backup made before they were kept has none).
        var preferences: String?
    }

    /// Reads `data.json` and extracts every `files/`/`covers/` payload into
    /// `tmp`. Throws before touching anything if the archive isn't ours.
    private nonisolated func stage(_ url: URL, into tmp: URL) async throws -> Staged {
        let fm = FileManager.default
        guard let archive = try? await Archive(url: url, accessMode: .read) else {
            throw BackupError.notAZip
        }
        guard let indexEntry = try? await archive.get("data.json") else { throw BackupError.missingIndex }
        let bytes = Bytes()
        let checksum = try await archive.extract(indexEntry, bufferSize: 64 * 1024) { bytes.append($0) }
        guard checksum == indexEntry.checksum else { throw BackupError.damagedIndex }
        guard let index = try? JSONSerialization.jsonObject(with: bytes.value) as? [String: Any]
        else { throw BackupError.missingIndex }
        guard Self.ownApps.contains(index["app"] as? String ?? "") else { throw BackupError.foreign }
        if let v = index["v"] as? Int, v > 1 { throw BackupError.futureVersion }
        guard (index["v"] as? Int) == 1 else { throw BackupError.damagedIndex }
        guard let rawBooks = index["books"] as? [[String: Any]] else { throw BackupError.missingIndex }

        var staged = Staged(
            platform: index["platform"] as? String,
            books: rawBooks,
            fileMeta: index["fileMeta"] as? [String: [String: Any]] ?? [:],
            files: [:], covers: [:],
            readingLog: (index["readingLog"] as? [Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0) },
            preferences: index["preferences"] as? String
        )
        for entry in try await archive.entries() where entry.type == .file {
            if entry.path.hasPrefix("files/") {
                let name = String(entry.path.dropFirst("files/".count))
                let decoded = name.removingPercentEncoding ?? name
                // zip-slip: a crafted "../" entry must not escape the staging dir
                guard !decoded.isEmpty, !decoded.contains("/"), !decoded.contains("..") else { continue }
                let out = tmp.appendingPathComponent(UUID().uuidString)
                if let crc = try? await archive.extract(entry, to: out),
                   (try? BackupFiles.verify(checksum: crc, expected: entry.checksum)) != nil {
                    staged.files[decoded] = out
                } else { try? fm.removeItem(at: out) }
            } else if entry.path.hasPrefix("covers/") {
                let name = String(entry.path.dropFirst("covers/".count))
                guard !name.isEmpty, !name.contains("/"), !name.contains("..") else { continue }
                let out = tmp.appendingPathComponent(UUID().uuidString)
                if let crc = try? await archive.extract(entry, to: out),
                   (try? BackupFiles.verify(checksum: crc, expected: entry.checksum)) != nil {
                    staged.covers[name] = out
                } else { try? fm.removeItem(at: out) }
            }
        }
        return staged
    }

    /// Native shape: `fileName`/`fileNames` map straight onto staged files.
    /// A book whose id is already in the library is skipped — restoring the
    /// same backup twice must not duplicate it.
    private func restoreNative(_ rec: [String: Any], staged: Staged) throws {
        guard let data = try? JSONSerialization.data(withJSONObject: rec),
              var book = try? JSONDecoder().decode(Book.self, from: data)
        else { throw BackupError.missingIndex }
        guard !library.books.contains(where: { $0.id == book.id }) else { throw BackupError.alreadyHaveIt }
        // a backup can come from another BookMaster account — its shelf pins
        // are that reader's, so the next pull re-matches them for this one
        book.bookmasterId = nil
        book.bmStatus = nil
        book.bmRating = nil
        book.bmRemotePercent = nil
        book.bmUpNext = nil

        let names = book.fileNames.isEmpty ? [book.fileName] : book.fileNames
        // a book from Google Drive is backed up without the files it has not downloaded: it comes back as it was,
        // waiting in the Drive — and one kept without its file (`fileRemoved`) comes back so, with its place and notes
        var files: [(source: URL, destination: URL)] = []
        for name in names {
            if let src = staged.files[name] {
                let destination = booksDir.appendingPathComponent(name)
                // The catalogue can be lost or corrupt while the book files themselves survive — the very case a
                // restore is for. The file already there is the one this record names; copying over it would throw
                // (and skip the book), so it counts as restored.
                if !fm.fileExists(atPath: destination.path) { files.append((src, destination)) }
            } else if book.drive == nil, !book.fileRemoved {
                // a backup made without the book files: the book comes back whole — place, notes, shelves and cover —
                // as one kept without its file, which the library offers to give back (`relink`)
                book.fileRemoved = true
            }
        }
        try BackupFiles.install(files, using: fm)
        if let cover = staged.covers[book.id.uuidString]
            ?? staged.covers[book.id.uuidString + ".jpg"]
        {
            try? fm.copyItem(at: cover, to: library.coverURL(for: book))
        }
        library.addRestored(book)
    }

    /// Web shape: `fileKey`/`fileKeys` name `files/` entries; `fileMeta`
    /// carries the original filenames. Locators don't translate (web stores
    /// foliate CFIs), so position maps to the coarse `progress` fraction.
    private func restoreWeb(_ rec: [String: Any], staged: Staged) throws {
        var keys: [String] = []
        if let ks = rec["fileKeys"] as? [String] { keys = ks }
        else if let k = rec["fileKey"] as? String { keys = [k] }
        guard !keys.isEmpty else { throw BackupError.missingPayload }

        // web records carry no stable id — the same book restored twice is
        // still the same book (title+author is how the catalogue knows it).
        // Checked before any file is copied, or a repeat restore orphans them.
        let recTitle = rec["title"] as? String ?? "Imported book"
        let recAuthor = rec["author"] as? String ?? ""
        guard !library.books.contains(where: {
            $0.title == recTitle && $0.author == recAuthor && $0.fileNames.count == keys.count
        }) else { throw BackupError.alreadyHaveIt }

        let id = UUID()
        var fileNames: [String] = []
        var files: [(source: URL, destination: URL)] = []
        for (i, key) in keys.enumerated() {
            let decoded = key.removingPercentEncoding ?? key
            guard let src = staged.files[decoded] else { throw BackupError.missingPayload }
            let orig = staged.fileMeta[decoded]?["name"] as? String ?? decoded
            let ext = URL(fileURLWithPath: orig).pathExtension
            let name = "\(id.uuidString)-\(i).\(ext)"
            files.append((src, booksDir.appendingPathComponent(name)))
            fileNames.append(name)
        }
        try BackupFiles.install(files, using: fm)

        var book = Book(
            id: id,
            title: recTitle,
            author: recAuthor,
            fileName: fileNames[0],
            fileNames: fileNames,
            addedAt: Date()
        )
        // when it was added and last read, so a restored library sorts and carries on where it was — the web
        // writes them in milliseconds (and an older export in seconds): StoredDate reads either
        book.addedAt = StoredDate.read((rec["addedAt"] as? NSNumber)?.doubleValue) ?? Date()
        book.lastOpenedAt = StoredDate.read((rec["lastOpenedAt"] as? NSNumber)?.doubleValue)
        // web stores progress as {fraction, positionSec}; accept a bare
        // number too in case an older export wrote one
        if let p = rec["progress"] as? [String: Any] {
            book.progression = p["fraction"] as? Double
            book.audioPosition = p["positionSec"] as? Double
        } else {
            book.progression = rec["progress"] as? Double
        }
        if book.progression == nil {
            book.progression = rec["progression"] as? Double
        }
        // a hand-edited or buggy export can hold a place outside the book — clamp it
        // rather than carry it into a locate() or a percent push
        if let p = book.progression { book.progression = min(max(p, 0), 1) }
        if let pos = book.audioPosition, !pos.isFinite || pos < 0 { book.audioPosition = nil }
        // the details the old web app's backups kept: blurb, year, ISBN, Open Library id, shelves
        if let blurb = rec["desc"] as? String, !blurb.isEmpty { book.bookDescription = blurb }
        if let year = rec["year"] as? String, !year.isEmpty { book.year = year }
        let ids = rec["identifiers"] as? [String: Any] ?? [:]
        book.isbn = ISBN.best(of: [rec["isbn"], ids["isbn13"], ids["isbn10"]].compactMap { $0 as? String })
        book.openLibraryId = ids["open_library"] as? String
        book.collections = (rec["collections"] as? [String]) ?? []
        if let coverID = rec["id"] as? String,
           let cover = staged.covers[coverID] ?? staged.covers[coverID + ".jpg"]
        {
            try? fm.copyItem(at: cover, to: library.coverURL(for: book))
        }
        library.addRestored(book)
    }
}
