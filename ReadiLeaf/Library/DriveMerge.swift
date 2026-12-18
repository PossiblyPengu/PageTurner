import Foundation

/// A Drive audiobook that was added in pieces: its chapter files were taken for books of their own, and the lookup then
/// named every piece for the same book — six cards, one title, one jacket. This finds them and says how they become one.
/// Nothing has been downloaded or played for a piece to be joined, so nothing a reader has made is lost, and the Drive
/// itself is never touched: only the library's cards change.
///
/// Pure, so `Checks` runs it.
enum DriveMerge {
    /// One book made of several: `keep` takes every other card's files, and `remove` are put away.
    struct Plan: Equatable {
        var keep: UUID
        var remove: [UUID]
        /// Every file in play order, and what each track is called.
        var parts: [GoogleDrive.FileRef]
        var trackTitles: [String]
    }

    /// The cards to join. `waiting` says whether a book has nothing on this phone and nothing coming down: asked only of
    /// the books that share a title, so a library of hundreds does not look at every file.
    static func plans(_ books: [Book], waiting: (Book) -> Bool) -> [Plan] {
        var groups: [String: [Book]] = [:]
        var order: [String] = []
        for book in books where isPiece(book) {
            // named: the lookup has said what book this is — a guessed file name is not evidence enough
            let title = fold(book.title), author = fold(book.author)
            guard !title.isEmpty, !author.isEmpty else { continue }
            // pieces from different Drive folders are different uploads (two narrations of one book), and a book
            // from before the folder was kept (nil) is only joined with others like it
            let key = "\(title)|\(author)|\(book.drive?.folder ?? "\u{0}")"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(book)
        }
        var plans: [Plan] = []
        for key in order {
            guard let group = groups[key], group.count > 1 else { continue }
            let pieces = group.filter(waiting)
            guard pieces.count > 1 else { continue }
            plans.append(plan(for: pieces))
        }
        return plans
    }

    /// A card that can only be a piece: from the Drive, audio, and not one whole `.m4b` (a single file of that kind is
    /// a complete book, and two of one title are two editions) — untouched by the reader.
    static func isPiece(_ book: Book) -> Bool {
        guard let source = book.drive, book.isAudio, book.textVersionOf == nil, !source.parts.isEmpty else { return false }
        if source.parts.count == 1, (source.parts[0].name as NSString).pathExtension.lowercased() == "m4b" { return false }
        return (book.progression ?? 0) == 0 && book.audioPosition == nil && book.lastOpenedAt == nil
            && book.bookmarks.isEmpty && book.highlights.isEmpty && book.audioClips.isEmpty && book.words.isEmpty
            && !book.setAside && !book.fileRemoved
    }

    /// The pieces, put in the order of their files, as one book. The card that stays is the one whose cover the reader
    /// picked, else the one holding the book's first file.
    private static func plan(for pieces: [Book]) -> Plan {
        let ordered = pieces.sorted {
            let a = $0.drive?.parts.first?.name ?? "", b = $1.drive?.parts.first?.name ?? ""
            return a.localizedStandardCompare(b) == .orderedAscending
        }
        let keep = ordered.first { $0.coverSource == "pick" } ?? ordered[0]
        var parts: [GoogleDrive.FileRef] = []
        var titles: [String] = []
        for piece in ordered {
            let own = piece.drive?.parts ?? []
            parts += own
            // a card's track titles line up with its files; when they do not, the file's own name will do
            for (index, part) in own.enumerated() {
                titles.append(index < piece.trackTitles.count
                    ? piece.trackTitles[index] : (part.name as NSString).deletingPathExtension)
            }
        }
        return Plan(keep: keep.id, remove: ordered.map(\.id).filter { $0 != keep.id }, parts: parts, trackTitles: titles)
    }

    /// Letters and digits only, no case or accents.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }
}
