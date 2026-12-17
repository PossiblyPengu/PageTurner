import Foundation

/// A cover for every book that arrives without one — a file with no art inside, a book added from Drive by name.
///
/// BookMaster first: when the book is on the reader's shelf there, the jacket that shelf shows comes down (a pick made
/// there, the art another phone sent up, the one BookMaster's own lookup found), so both apps show the same cover.
/// Otherwise the catalogues are asked, as BookMaster asks them when a book is added there — Apple's publisher art
/// first, Open Library's where Apple has none (`CatalogueSearch`) — and only a match that really is the book counts
/// (`MetadataLookup.sureMatch`). What is found is a lookup's (`found`): the book's own art, or a pick, replaces it,
/// and it goes on to BookMaster at the next sync where the shelf has none.
///
/// Every cover is the physical book's, a jacket: an audiobook's square art is looked past for one (`portraitCovers`) —
/// the same book's ebook on the shelf, else the catalogues' print edition — and a lookup never brings square art in.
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
        await portraitCovers(Set(ids), library: library)
    }

    /// Books that wear square art (an audiobook's, which the reader did not pick) get the physical book's jacket
    /// instead. `only` narrows it to some books (ones just added); without it the whole shelf is weighed, and the
    /// books asked about lately are left (`PortraitCover.wants`), so this is cheap to call on every return to the app.
    static func portraitCovers(_ only: Set<UUID>? = nil, library: LibraryStore) async {
        let now = Date().timeIntervalSince1970
        let tries = PortraitTries.read()
        let wanting = library.books.filter { book in
            (only?.contains(book.id) ?? true)
                && PortraitCover.wants(library.coverState(for: book), lastTried: tries[book.id.uuidString], now: now)
        }.prefix(most).map(\.id)
        guard !wanting.isEmpty else { return }
        var landed = false
        var next = 0
        await withTaskGroup(of: Bool.self) { group in
            func start() {
                guard next < wanting.count else { return }
                let id = wanting[next]
                next += 1
                group.addTask { @MainActor in await portrait(id, library: library) }
            }
            for _ in 0 ..< 3 { start() }
            while let did = await group.next() {
                landed = landed || did
                start()
            }
        }
        if landed { BookMaster.shared.syncCoversSoon(library) }
    }

    /// One book's physical jacket: its own ebook's, where the shelf has one (the same title and an author that agrees —
    /// `Companion`), else the catalogues' print edition.
    private static func portrait(_ id: UUID, library: LibraryStore) async -> Bool {
        guard let book = library.books.first(where: { $0.id == id }) else { return false }
        if let data = twinJacket(of: book, library: library), library.offerCover(data, to: id, source: .found) {
            Log.event("library", "“\(book.title)” wears its ebook's jacket")
            return true
        }
        // asked now, so a book the lookup could not place is not asked again at once; one that lands is no longer wanted
        PortraitTries.note(id)
        guard let match = await MetadataLookup.sureMatch(for: book, physical: true), !match.coverURLs.isEmpty else { return false }
        let landed = await MetadataLookup.applyCover(from: match.coverURLs, to: book, library: library, source: .found,
                                                     portraitOnly: true)
        if landed { Log.event("library", "found the physical jacket for “\(book.title)”") }
        return landed
    }

    /// The cover of the same book's other edition on the shelf, when that is a jacket (not square art).
    private static func twinJacket(of book: Book, library: LibraryStore) -> Data? {
        guard let twin = Companion.match(for: book, in: library.books) else { return nil }
        let state = library.coverState(for: twin)
        guard state.source != nil, !state.square else { return nil }
        return try? Data(contentsOf: library.coverURL(for: twin))
    }

    /// One book's jacket from the catalogues, where it still has none. An audiobook's is the print edition's
    /// (`physical`), and only a jacket-shaped picture lands — never the square art an audio catalogue answers with.
    private static func find(_ id: UUID, library: LibraryStore) async -> Bool {
        guard let book = library.books.first(where: { $0.id == id }), library.coverState(for: book).source == nil,
              let match = await MetadataLookup.sureMatch(for: book, physical: book.isAudio), !match.coverURLs.isEmpty
        else { return false }
        let landed = await MetadataLookup.applyCover(from: match.coverURLs, to: book, library: library,
                                                     source: .found, onlyIfMissing: true, portraitOnly: true)
        if landed { Log.event("library", "found a cover for “\(book.title)”") }
        return landed
    }
}

/// When each book was last looked into for a jacket (seconds since 1970), kept on the phone.
@MainActor
private enum PortraitTries {
    nonisolated private static let key = "portrait-cover-tries"

    static func read() -> [String: Double] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
    }

    static func note(_ id: UUID) {
        var tries = read()
        tries[id.uuidString] = Date().timeIntervalSince1970
        UserDefaults.standard.set(tries, forKey: key)
    }
}
