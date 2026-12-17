import Foundation
import Observation
import ReadiumShared

/// "Find that passage": the reader's own search, run over every book in the library one after another.
///
/// Readium's search (`Publication.search`) asks one book, and the reader's Contents sheet asks the open one. Here
/// each book with text is opened in turn — most recently opened first — searched, and let go, so a line
/// half-remembered is found without knowing which book it was in. A newer query stops the older, and only the
/// newest writes; a result opens the book at its place (`OpenAt`). Nothing is indexed or kept between launches:
/// the books are read as they are, which costs a few seconds on a large library and shows what it finds as it goes.
@MainActor
@Observable
final class LibraryTextSearch {
    static let shared = LibraryTextSearch()

    /// What was found so far, capped a book and in all (`LibrarySearch.keeping`), in the order the books came.
    private(set) var hits: [LibrarySearch.Hit] = []
    /// How many books have been looked through, of how many there are with a file to look through.
    private(set) var looked = 0
    private(set) var looking = 0
    /// A search is running: the list may still grow.
    private(set) var searching = false
    /// The query the search is for — "" when none is.
    private(set) var answered = ""

    /// What each query found, so a letter typed back or the search reopened is answered at once: a walk over
    /// every book is a few seconds. The last few are kept, in memory only, and a book added or removed since
    /// makes them stale — its count is in the key.
    private var cached: [String: [LibrarySearch.Hit]] = [:]
    private var cachedOrder: [String] = []
    private nonisolated static let cachedQueries = 4

    private var task: Task<Void, Never>?

    /// Look through every book for `query`. Fewer than two letters looks for nothing — and stops what is
    /// running: one letter is every book.
    func search(_ query: String, in library: LibraryStore) {
        let terms = query.trimmingCharacters(in: .whitespaces)
        guard LibrarySearch.looksThrough(terms) else { return reset() }
        // one search at a time owns the list: an older one finishing late must not write over this one
        task?.cancel()
        answered = terms
        let key = "\(terms)|\(library.books.count)"
        let stamp = LibrarySearchCache.stamp(bookCount: library.books.count)
        // an answer kept on disk answers at once: no book is opened for it
        if let known = cached[key] ?? LibrarySearchCache.read(terms, stamp: stamp) {
            hits = known
            searching = false
            return
        }
        hits = []
        looked = 0
        searching = true
        let books = BookSort.sorted(library.books, order: .recent).filter { !$0.isAudio }
        looking = books.filter { !library.hasNoFile($0) }.count
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            for book in books {
                guard !Task.isCancelled else { return }
                guard !library.hasNoFile(book),
                      let publication = try? await Readium.shared.open(url: library.fileURL(for: book))
                else { continue }
                let found = await Self.found(terms, in: publication, book: book)
                guard !Task.isCancelled else { return }
                if !found.isEmpty { hits = LibrarySearch.keeping(hits + found) }
                looked += 1
                // the list is full: no later book can add to it, so the walk stops here
                if hits.count >= LibrarySearch.total { break }
            }
            guard !Task.isCancelled else { return }
            searching = false
            // what the walk found stays on disk: typed again later, it answers without opening a book
            LibrarySearchCache.write(hits, for: terms, stamp: stamp)
            remember(key)
        }
    }

    /// Forget the results — the search field was cleared, or too few letters are typed. A query already looked
    /// for is still kept, so typing it back is instant.
    func reset() {
        task?.cancel()
        task = nil
        hits = []
        looked = 0
        looking = 0
        searching = false
        answered = ""
    }

    /// Keep this query's results, the last few only: a query typed back or reopened is answered at once.
    private func remember(_ key: String) {
        cached[key] = hits
        cachedOrder.removeAll { $0 == key }
        cachedOrder.append(key)
        while cachedOrder.count > Self.cachedQueries {
            cached.removeValue(forKey: cachedOrder.removeFirst())
        }
    }

    /// The passages one book holds for `query`, at most a book's share. A book whose search cannot run answers
    /// nothing: the rest are still looked through.
    private static func found(_ query: String, in publication: Publication, book: Book) async -> [LibrarySearch.Hit] {
        guard case let .success(iterator) = await publication.search(query: query) else { return [] }
        var out: [LibrarySearch.Hit] = []
        while let page = try? await iterator.next().get() {
            for locator in page.locators {
                guard out.count < LibrarySearch.perBook else { return out }
                guard let json = try? locator.jsonString() else { continue }
                let chapter = locator.title?.trimmingCharacters(in: .whitespaces)
                out.append(LibrarySearch.Hit(
                    bookID: book.id,
                    title: book.title,
                    chapter: (chapter?.isEmpty ?? true) ? nil : chapter,
                    before: LibrarySearch.before(locator.text.before ?? ""),
                    match: (locator.text.highlight ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " "),
                    after: LibrarySearch.after(locator.text.after ?? ""),
                    locatorJSON: json,
                    progression: locator.locations.totalProgression ?? 0
                ))
            }
            if Task.isCancelled { return out }
        }
        return out
    }
}
