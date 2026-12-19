import Foundation
import Observation

enum AppTab: Hashable {
    /// `bookmaster` holds every one of BookMaster's pages, drawn natively, behind one menu (`AppRouter.bmPage`).
    case reading, library, bookmaster
}

/// An ebook opening from the 3D book standing on its page (`BookOpeningLayer`): the book turns to face the reader and
/// grows to fill the screen, its cover swinging open on its spine, and the reader is put up under it once the page
/// fills the screen.
struct CoverOpening: Identifiable {
    let id = UUID()
    let book: Book
    /// Where the standing book sat on its page, in screen points.
    let from: CGRect
}

/// BookMaster has a book further on than this device — asked before it opens.
struct ResumePrompt: Identifiable {
    let id = UUID()
    let book: Book
    /// BookMaster's place, 0…1.
    let fraction: Double
}

/// What is on screen above the tabs: the book sheets and settings — and which
/// tab is up, since the Reading tab is itself the reader and the player. One
/// place decides, so a book opened from the library, search or a sheet goes to
/// the same destination.
@Observable
@MainActor
final class AppRouter {
    /// The selected tab. Opening a book lands on Reading, where the book is.
    var tab: AppTab = .library
    /// The book open in the Reading tab — nil when the tab shows its browse list.
    var reading: Book?
    var detail: Book?
    var editing: Book?
    var showSettings = false
    /// The Google Drive browser, for adding books from the Drive.
    var showDrive = false
    /// BookMaster's sign-in sheet (the Together and Stats prompts open it directly).
    var showLink = false
    var shelfTarget: ShelfTarget?
    var resumePrompt: ResumePrompt?
    /// A book just finished: the sheet that asks for a rating and what to do with its file (`FinishedBookSheet`).
    var finished: Book?
    /// One of the web apps, full screen over the tabs: where a tapped notification, or a link out of a BookMaster
    /// page into Kindred or Quest Log, leads.
    var browser: BMWebLaunch?
    /// The chat as a full page over whatever is up — what the floating chat button opens.
    var showChat = false
    /// Set to have the library shelf filter to this text (a book page's author tap); the shelf clears it once read.
    var librarySearch: String?
    /// Books the reader has just added (the file picker, "Open in"): the library takes its filters off so they are in
    /// view, and says what came in, with Open for one. A book added under a filter (Finished, an author) used to look
    /// as if nothing had happened.
    var justAdded: [UUID] = []
    /// The screens that cover the floating button's place (the chat itself, the in-app browser), by
    /// identity, so one that appears twice still counts once.
    private(set) var chatButtonHiders: Set<UUID> = []

    /// An ebook opening from the standing book on its page, over everything in a window of its own: the reader comes
    /// up under it (`openingCovered`), and the page is put away under it once it covers the screen (`openingFilled`).
    var opening: CoverOpening?
    /// The book whose reader came up under its opened book: while it loads it shows its page alone — its cover was
    /// opened a moment ago, and a second one leaning in would be the book shutting again.
    private(set) var openedByCover: UUID?

    /// An ebook is open in the Reading tab and that tab is up: the reader, where nothing floats.
    var readerOpen: Bool { tab == .reading && reading != nil }

    /// The audiobook's full player fills the Reading tab and that tab is up. It is the screen's own, poured edge to
    /// edge, with its tools at the bottom: nothing floats over it either.
    var playerOpen: Bool { tab == .reading && reading == nil && PlaybackCoordinator.shared.player != nil }

    /// The BookMaster tab's stack: its contents (the reading year's cover and chapters) at the root, then the chapter
    /// on screen and what has been opened below it (a book, a series…).
    var bmPath: [BMDestination] = []
    /// The chapter on screen: the last chapter on the tab's stack, nil while the contents is showing.
    var bmPage: BMPage? {
        for destination in bmPath.reversed() {
            if case let .chapter(page) = destination { return page }
        }
        return nil
    }

