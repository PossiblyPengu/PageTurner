import Foundation

/// The file "The Story So Far" and "Who's This?" keep between openings (`Application Support/Recaps/<book>.json`):
/// read, changed, written back.
///
/// Foundation only, so all of it is run by the Linux checks (`ios/Checks`, `RecapFileChecks.swift`): `StoryTeller`
/// needs UIKit's world and cannot be built there, and this is the part of it where a recap and an answer saved at
/// the same moment could lose each other. Nothing here writes a `Kept` it read earlier — `update` is the only way to
/// write, and it reads the file, applies one change and writes it back with nothing waited on in between. A caller
/// holding a stale copy (the tell loop reads once, for its lookups) has no door to write it through.
enum RecapFile {
    /// The folder the per-book files live in; made by the first save.
    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Recaps", isDirectory: true)
    }

    /// Where one book's recaps are kept.
    static func url(_ id: UUID, in folder: URL = RecapFile.folder) -> URL {
        folder.appendingPathComponent("\(id.uuidString).json")
    }

    /// What is kept for the book. Recaps made by an older wording of what the model is asked are dropped (that is
    /// what `StoryRecap.version` says); the answers of "Who's This?" are filed under their own question's
    /// fingerprint, so they stay. A file that was never written, or cannot be read, is nothing kept.
    static func load(_ id: UUID, from folder: URL = RecapFile.folder) -> StoryRecap.Kept {
        guard let data = try? Data(contentsOf: url(id, in: folder)),
              let kept = try? JSONDecoder().decode(StoryRecap.Kept.self, from: data)
        else { return StoryRecap.Kept() }
        guard kept.version == StoryRecap.version else {
            var fresh = StoryRecap.Kept()
            fresh.answers = kept.answers
            return fresh
        }
        return kept
    }

    /// Read, changed and written back in one go — nothing waits in between, so a recap and an answer made at the
    /// same moment do not undo each other. The only way to write: see the note above.
    static func update(_ id: UUID, in folder: URL = RecapFile.folder, _ change: (inout StoryRecap.Kept) -> Void) {
        var current = load(id, from: folder)
        change(&current)
        write(current, id, in: folder)
    }

    private static func write(_ kept: StoryRecap.Kept, _ id: UUID, in folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(kept) {
            try? data.write(to: url(id, in: folder), options: .atomic)
        }
    }
}
