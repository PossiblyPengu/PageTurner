import UIKit

/// Covers between this phone and BookMaster, by the one rule both keep (`CoverRule`; shared/covers.ts there).
///
/// After every shelf pull, and as soon as the reader picks a jacket, each book on the shelf is weighed: the phone's
/// cover goes up where it beats BookMaster's (the reader's pick, the art in the book's own file over a lookup's), and
/// BookMaster's comes down where it beats the phone's (a pick made there, any cover for a book with none). Between
/// two of a kind each side keeps its own, so a cover moves once and then settles.
extension BookMaster {
    /// What was last sent up for each book, per reader — so a cover BookMaster did not take is not sent again at
    /// every sync (a BookMaster from before the rule does not say what it kept).
    private var coverSentKey: String { "bm-cover-sent-" + (user?.username ?? "") }
    /// The send-once list this replaced.
    private static let oldSentKey = "bm-covers-sent"

    private static var coverRun: Task<Void, Never>?
    private static var coverRunAgain = false

    /// A jacket the reader has just chosen for a book: weighed with BookMaster's now, not at the next pull.
    func coverChosen(_ id: UUID, library: LibraryStore) {
        syncCoversSoon(library)
    }

    /// Settle the covers in the background. One run at a time; a call during a run starts another after it.
    func syncCoversSoon(_ library: LibraryStore) {
        guard Self.coverRun == nil else {
            Self.coverRunAgain = true
            return
        }
        Self.coverRun = Task {
            await syncCovers(library)
            Self.coverRun = nil
            if Self.coverRunAgain {
                Self.coverRunAgain = false
                syncCoversSoon(library)
            }
        }
    }

    /// Weigh every shelved book's cover against its row's, and move what the rule says to move. `only` narrows it
    /// to some books (ones just added). Works from the shelf as last pulled; each step is skipped if its book's
    /// cover changed while earlier steps ran.
    func syncCovers(_ library: LibraryStore, only ids: Set<UUID>? = nil) async {
        guard isLinked else { return }
        #if DEBUG
        if isFake { return }
        #endif
        UserDefaults.standard.removeObject(forKey: Self.oldSentKey)
        var sent = sentCovers()
        let books = ids.map { ids in library.books.filter { ids.contains($0.id) } } ?? library.books
        let steps = BMCoverPlan.steps(books: books, rows: shelfRows, local: { library.coverState(for: $0) },
                                      sent: sent, missed: Self.recentlyMissedCover)
        for step in steps {
            guard !Task.isCancelled, isLinked else { return }
            guard let book = library.books.first(where: { $0.id == step.book }),
                  library.coverState(for: book) == step.local else { continue }
            switch step.kind {
            case .push:
                guard syncEnabled, AppPrefs.sendCovers, let jpeg = library.coverUpload(for: book) else { continue }
                guard let reply = await pushCover(ref: book.bookMasterRef, jpeg: jpeg, state: step.local) else { continue }
                sent[book.id.uuidString] = step.local
                keepSentCovers(sent)
                if let cover = reply.cover { noteRowCover(step.pin, cover) }
                Log.event("bookmaster", reply.applied == false
                    ? "cover of “\(book.title)” sent; BookMaster kept its own"
                    : "cover of “\(book.title)” sent")
            case .pull:
                guard let source = step.remote.source else { continue }
                if await take(step.urls, for: book, as: source, at: step.remote.at ?? 0, over: step.local, library: library) {
                    Log.event("bookmaster", "cover of “\(book.title)” taken from BookMaster")
                }
            case .guess:
                // a lookup's jacket where neither side had one; it goes up at the next sync, so BookMaster has it too
                _ = await take(step.urls, for: book, as: .found, at: CoverRule.now(), over: step.local, library: library)
            }
        }
    }

    /// Download a cover and put it on the book, if the book still wears what the step was decided on. A download
    /// that comes to nothing is not asked again for a while (`noteCoverMiss`).
    private func take(_ urls: [URL], for book: Book, as source: CoverSource, at: Double, over expected: CoverState,
                      library: LibraryStore) async -> Bool {
        guard let image = await CoverFetch.firstImage(in: urls),
              let jpeg = image.jpegData(compressionQuality: 0.85) else {
            Self.noteCoverMiss(book.id)
            return false
        }
        return library.setCover(jpeg, on: book.id, source: source, at: at, ifStill: expected)
    }

    private func sentCovers() -> [String: CoverState] {
        guard let data = UserDefaults.standard.data(forKey: coverSentKey) else { return [:] }
        return (try? JSONDecoder().decode([String: CoverState].self, from: data)) ?? [:]
    }

    private func keepSentCovers(_ sent: [String: CoverState]) {
        if let data = try? JSONEncoder().encode(sent) { UserDefaults.standard.set(data, forKey: coverSentKey) }
    }
}