    /// The tab a book was opened from: leaving the book goes back there (it always went to the Library, from the
    /// Reading tab's list too).
    private var openedFrom: AppTab = .library

    /// Note where the book about to be shown is opened from — not while a book or the player already fills the Reading
    /// tab (one book opened from another goes back where the first came from).
    private func noteOpening() {
        if tab != .reading || (reading == nil && PlaybackCoordinator.shared.player == nil) { openedFrom = tab }
    }

    /// The player from the mini player: the Reading tab, an ebook open there put away.
    func showPlayer() {
        noteOpening()
        reading = nil
        tab = .reading
    }

    /// The BookMaster tab, at a chapter of the reading year (`page`) — and, with `then`, at what lies below it (a book's
    /// page on the shelf).
    func showBookMaster(_ page: BMPage, then path: [BMDestination] = []) {
        bmPath = [.chapter(page)] + path
        tab = .bookmaster
    }

    /// The BookMaster tab, at its contents — the year book's cover and the chapters.
    func showBookMasterContents() {
        bmPath = []
        tab = .bookmaster
    }

    /// Show books that have just come in: the Library tab, unless a book is being read.
    func showAdded(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        justAdded = ids
        if !readerOpen, tab != .library, !presenting { tab = .library }
    }

    func hideChatButton(_ id: UUID, _ hide: Bool) {
        if hide { chatButtonHiders.insert(id) } else { chatButtonHiders.remove(id) }
    }

    /// Close whatever sheet is up, so a request from outside lands on screen.
    /// Something is up over the tabs that a book opening by itself would close (an edit, Settings, the chat…).
    var presenting: Bool {
        detail != nil || editing != nil || shelfTarget != nil || showSettings || showLink || showDrive
            || showChat || browser != nil || resumePrompt != nil || finished != nil
    }

    /// A book has just been finished (the reader left at its end, an audiobook played out, Mark as Finished): ask
    /// once for a rating and what to do with its file. Not when it isn't finished, was asked already, or there is
    /// nothing to ask (no BookMaster to rate for, no file left). A sheet that is up (the book's page, after Mark as
    /// Finished there) is let go first — two at once can't be shown.
    func offerFinished(_ id: UUID, library: LibraryStore) {
        guard let book = library.books.first(where: { $0.id == id }) else { return }
        let share = book.progression ?? 0
        guard share >= 0.995 else {
            Log.event("finished", "not asked about “\(book.title)”: it stands at \(Int((share * 100).rounded()))%")
            return
        }
        guard !FinishedAsk.asked(id), FinishedBookSheet.worthAsking(book, library: library) else {
            Log.event("finished", "not asked about “\(book.title)” again: asked once for this finish")
            return
        }
        FinishedAsk.mark(id)
        // never at once: a sheet asked for while a menu or another sheet is still going away is refused by iOS without
        // a word — the request was lost, and the `finished` left set kept every later one waiting behind it. Something
        // up (the book's page after Mark as Finished there, the settings) is waited for, for up to a minute.
        Task { @MainActor [weak self] in
            guard let self else { return }
            let free = await self.whenFree(settling: true)
            guard free, let latest = library.books.first(where: { $0.id == id }) else {
                // still covered: the book can be asked about another time
                FinishedAsk.forget(id)
                Log.event("finished", "not asked about “\(book.title)”: something else stayed up")
                return
            }
            Log.event("finished", "asking about “\(latest.title)”")
            #if DEBUG
            NSLog("PTFinishedAsked %@", latest.title)   // the simulator run's check (85, 86)
            #endif
            self.finished = latest
        }
    }

