import Foundation

/// One row of the reader's BookMaster shelf. The shelf is kept on the phone (`BookMaster.shelfRows`), so
/// every field the screens use is optional: a row cached by an older build still reads.
struct BMShelfRow: Codable, Hashable, Identifiable {
    var userBookId: String
    var bookId: String
    var title: String
    var author: String?
    var status: String
    var rating: Int?
    var upNext: Int?
    var percent: Double?
    var format: String?
    var totalPages: Int?
    var openLibraryId: String?
    var isbn: String?
    /// Catalogue facts the bridge shares so this device can fill what its own
    /// file never said — a year, a blurb, the jacket.
    var publishedYear: Int?
    var description: String?
    /// The cover BookMaster actually serves for the row, already absolute —
    /// including jackets this app pushed up (`/api/covers/…`).
    var coverUrl: String?
    /// What kind of cover that is, since when (ms), and whether it is square (`CoverRule`). A BookMaster from
    /// before the rule sends none of these; `coverState` reads such a row the way BookMaster reads its own.
    var coverSource: String?
    var coverAt: Double?
    var coverSquare: Bool?
    /// When it was finished, and when the row last moved — the "recently
    /// finished" list a member card draws.
    var finishDate: String?
    var updatedAt: String?

    var id: String { userBookId }
    var isAudio: Bool { format == "audio" }

    /// Jacket guesses for the row, best first: the stored cover when
    /// BookMaster knows one, then Open Library's by ISBN and work id and the
    /// Amazon ISBN-10 last resort — each guess 404ing cleanly so the next is tried.
    var coverURLs: [URL] {
        var urls = coverUrl.flatMap { URL(string: $0) }.map { [$0] } ?? []
        urls += CoverLinks.isbn(isbn) + CoverLinks.openLibraryWork(openLibraryId) + CoverLinks.amazon(isbn)
        return urls
    }

    var coverURL: URL? { coverURLs.first }

    /// The guesses alone — what is tried for a book neither side has a cover for.
    var coverGuesses: [URL] {
        CoverLinks.isbn(isbn) + CoverLinks.openLibraryWork(openLibraryId) + CoverLinks.amazon(isbn)
    }

    /// The row's cover as the rule weighs it.
    var coverState: CoverState {
        CoverRule.remote(url: coverUrl, source: coverSource, at: coverAt, square: coverSquare)
    }
}

/// One book's cover after a shelf pull: what to do with it (`CoverRule.move`), and what the decision was made on —
/// the work is done a step at a time, and a step whose book has changed since is skipped.
struct BMCoverStep: Equatable {
    enum Kind: String { case push, pull, guess }
    var book: UUID
    var kind: Kind
    var local: CoverState
    var remote: CoverState
    /// The shelf row it is.
    var pin: String
    /// A pull's: the row's cover. A guess's: Open Library's and Amazon's, for a book neither side has one for.
    var urls: [URL] = []
}

enum BMCoverPlan {
    /// The cover steps for the library's books on the shelf. `local` says what cover a book wears here; `sent` is
    /// what was last sent up for each book (by id) — a cover sent before and not taken (a BookMaster from before
    /// the rule keeps its own and does not say so) is not sent again until it changes here. `missed`: books whose
    /// cover download came to nothing lately, not asked again yet.
    static func steps(books: [Book], rows: [BMShelfRow], local: (Book) -> CoverState,
                      sent: [String: CoverState], missed: (UUID) -> Bool = { _ in false }) -> [BMCoverStep] {
        books.compactMap { book -> BMCoverStep? in
            guard let row = BMShelf.match(book, in: rows) else { return nil }
            let mine = local(book), theirs = row.coverState
            var step = BMCoverStep(book: book.id, kind: .push, local: mine, remote: theirs, pin: row.userBookId)
            switch CoverRule.move(local: mine, remote: theirs) {
            case .push:
                if sent[book.id.uuidString] == mine { return nil }
            case .pull:
                guard !missed(book.id), let url = row.coverUrl.flatMap({ URL(string: $0) }) else { return nil }
                step.kind = .pull
                step.urls = [url]
            case .none:
                guard mine.source == nil, theirs.source == nil, !missed(book.id) else { return nil }
                let guesses = row.coverGuesses
                guard !guesses.isEmpty else { return nil }
                step.kind = .guess
                step.urls = guesses
            }
            return step
        }
    }
}

