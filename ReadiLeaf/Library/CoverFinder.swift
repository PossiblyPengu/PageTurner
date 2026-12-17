import Foundation

/// A cover for every book that arrives without one — a file with no art inside, a book added from Drive by name.
///
/// BookMaster first: when the book is on the reader's shelf there, the jacket that shelf shows comes down (a pick made
/// there, the art another phone sent up, the one BookMaster's own lookup found), so both apps show the same cover.
/// Otherwise the catalogues are asked, as BookMaster asks them when a book is added there — Apple's publisher art
/// first, Open Library's where Apple has none (`CatalogueSearch`) — and only a match that really is the book counts
/// (`MetadataLookup.sureMatch`). What is found is a lookup's (`found`): the book's own art, or a pick, replaces it,
/// and it goes on to BookMaster at the next sync where the shelf has none.
@MainActor
enum CoverFinder {
    /// A big folder adds hundreds: the first forty are looked up now (the catalogues limit how often they may be
    /// asked); the rest are left for Find Details.
    nonisolated static let most = 40

    static func run(_ ids: [UUID], library: LibraryStore) async {
        guard !ids.isEmpty else { return }
        await BookMaster.shared.syncCovers(library, only: Set(ids))
        let bare = Array(ids.filter { id in
            library.books.first(where: { $0.id == id }).map { library.coverState(for: $0).source == nil } ?? false
        }.prefix(most))
        guard !bare.isEmpty else { return }
        var found = false
        // three at a time: a folder of books is not done one slow answer after another
        var next = 0
        await withTaskGroup(of: Bool.self) { group in
            func start() {
                guard next < bare.count else { return }
                let id = bare[next]
                next += 1
                group.addTask { @MainActor in await find(id, library: library) }
            }
            for _ in 0 ..< 3 { start() }
            while let landed = await group.next() {
                found = found || landed
                start()
            }
        }
        if found { BookMaster.shared.syncCoversSoon(library) }
    }

    /// One book's jacket from the catalogues, where it still has none.
    private static func find(_ id: UUID, library: LibraryStore) async -> Bool {
        guard let book = library.books.first(where: { $0.id == id }), library.coverState(for: book).source == nil,
              let match = await MetadataLookup.sureMatch(for: book), !match.coverURLs.isEmpty
        else { return false }
        let landed = await MetadataLookup.applyCover(from: match.coverURLs, to: book, library: library,
                                                     source: .found, onlyIfMissing: true)
        if landed { Log.event("library", "found a cover for “\(book.title)”") }
        return landed
    }
}