    /// Wait until nothing of ours is up over the tabs, so what comes next is shown: iOS refuses, without a word, a sheet
    /// or alert asked for while another is still going away, so a hand-off from one to the next after a guessed pause
    /// was lost whenever the pause was short. `settling`: something was just put away (a sheet, a menu) — its slide
    /// down is waited out first. Whatever is up is waited for up to `limit` seconds, then its slide too. False when
    /// something stayed up throughout.
    @discardableResult
    func whenFree(settling: Bool, limit: Double = 60) async -> Bool {
        let slide: UInt64 = 600_000_000
        if settling { try? await Task.sleep(nanoseconds: slide) }
        guard presenting else { return true }
        var waited = 0.0
        while presenting, waited < limit {
            try? await Task.sleep(nanoseconds: 250_000_000)
            waited += 0.25
        }
        guard !presenting else { return false }
        try? await Task.sleep(nanoseconds: slide)
        return !presenting
    }

    func dismissPresentations() {
        detail = nil
        editing = nil
        shelfTarget = nil
        showSettings = false
        showLink = false
        showDrive = false
        showChat = false
        browser = nil
        resumePrompt = nil
        finished = nil
    }

    /// Go where a notification leads — from its banner, or from the list. It is read by then.
    func open(_ item: BMInboxItem) {
        BMInboxStore.shared.markRead(ids: [item.id])
        switch BMInbox.destination(for: item) {
        case .chat:
            // already in front: closing and opening it again would lose the draft and the place
            if showChat { Notifier.shared.noteChatOpened(); return }
            openSuite(.chat, covered: presenting)
        case .together:
            dismissPresentations()
            showBookMaster(.together)
        case let .web(app, url):
            openSuite(.web(app, url), covered: presenting)
        }
    }

    /// Open the chat or one of the web apps. Whatever is up (the settings, say) is put away first; what is asked
    /// for follows once it is gone. `covered`: something was up when the request came, so its going is waited out.
    func openSuite(_ target: BMDeepLink.Target, covered: Bool) {
        guard BookMaster.shared.isLinked else { return }
        dismissPresentations()
        if covered {
            Task { @MainActor [weak self] in
                guard let self, await self.whenFree(settling: true) else { return }
                self.present(target)
            }
        } else {
            present(target)
        }
    }

    private func present(_ target: BMDeepLink.Target) {
        switch target {
        case .chat:
            Notifier.shared.noteChatOpened()
            showChat = true
        case let .web(app, url) where app == .bookmaster:
            // every BookMaster page is drawn here (`BMRoute`): a link to one shows it in the tab, a book or a series
            // under the page that has it. The chat is its own screen, with its own way out; an address none of these
            // is (a `/link/…` hand-off, a page BookMaster adds later) is BookMaster's own page over the app.
            switch BMRoute.of(url) {
            case .chat:
                showChat = true
                if BMWebPolicy.isChat(url) { BMWebPages.shared.tab(.chat).open(BMWebNav.embedded(url)) }
            case let .page(page):
                showBookMaster(page)
            case let .book(pin):
                showBookMaster(.shelf, then: [.book(.pin(pin))])
            case let .series(id):
                showBookMaster(.series, then: [.series(id)])
            case let .web(url):
                browser = BMWebLaunch(app: .bookmaster, url: BMWebNav.embedded(url))
            }
        case let .web(app, url):
            browser = BMWebLaunch(app: app, url: url)
        }
    }

    func openShelves(_ ids: [UUID]) { shelfTarget = ShelfTarget(bookIDs: ids) }