private struct BMShelfReply: Decodable { var books: [BMShelfRow] }

/// Which shelf row a local book is — the ladder the push side runs: the pin,
/// then a folded title + author match.
enum BMShelf {
    private static func fold(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func stripBrackets(_ s: String) -> String {
        var out = s
        for (open, close) in [("(", ")"), ("[", "]")] as [(Character, Character)] {
            while let a = out.firstIndex(of: open), let b = out[a...].firstIndex(of: close) {
                out.replaceSubrange(a...b, with: " ")
            }
        }
        return out
    }

    /// The shapes a file's title can take: itself, the series note stripped
    /// ("Dune (Dune Chronicles, #1)" files as "Dune"), and the part ahead of a
    /// subtitle marker.
    static func titleForms(_ s: String) -> Set<String> {
        if let hit = formsMemo.get(s) { return hit }
        let forms = computeTitleForms(s)
        formsMemo.set(s, forms)
        return forms
    }

    /// `titleForms` is pure and `match` asks for the same few thousand titles over and over (every
    /// book against every row), so the answers are remembered. Capped so it cannot grow without end.
    private final class FormsMemo: @unchecked Sendable {
        private let lock = NSLock()
        private var table: [String: Set<String>] = [:]

        func get(_ key: String) -> Set<String>? {
            lock.lock(); defer { lock.unlock() }
            return table[key]
        }

        func set(_ key: String, _ value: Set<String>) {
            lock.lock(); defer { lock.unlock() }
            if table.count >= 8_000 { table.removeAll(keepingCapacity: true) }
            table[key] = value
        }
    }

    private static let formsMemo = FormsMemo()

    private static func computeTitleForms(_ s: String) -> Set<String> {
        var forms: Set<String> = [fold(s), fold(stripBrackets(s))]
        func head(_ t: String) -> String {
            var h = t
            for marker in [" — ", " – ", ": ", " - "] {
                if let r = h.range(of: marker) { h = String(h[..<r.lowerBound]) }
            }
            return h
        }
        forms.insert(fold(head(s)))
        forms.insert(fold(head(stripBrackets(s))))
        forms.remove("")
        return forms
    }

    static func titlesAgree(_ want: String, _ got: String) -> Bool {
        let ws = titleForms(want)
        return titleForms(got).contains { g in
            ws.contains { w in
                w == g
                    || (w.count >= 8 && g.hasPrefix(w + " "))
                    || (g.count >= 8 && w.hasPrefix(g + " "))
            }
        }
    }

    /// First initial + surname, so "Herbert, Frank" and "Frank Herbert (Author)" agree.
    private static func nameKey(_ s: String) -> String? {
        let parts = fold(stripBrackets(s)).split(separator: " ").map(String.init)
        guard let first = parts.first, let last = parts.last else { return nil }
        return "\(first.prefix(1)) \(last)"
    }

    static func authorsAgree(_ want: String, _ got: String?) -> Bool {
        guard !want.isEmpty, let got, !got.isEmpty else { return true } // a missing author never decides
        let gotKeys = Set(
            got.replacingOccurrences(of: " and ", with: ";")
                .replacingOccurrences(of: "&", with: ";")
                .split(separator: ";").compactMap { nameKey(String($0)) })
        let wanted = sendableAuthor(want)
        return gotKeys.contains(nameKey(wanted) ?? "") || gotKeys.contains(nameKey(want) ?? "")
    }

    /// Two author lines name the same person, either way round ("Melville, Herman" and "Herman Melville & …") — and
    /// a missing author is nobody's, where `authorsAgree` lets it pass so a match by title can decide.
    static func sameAuthor(_ a: String, _ b: String) -> Bool {
        let a = a.trimmingCharacters(in: .whitespaces), b = b.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return authorsAgree(a, b) || authorsAgree(b, a)
    }

    static func match(_ book: Book, in rows: [BMShelfRow]) -> BMShelfRow? {
        if let pin = book.bookmasterId, let hit = rows.first(where: { $0.userBookId == pin }) {
            return hit
        }
        return match(title: book.title, author: book.author, isbn: book.isbn,
                     openLibraryId: book.openLibraryId, in: rows)
    }

    /// The same ladder for something that is not a `Book` yet — a catalogue
    /// hit or a lookup candidate. There is no pin to try; that is what the
    /// match is for.
    static func match(title: String, author: String, isbn: String?, openLibraryId: String?,
                      in rows: [BMShelfRow]) -> BMShelfRow? {
        if let id = openLibraryId, !id.isEmpty,
           let hit = rows.first(where: { $0.openLibraryId == id }) { return hit }
        if let raw = isbn, let isbn = ISBN.canonical(raw),
           let hit = rows.first(where: { $0.isbn.flatMap(ISBN.canonical) == isbn }) { return hit }
        // a title alone is not the book: a name that says no author is not every row whose title agrees with it
        // ("Dune" with none is not Frank Herbert's), and a row that names nobody is not this book's either —
        // the jacket and the pin a match brings would be another book's
        let named = author.trimmingCharacters(in: .whitespaces)
        return rows.first { row in
            let rowAuthor = (row.author ?? "").trimmingCharacters(in: .whitespaces)
            guard named.isEmpty == rowAuthor.isEmpty, titlesAgree(title, row.title) else { return false }
            return authorsAgree(author, row.author)
        }
    }
}

/// The shelf as the Shelf screen shows it: what BookMaster has that this iPhone has no file for.
extension BMShelf {
    struct Group: Identifiable, Equatable {
        var title: String
        var rows: [BMShelfRow]
        var id: String { title }
    }

