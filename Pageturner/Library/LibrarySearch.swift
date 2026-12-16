import Foundation

/// What one result of the library's own search is, how much of it is shown, and how many are kept.
///
/// The reader's Contents sheet searches the open book (`Publication.search`); this searches every book in the
/// library at once, so a half-remembered line is found without knowing which book it was in (`LibraryTextSearch`
/// asks Readium and opens the book). Pure, so `Checks` runs the snippets and the caps.
enum LibrarySearch {
    /// A passage the query was found in.
    struct Hit: Equatable, Identifiable, Codable {
        let bookID: UUID
        let title: String
        /// The chapter the passage is in, as the book names it — nil when it names none.
        var chapter: String?
        /// The words either side of the match, cut to a snippet each so a result is a phrase, not the paragraph.
        var before = ""
        /// The words that matched, spaces closed up.
        var match = ""
        var after = ""
        /// The place, as Readium writes it (JSON) — what `OpenAt` opens the book at.
        let locatorJSON: String
        /// 0…1 through the book.
        let progression: Double
        /// A place in a book is one result: the same query cannot find it twice.
        var id: String { "\(bookID.uuidString)|\(locatorJSON)" }
    }

    /// The most results one book brings, and in all: "the" in a long book is thousands, and a list that long is
    /// no answer. The first books looked through fill the list — those most recently opened come first.
    static let perBook = 3
    static let total = 60

    /// A highlight or note the query's words are in: the highlight, and the book it is on — what the library lists
    /// under the books, beside the passages.
    struct Found: Equatable, Identifiable {
        let bookID: UUID
        let title: String
        let highlight: Highlight
        /// A highlight is one result: its own id.
        var id: UUID { highlight.id }
    }

    /// The most highlights and notes a query lists: ten, a list longer than that is no answer.
    static let foundLimit = 10

    /// The highlights and notes the query's words are in, across the library: each whose words or note holds every
    /// one of the query's words (`localizedStandardContains`, as the Highlights screen's search words do), newest
    /// first, at most `limit`. A query shorter than two letters finds nothing (`looksThrough`), and so does no limit.
    static func found(in books: [Book], query: String, limit: Int = foundLimit) -> [Found] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard looksThrough(trimmed), limit > 0 else { return [] }
        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        return books
            .flatMap { book in
                book.highlights.filter { highlight in
                    tokens.allSatisfy { token in
                        highlight.text.localizedStandardContains(token)
                            || (highlight.note ?? "").localizedStandardContains(token)
                    }
                }.map { Found(bookID: book.id, title: book.title, highlight: $0) }
            }
            .sorted { $0.highlight.createdAt > $1.highlight.createdAt }
            .prefix(limit)
            .map { $0 }
    }
    /// How much either side of a match is shown.
    static let beforeLimit = 48
    static let afterLimit = 96

    /// The end of `text`, cut to `limit` letters — the words before a match, marked where they were cut off.
    /// The window's first word goes whether or not the cut fell between words: a window of the last so many letters
    /// rarely starts on one, and half a word reads worse than one fewer. A limit of none is no cut at all.
    static func before(_ text: String, limit: Int = beforeLimit) -> String {
        let closed = flatten(text)
        guard limit > 0, closed.count > limit else { return closed }
        let window = String(closed.suffix(limit))
        guard let space = window.firstIndex(where: \.isWhitespace) else { return "…" + window }
        return "…" + window[window.index(after: space)...]
    }

    /// The start of `text`, cut to `limit` letters at a word's end and marked where it runs on.
    static func after(_ text: String, limit: Int = afterLimit) -> String {
        let closed = flatten(text)
        guard limit > 0, closed.count > limit else { return closed }
        let window = String(closed.prefix(limit))
        guard let space = window.lastIndex(where: \.isWhitespace) else { return window + "…" }
        return String(window[..<space]) + "…"
    }

    /// Whether a query is one looked through the books at all: two letters or more, spaces either side aside — one
    /// letter is every book, and a query that is not looked through draws no passages and no waiting line for them.
    static func looksThrough(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespaces).count >= 2
    }

    /// The results to show, in the order they came: at most `perBook` for one book and `total` in all.
    static func keeping(_ hits: [Hit], perBook: Int = perBook, total: Int = total) -> [Hit] {
        var counts: [UUID: Int] = [:]
        var out: [Hit] = []
        for hit in hits {
            guard out.count < max(total, 0) else { break }
            let taken = counts[hit.bookID, default: 0]
            guard taken < max(perBook, 0) else { continue }
            counts[hit.bookID] = taken + 1
            out.append(hit)
        }
        return out
    }

    /// `text` on one line: a snippet of a paragraph is read as a sentence, not as a page of line breaks.
    private static func flatten(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