    /// Open a book: an audiobook goes to the player (and keeps playing when it
    /// is left); anything else opens in the reader. Either way the Reading tab
    /// is where the book is. When BookMaster has the book further on than this
    /// device, that is asked about first. `cover`: where the book's standing
    /// book sat on its page when Read was tapped there — an ebook that goes
    /// straight to the reader opens from it (`BookOpeningLayer`), the page
    /// staying up under the opening until it covers it.
    func open(_ book: Book, library: LibraryStore, cover: CGRect? = nil) {
        // a book still in the Drive has nothing to open: its page is where it is downloaded
        if library.inCloud.contains(book.id) {
            OpenAt.cancel(for: book.id)
            detail = book
            return
        }
        // a book whose file has gone: its page says so, with the way to find the file or remove the book (an alert used
        // to say "remove it" and offer only OK)
        if library.hasNoFile(book) {
            OpenAt.cancel(for: book.id)
            Log.event("library", "“\(book.title)” has no file: its page is shown")
            detail = book
            return
        }
        if let fraction = resumeQuestion(for: book) {
            let prompt = ResumePrompt(book: book, fraction: fraction)
            // the book's page still up (Read tapped there): it goes first, and the question comes up over the tabs
            // once it has gone, as it did when the page waited for its dismissal before the book opened
            if detail?.id == book.id {
                detail = nil
                Task { @MainActor [weak self] in
                    guard let self, await self.whenFree(settling: true) else { return }
                    self.resumePrompt = prompt
                }
            } else {
                resumePrompt = prompt
            }
            return
        }
        launch(book, library: library, cover: cover)
    }

    /// BookMaster's place, when opening the book asks whether to go there: not when the book is being opened at a place
    /// of its own (a highlight, its other edition's place — "Listen from Here" was asked over and could be overridden).
    private func resumeQuestion(for book: Book) -> Double? {
        guard AppPrefs.resumeAsk, !OpenAt.isPending(for: book.id), !AudioStartAt.isPending(for: book.id) else { return nil }
        return ResumeOffer.target(for: book)
    }

    /// `open` just after a sheet or menu was put away. A book that goes straight to the reader or the player goes now;
    /// one that would put something up — its page (no file, still in the Drive) or "continue from BookMaster?" —
    /// waits for what is going away to go: iOS refuses, without a word, what is asked for meanwhile, and a refused
    /// question left `resumePrompt` set, so the book never opened and everything that waits for a free screen waited.
    func openAfterDismissing(_ book: Book, library: LibraryStore) {
        let presents = library.inCloud.contains(book.id) || library.hasNoFile(book) || resumeQuestion(for: book) != nil
        guard presents else {
            open(book, library: library)
            return
        }
        Task { @MainActor [weak self] in
            guard let self, await self.whenFree(settling: true) else { return }
            self.open(library.books.first { $0.id == book.id } ?? book, library: library)
        }
    }

    /// The answer to the resume prompt: jump to BookMaster's place or stay put —
    /// either way the book then opens.
    func answer(_ prompt: ResumePrompt, jump: Bool, library: LibraryStore) {
        resumePrompt = nil
        library.answerResume(prompt.book.id, fraction: jump ? prompt.fraction : nil)
        launch(library.books.first { $0.id == prompt.book.id } ?? prompt.book, library: library)
    }

    /// Play an audiobook that is still in the Drive straight from there, without downloading it.
    func stream(_ book: Book, library: LibraryStore) {
        guard book.isAudio else { return }
        detail = nil
        launch(book, library: library)
    }

    /// Give back the space of a book's files and keep the book (`LibraryStore.removeFile`): what is playing, read to
    /// or open from them is put away first.
    func removeFile(_ book: Book, library: LibraryStore) { removeFiles([book], library: library) }

    func removeFiles(_ books: [Book], library: LibraryStore) {
        for book in books {
            if PlaybackCoordinator.shared.bookID == book.id { PlaybackCoordinator.shared.stop() }
            ReadAloudHost.shared.stop(bookID: book.id)
            if reading?.id == book.id { reading = nil }
        }
        library.removeFiles(books.map(\.id))
    }

    /// Remove books from the library, with Undo (`LibraryStore.remove`): what is open, playing or read aloud from them
    /// is put away first.
    func remove(_ books: [Book], library: LibraryStore) {
        for book in books { putAway(book.id) }
        library.remove(books)
    }

    /// A book is about to leave the library (removed, or merged into another copy): what is playing, read aloud
    /// or open from it is put away first.
    func putAway(_ id: UUID) {
        if PlaybackCoordinator.shared.bookID == id { PlaybackCoordinator.shared.stop() }
        AudioQueue.shared.drop(id)
        ReadAloudHost.shared.stop(bookID: id)
        if reading?.id == id { reading = nil }
        if detail?.id == id { detail = nil }
        if editing?.id == id { editing = nil }
    }