    static func label(forStatus status: String) -> String {
        switch status {
        case "reading": return "Reading"
        case "read": return "Read"
        case "want_to_read": return "Want to read"
        case "dnf", "abandoned": return "Abandoned"
        default: return status.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// The rows no book in `books` is — by the pin, then by title and author, as `match` does.
    static func missing(from rows: [BMShelfRow], on books: [Book]) -> [BMShelfRow] {
        rows.filter { row in !books.contains { match($0, in: [row]) != nil } }
    }

    /// Up next first (in its own order), then what is being read, wanted and finished, then anything else.
    static func groups(_ rows: [BMShelfRow]) -> [Group] {
        let queued = rows.filter { $0.upNext != nil }.sorted { ($0.upNext ?? 0) < ($1.upNext ?? 0) }
        let rest = rows.filter { $0.upNext == nil }
        let known: Set<String> = ["reading", "want_to_read", "read"]
        let all: [Group] = [
            Group(title: "Up next", rows: queued),
            Group(title: "Reading", rows: rest.filter { $0.status == "reading" }),
            Group(title: "Want to read", rows: rest.filter { $0.status == "want_to_read" }),
            Group(title: "Finished", rows: rest.filter { $0.status == "read" }),
            Group(title: "Other", rows: rest.filter { !known.contains($0.status) }),
        ]
        return all.filter { !$0.rows.isEmpty }
    }
}

extension BookMaster {
    /// Decorate the library with what the shelf knows. Pageturner's own
    /// position stays the local truth — a remote percent is shown, never imposed.
    /// False when the shelf could not be fetched (offline, or a refusal) and the last copy stands.
    @discardableResult
    func pullShelf(into library: LibraryStore) async -> Bool {
        guard let user else { return false }
        #if DEBUG
        // a made-up link has nothing to pull: the fake shelf is the shelf
        if isFake { return true }
        #endif
        guard let (data, status) = try? await get("library", query: ["username": user.username]),
              (200..<300).contains(status),
              let reply = try? JSONDecoder().decode(BMShelfReply.self, from: data),
              self.user?.username == user.username   // unlinked, or another reader linked, while it was out
        else { return false }
        keepShelf(reply.books)
        var changes: [(UUID, (inout Book) -> Void)] = []
        for book in library.books {
            guard let row = BMShelf.match(book, in: reply.books) else {
                // gone from the shelf (removed on BookMaster): the badges, rating and Up next go with it
                if book.bmStatus != nil || book.bmRating != nil || book.bmRemotePercent != nil || book.bmUpNext != nil {
                    changes.append((book.id, { b in
                        b.bmStatus = nil
                        b.bmRating = nil
                        b.bmRemotePercent = nil
                        b.bmUpNext = nil
                    }))
                }
                continue
            }
            let shelf = (id: row.userBookId, status: row.status, rating: row.rating,
                         percent: row.percent, upNext: row.upNext != nil)
            changes.append((book.id, { b in
                // the matched row wins: a stale pin (deleted there, or left by
                // another reader) is replaced, a good one comes back unchanged
                b.bookmasterId = shelf.id
                b.bmStatus = shelf.status
                b.bmRating = shelf.rating
                b.bmRemotePercent = shelf.percent
                b.bmUpNext = shelf.upNext
                // catalogue facts fill gaps only — what this copy already
                // knows about itself is never rewritten from afar
                if b.isbn == nil { b.isbn = row.isbn }
                if b.openLibraryId == nil { b.openLibraryId = row.openLibraryId }
                if b.year == nil, let year = row.publishedYear { b.year = String(year) }
                if b.bookDescription == nil || b.bookDescription?.isEmpty == true {
                    if let blurb = row.description, !blurb.isEmpty { b.bookDescription = blurb }
                }
            }))
        }
        library.applyShelf(changes)
        // and the covers, settled with the shelf's by the one rule (`syncCovers`) — in the background: the refresh
        // spinner should not wait on a string of image transfers
        syncCoversSoon(library)
        return true
    }

    /// A library book moved to another shelf — the way out of Reading now. "Want to read" means
    /// never started: the local place is forgotten with it (left standing, the next position push
    /// would flip the row back to "reading"). "Abandoned" sets it aside and keeps the place.
    /// The book's BookMaster fields follow the row the bridge answers with; on a failure nothing
    /// local changes and the reason is shown.
    func moveToShelf(_ status: BMShelfStatus, bookID: UUID, library: LibraryStore) {
        guard let book = library.books.first(where: { $0.id == bookID }) else { return }
        Task {
            do {
                let reply = try await shelve(pin: book.bookmasterId, ref: book.bookMasterRef, status: status)
                library.updateBookMaster(bookID) { b in
                    if let row = reply.userBook {
                        b.bookmasterId = row.userBookId
                        b.bmStatus = row.status
                        b.bmRating = row.rating
                        b.bmRemotePercent = row.percent
                        b.bmUpNext = row.upNext != nil
                    } else {
                        b.bmStatus = status.rawValue
                    }
                }
                if status == .wantToRead {
                    dropQueuedProgress(bookKey: book.id.uuidString, ref: book.bookMasterRef)
                    library.restart(bookID)
                }
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    // A cover URL that gave nothing (a 404, not an image) is not asked again on every pull.
    private static let coverMissKey = "bm-cover-miss"
    private static let coverMissHours: Double = 6

    static func recentlyMissedCover(_ id: UUID) -> Bool {
        let misses = UserDefaults.standard.dictionary(forKey: coverMissKey) as? [String: Double] ?? [:]
        guard let at = misses[id.uuidString] else { return false }
        return Date().timeIntervalSince1970 - at < coverMissHours * 3600
    }

    static func noteCoverMiss(_ id: UUID) {
        var misses = UserDefaults.standard.dictionary(forKey: coverMissKey) as? [String: Double] ?? [:]
        let now = Date().timeIntervalSince1970
        misses = misses.filter { now - $0.value < coverMissHours * 3600 }   // old entries expire
        misses[id.uuidString] = now
        UserDefaults.standard.set(misses, forKey: coverMissKey)
    }
}