    /// "Mark as Finished" — records it and tells BookMaster; when the "clear files of finished books" setting is on,
    /// the files go too (the book stays).
    func markFinished(_ book: Book, library: LibraryStore) {
        library.markFinished(book.id)
        if AppPrefs.autoClearFinished { removeFile(book, library: library) }
        offerFinished(book.id, library: library)
    }

    /// The settings sweep: every finished book's files removed, the books kept. How many, and the space given back.
    @discardableResult
    func clearFinishedBooks(library: LibraryStore) -> (cleared: Int, freed: Int64) {
        let targets = library.clearableFinished()
        removeFiles(targets.map(\.book), library: library)
        return (targets.count, targets.reduce(Int64(0)) { $0 + $1.bytes })
    }

    /// The now-playing strip for a book being read aloud was tapped: the book, at the place the voice has reached.
    func openNarration() {
        guard let book = ReadAloudHost.shared.held?.book else { return }
        noteOpening()
        reading = book
        tab = .reading
    }

    /// Leaving an open book: back to the tab it was opened from (`openedFrom`), with the position kept so the
    /// Reading tab's list can offer it again. A book that was finished behind the
    /// reader or player frees its files here, when the setting is on — never out
    /// from under audio still playing (a re-listen).
    func leaveReading(library: LibraryStore) {
        let playback = PlaybackCoordinator.shared
        // the library's record, not the copy the reader was opened with: that still has the place it was opened at, so
        // a book finished in this sitting never counted as finished here
        let leaving = (reading ?? playback.bookID.flatMap { id in library.books.first { $0.id == id } })
            .flatMap { left in library.books.first { $0.id == left.id } }
        reading = nil
        openedByCover = nil
        // the Reading tab only while it will show its list: an audiobook still loaded fills it (leaving the player
        // there would come straight back to it)
        tab = openedFrom == .reading && playback.player != nil ? .library : openedFrom
        if AppPrefs.autoClearFinished, let book = leaving,
           (book.progression ?? 0) >= 0.995, playback.player?.isPlaying != true {
            removeFile(book, library: library)
        }
    }

    private func launch(_ book: Book, library: LibraryStore, cover: CGRect? = nil) {
        noteOpening()
        // one opening at a time: a book opened by other means meanwhile (Siri, a notice) goes straight in
        opening = nil
        openedByCover = nil
        if book.isAudio {
            // an ebook still open in the Reading tab would cover the player: close it (its view saves the place)
            reading = nil
            PlaybackCoordinator.shared.start(book, library: library)
        } else if let cover {
            // the standing book opens first; the reader comes up under it when the page fills the screen (`openingCovered`)
            opening = CoverOpening(book: book, from: cover)
            return
        } else {
            reading = book
        }
        tab = .reading
    }

    /// The opening has grown to fill the screen (the page in the reader's colour covers all of it): the book's page
    /// is put away under it, so the reader that comes up under the opening is not behind a sheet.
    func openingFilled(_ opening: CoverOpening) {
        guard self.opening?.id == opening.id else { return }
        if detail?.id == opening.book.id { detail = nil }
    }

    /// The opened book's page fills the screen: the reader goes up under it. `opened` is false when the book never
    /// moved (Reduce Motion, a book off the screen), and the reader then loads as it always has. The book's page, if
    /// it is still up, goes under it.
    func openingCovered(_ opening: CoverOpening, opened: Bool) {
        guard self.opening?.id == opening.id else { return }
        if detail?.id == opening.book.id { detail = nil }
        openedByCover = opened ? opening.book.id : nil
        reading = opening.book
        tab = .reading
    }

    /// The page has faded into the reader: the opening is over.
    func openingDone(_ opening: CoverOpening) {
        if self.opening?.id == opening.id { self.opening = nil }
    }
}
