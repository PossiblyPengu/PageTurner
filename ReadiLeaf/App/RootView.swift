import SwiftUI

/// The app's frame: tabs, the mini player docked above them, and everything
/// that presents over the tabs. On iOS 26 the tab bar and its mini player are
/// Liquid Glass and the bar shrinks as you scroll; before that it is a plain
/// tab bar with the mini player above it.
struct RootView: View {
    @EnvironmentObject private var library: LibraryStore
    @AppStorage("app-appearance") private var appAppearance = "system"
    @AppStorage("bm-badge") private var bmBadge = true
    @State private var router = AppRouter()
    /// Whether the docked strip may be switched on yet (`accessoryReady`): it comes up a beat after `showMiniPlayer`
    /// does, never before — see `modernShell`.
    @State private var accessoryReady = false
    /// A cover and the book's page opened from it are matched in this, so the page grows out of the cover (iOS 18).
    @Namespace private var zoom
    private let playback = PlaybackCoordinator.shared
    private let speech = ReadAloudHost.shared
    private let downloads = DriveDownloads.shared
    private let focus = AudioFocus.shared
    private let bookMaster = BookMaster.shared
    private let notifier = Notifier.shared
    private let inbox = BMInboxStore.shared
    private let intents = IntentRouter.shared

    /// The app-wide scheme: "system" leaves it to iOS.
    private var scheme: ColorScheme? {
        switch appAppearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        // grouped, so no one expression is a long chain the compiler has to solve at once
        // a book opening from its cover goes over the chat button and the tab bar too
        routing(alerts(bookSheets(shell.overlay { chatButton }.overlay { BookOpeningLayer() }.overlay(alignment: .top) {
            VStack(spacing: 8) {
                BMBannerHost()
                RemovalUndoHost()
            }
        })))
            .tint(.ptAccent)
            // the reader sets its own scheme inside; this is the preference for the rest
            .preferredColorScheme(scheme)
            // outermost, so the tabs and everything presented over them can read it
            .environment(router)
            .environment(\.ptZoomNamespace, zoom)
    }

    /// Requests that arrive from outside: a tapped suggestion notification, Siri,
    /// Shortcuts, a Spotlight result.
    private func routing<V: View>(_ content: V) -> some View {
        content
            .onChange(of: notifier.openTogether, initial: true) { _, open in
                guard open else { return }
                router.dismissPresentations()
                router.showBookMaster(.together)
                notifier.openTogether = false
            }
            .onChange(of: notifier.tappedItemID, initial: true) { _, id in
                guard let id else { return }
                notifier.tappedItemID = nil
                openNotification(id)
            }
            // however the link ended (a button, or three refusals), its leftovers go: pins, Up next, banners
            .onChange(of: bookMaster.isLinked) { old, linked in
                guard old, !linked else { return }
                library.clearBookMasterFields()
                notifier.reset()
                // the account's token and notifications went, but the reminder to read is the app's own: its nights are
                // made again, and the push token is forgotten with the account it belonged to
                Push.shared.refresh()
                Task { await Reminders.shared.refresh() }
                // the web apps' sign-ins, Quest Log's unlocked room among them, belong to the reader who went away
                Task { await BMWebPages.shared.clearSignIns() }
            }
            .onChange(of: intents.request, initial: true) { _, request in
                guard let request else { return }
                intents.request = nil
                handle(request)
            }
            // where a link out of a BookMaster tab goes (Kindred, Quest Log), and where presence says you are
            .onAppear { BMWebPages.shared.onLeaveTab = { [router = self.router] app, url in router.browser = BMWebLaunch(app: app, url: url) } }
            .onChange(of: router.tab, initial: true) { _, _ in sayWhere() }
            .onChange(of: router.bmPage) { _, _ in sayWhere() }
            // a reminder or a plan never comes over a book that is open: the reader, or the audiobook's player
            .onChange(of: bookInFront, initial: true) { _, open in Reminders.shared.noteBookOpen(open) }
            #if DEBUG
            // CI simulator run: launch arguments choose a screen (Debug/DebugScenario.swift)
            .task { await DebugScenario.run(library: library, router: router) { router.tab = $0 } }
            #endif
    }

    /// Where presence says the reader is: the tab, and on BookMaster's which page.
    private func sayWhere() {
        switch router.tab {
        case .bookmaster: bookMaster.place = router.bmPage == .progress ? "stats" : "bookmaster"
        case .library: bookMaster.place = "library"
        case .reading: break   // the reader and the player say where they are themselves
        }
    }

    /// A book is in front: the reader, or the player the Reading tab shows. The reminder to read never comes over it.
    private var bookInFront: Bool {
        router.readerOpen || (router.tab == .reading && playback.player != nil)
    }

    /// A tapped notification leads where its inbox item does; a pile ("3 new things") or one the inbox no longer
    /// holds leads to the Together tab.
    private func openNotification(_ id: String) {
        let inbox = BMInboxStore.shared
        inbox.loadIfNeeded()
        if let item = inbox.items.first(where: { $0.id == id }) {
            router.open(item)
        } else {
            router.dismissPresentations()
            router.showBookMaster(.together)
        }
    }

    private func handle(_ request: IntentRouter.Request) {
        let covered = router.presenting
        if case let .added(ids) = request {
            // nothing is closed for it: the library says so when it is next in view
            router.showAdded(ids)
            return
        }
        if case let .bookFinished(id) = request {
            // nothing is closed for it: it waits for what is up to go (`offerFinished`)
            router.offerFinished(id, library: library)
            return
        }
        if case let .openDownloaded(id) = request {
            // a book open in the Reading tab (on screen or not) is never swapped out for one that has just come down,
            // and nothing the reader is in the middle of is closed for it — an edit, Settings, the chat, the Drive
            // browser; only the book's own page, waiting on the download, gives way
            guard router.reading == nil, router.detail?.id == id || !router.presenting,
                  let book = library.books.first(where: { $0.id == id }) else { return }
            router.dismissPresentations()
            router.openAfterDismissing(book, library: library)
            return
        }
        router.dismissPresentations()
        switch request {
        case let .open(id):
            // a book that is gone still answers with its shelf, not with nothing
            router.tab = .library
            guard let book = library.books.first(where: { $0.id == id }) else { return }
            router.openAfterDismissing(book, library: library)
        case let .finish(id):
            router.tab = .library
            if let book = library.books.first(where: { $0.id == id }) {
                router.markFinished(book, library: library)
            }
        case let .restart(id):
            router.tab = .library
            library.restart(id)
        case .continueReading:
            // with nothing in progress the request still lands where one starts
            router.tab = .reading
            guard let book = library.continueBook else { return }
            router.openAfterDismissing(book, library: library)
        case let .openSuite(target):
            router.openSuite(target, covered: covered)
        case .importBooks:
            router.tab = .library
            // the picker is put up over a sheet put away for it once that has gone
            if covered {
                Task { if await router.whenFree(settling: true) { BookFilePicker.present { await addFiles($0) } } }
            } else {
                BookFilePicker.present { await addFiles($0) }
            }
        case let .show(tab):
            router.tab = tab
        case .openDownloaded, .bookFinished, .added:
            break   // handled above
        case let .switchVersion(id, page, chapter, progression):
            guard let book = library.books.first(where: { $0.id == id }) else { return }
            switchVersion(of: book, page: page, chapter: chapter, progression: progression)
        }
    }

    /// Files picked in Files, in the library: added, and the library says what came in (`AppRouter.justAdded`).
    private func addFiles(_ urls: [URL]) async {
        router.showAdded(await library.add(urls))
    }

    // MARK: Presentations

    /// A book's detail, its edit form, shelves and Settings.
    private func bookSheets<V: View>(_ content: V) -> some View {
        @Bindable var r = router
        return content
            // the page grows out of the cover it was opened from, and shrinks back into it
            .sheet(item: $r.detail) { book in detailSheet(book).ptZoomDestination(book.id) }
            .sheet(item: $r.editing) { book in editSheet(book) }
            .sheet(item: $r.shelfTarget) { ShelvesSheet(target: $0) }
            .sheet(isPresented: $r.showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $r.showChat) { BMChatScreen() }
            .fullScreenCover(item: $r.browser) { BMWebBrowserScreen(launch: $0) }
            .sheet(isPresented: $r.showLink) { linkSheet }
            .sheet(isPresented: $r.showDrive) { DriveBrowserView(purpose: .importBooks) }
            .sheet(item: $r.finished) { FinishedBookSheet(book: $0) }
    }

    /// BookMaster's sign-in; the code it ends with is spent here and the shelf pulled.
    private var linkSheet: some View {
        BookMasterLinkSheet(
            onCode: { code in
                router.showLink = false
                Task {
                    if let message = await BookMasterLinker.shared.finish(code: code) {
                        bookMaster.notice = "Couldn’t link BookMaster: \(message)"
                    } else {
                        // the pull settles the covers too (`syncCovers`)
                        await bookMaster.pullShelf(into: library)
                        await bookMaster.beat()
                        // nothing is told about without the link, so the push token is asked for now (`Push`)
                        Push.shared.refresh()
                    }
                }
            },
            onCancel: { router.showLink = false })
    }

    private func detailSheet(_ shown: Book) -> some View {
        // what the library holds now: a download that finished has given the book its real title and cover
        let book = library.books.first { $0.id == shown.id } ?? shown
        let cloud = downloads.badge(for: book.id, inCloud: library.inCloud.contains(book.id))
        return BookDetailSheet(
            // the cached image, not a fresh decode of the full-size file on every library change and download tick —
            // each a new image, which re-ran the page's colour sampling and cover animation
            book: book, cover: library.coverThumbnail(for: book, maxPixels: 1200),
            onOpen: {
                router.detail = nil
                // "Read again" starts from the beginning, not the last page
                if (book.progression ?? 0) >= 0.995 { library.restart(book.id) }
                // the page is going away: the "continue from BookMaster?" question waits for it (`openAfterDismissing`)
                router.openAfterDismissing(library.books.first { $0.id == book.id } ?? book, library: library)
            },
            onFinish: {
                router.markFinished(book, library: library)
                router.detail = nil
            },
            onRestart: {
                library.restart(book.id)
                router.detail = nil
            },
            onRate: { stars in
                library.rate(book.id, stars: stars)
            },
            cloud: cloud,
            downloadState: downloads.states[book.id],
            onDownload: { downloads.start(book, library: library, open: true) },
            onCancelDownload: { downloads.cancel(book.id) },
            onStream: book.isAudio ? { router.stream(book, library: library) } : nil,
            onShelfMove: { status in
                bookMaster.moveToShelf(status, bookID: book.id, library: library)
            },
            onLookup: { await MetadataLookup.enrichDriveBooks([book.id], library: library) },
            onTextVersion: book.ext == "pdf"
                ? { switchVersion(of: book, page: ReaderModel.savedPDFPage(of: book), chapter: nil, progression: nil) }
                : nil,
            onOriginalPDF: originalPDFAction(for: book))
    }

    /// A text version's way back to its PDF, while the PDF is still in the library.
    private func originalPDFAction(for book: Book) -> (() -> Void)? {
        guard let pdfID = book.textVersionOf, library.books.contains(where: { $0.id == pdfID }) else { return nil }
        return {
            let place = ReaderModel.savedChapter(of: book)
            switchVersion(of: book, page: nil, chapter: place?.index, progression: place?.progression)
        }
    }

    /// From a PDF to its text version — made the first time — or from the text version back to the PDF, opened at
    /// the same place: the page the reader was on, or the page the text they were reading came from.
    private func switchVersion(of book: Book, page: Int?, chapter: Int?, progression: Double?) {
        Task {
            do {
                let target: Book
                if let pdfID = book.textVersionOf {
                    guard let pdf = library.books.first(where: { $0.id == pdfID }) else { return }
                    target = pdf
                    if let chapter, let spots = book.pageSpots,
                       let p = PDFText.page(forChapter: chapter, progression: progression ?? 0, in: spots) {
                        OpenAt.request(.position(p + 1), for: pdf.id)
                    }
                } else {
                    let text = try await library.makeTextVersion(of: book)
                    target = text
                    if let page, let spots = text.pageSpots, let spot = PDFText.spot(forPage: page, in: spots) {
                        OpenAt.request(.chapter(spot.chapter, progression: spot.progression), for: text.id)
                    }
                }
                if router.detail != nil {
                    router.detail = nil
                    // the sheet goes first, so the reader isn't opened under it (nor the resume question refused)
                    await router.whenFree(settling: true)
                }
                router.open(target, library: library)
            } catch is CancellationError {
                return
            } catch {
                library.report(error.localizedDescription, title: "Couldn’t Switch Versions")
            }
        }
    }

    private func editSheet(_ book: Book) -> some View {
        BookEditSheet(book: book)
    }

    /// What went wrong, BookMaster's notice and the "continue from BookMaster?" question. (Removing a book is asked
    /// over the book itself — a cover, Book Info's row, the select bar: `RemoveBookDialog`.)
    private func alerts<V: View>(_ content: V) -> some View {
        content
            // imports can start from any tab, so their failures are reported here — and whatever else went wrong, under
            // a title that says what was being done
            .alert(library.lastErrorTitle ?? "Something Went Wrong", isPresented: Binding(
                get: { library.lastError != nil },
                set: { if !$0 { library.lastError = nil; library.lastErrorTitle = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(library.lastError ?? "")
            }
            .alert((bookMaster.notice ?? "BookMaster").ptAlertTitle(or: "BookMaster"), isPresented: noticeShown) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(bookMaster.notice ?? "")
            }
            .alert(
                "Continue from BookMaster?",
                isPresented: resumeShown,
                presenting: router.resumePrompt
            ) { prompt in
                Button("Go to \(ResumeOffer.label(prompt.fraction))") {
                    router.answer(prompt, jump: true, library: library)
                }
                Button("Stay at \(ResumeOffer.label(prompt.book.progression ?? 0))") {
                    router.answer(prompt, jump: false, library: library)
                }
                Button("Cancel", role: .cancel) {}
            } message: { prompt in
                Text(Self.resumeMessage(prompt))
            }
    }

    private var noticeShown: Binding<Bool> {
        Binding(get: { bookMaster.notice != nil }, set: { if !$0 { bookMaster.notice = nil } })
    }

    private var resumeShown: Binding<Bool> {
        Binding(get: { router.resumePrompt != nil }, set: { if !$0 { router.resumePrompt = nil } })
    }

    private static func resumeMessage(_ prompt: ResumePrompt) -> String {
        let remote = ResumeOffer.label(prompt.fraction)
        let here = ResumeOffer.label(prompt.book.progression ?? 0)
        return "BookMaster has you \(remote) of the way through “\(prompt.book.title)”. This device is at \(here)."
    }

    // MARK: Shells

    @ViewBuilder
    private var shell: some View {
        // the bottom accessory can be switched off from iOS 26.1
        if #available(iOS 26.1, *) {
            modernShell
        } else {
            classicShell
        }
    }

    @available(iOS 26.1, *)
    private var modernShell: some View {
        @Bindable var r = router
        return TabView(selection: $r.tab) {
            Tab("Read", systemImage: "book.fill", value: AppTab.reading) {
                ReadingTabView()
            }
            Tab("Library", systemImage: "square.grid.3x3.fill", value: AppTab.library) {
                LibraryView()
            }
            Tab("BookMaster", systemImage: "person.2.fill", value: AppTab.bookmaster) {
                BookMasterTabView()
            }
            .badge(bmBadge ? inbox.unreadCount : 0)
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: showMiniPlayer && accessoryReady) { miniPlayer }
        // Closing the player with its chevron changes the tab, the player's colour scheme and `showMiniPlayer` in one
        // transaction, and a bottom accessory switched on in the middle of that sometimes never shows: the strip is
        // missing until something else moves it. Off goes at once; on waits for the tab change to settle.
        .task(id: showMiniPlayer) {
            guard showMiniPlayer else { accessoryReady = false; return }
            guard !accessoryReady else { return }
            try? await Task.sleep(for: .milliseconds(Self.accessoryDelay))
            if !Task.isCancelled { accessoryReady = true }
        }
    }

    /// How long the strip waits after the tab change that brings it back (milliseconds): past the player's sink and the
    /// tab bar's cross-fade, short enough to read as part of the same move.
    private static let accessoryDelay = 350

    private var classicShell: some View {
        @Bindable var r = router
        return TabView(selection: $r.tab) {
            withMiniPlayer(ReadingTabView())
                .tabItem { Label("Read", systemImage: "book.fill") }
                .tag(AppTab.reading)
            withMiniPlayer(LibraryView())
                .tabItem { Label("Library", systemImage: "square.grid.3x3.fill") }
                .tag(AppTab.library)
            withMiniPlayer(BookMasterTabView())
                .tabItem { Label("BookMaster", systemImage: "person.2.fill") }
                .badge(bmBadge ? inbox.unreadCount : 0)
                .tag(AppTab.bookmaster)
        }
    }

    // MARK: Pieces

    /// The chat button that floats over every tab but the reader. The tab bar — and the mini player
    /// above it, when one is up — is room it keeps clear.
    private var chatButton: some View {
        BMChatButtonLayer(bottomReserve: showMiniPlayer ? 128 : 64)
    }

    /// The strip that is docked: the audiobook in the player, or a book being read aloud — in the reader in front, or
    /// held after its reader was left (`ReadAloudHost`) — whichever took the stage last when both are there. The
    /// audiobook's steps aside while its full player fills the Reading tab, and the narration's while its reader is in
    /// front with its own bar; reading an ebook with audio going keeps the audiobook's, as the way back.
    private var nowPlaying: NowPlayingBar? {
        let readerInFront = router.tab == .reading && router.reading != nil
        // the reader in front reading aloud: its own bar has it, and it still contends for the stage
        let narrationInFront = readerInFront && speech.inFront?.readAloud != nil
        return NowPlayingBar.choose(
            audiobook: playback.player != nil,
            narration: speech.held?.readAloud != nil || narrationInFront,
            holder: focus.holder,
            narrationOnScreen: narrationInFront,
            playerOnScreen: router.tab == .reading && router.reading == nil)
    }

    private var showMiniPlayer: Bool { nowPlaying != nil }

    @ViewBuilder
    private var miniPlayer: some View {
        switch nowPlaying {
        case .audiobook:
            if let player = playback.player {
                MiniPlayer(player: player) { router.showPlayer() }
            }
        case .narration:
            if let held = speech.held, let readAloud = held.readAloud {
                NarrationMiniPlayer(
                    model: held, readAloud: readAloud, cover: library.coverThumbnail(for: held.book, maxPixels: 120)
                ) { router.openNarration() }
            }
        case nil:
            EmptyView()
        }
    }

    /// Before iOS 26 there is no bottom accessory, so the strip rides
    /// above the tab bar as an inset of each tab — a floating capsule,
    /// the same silhouette the accessory has.
    private func withMiniPlayer<V: View>(_ content: V) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 6) {
            if showMiniPlayer {
                miniPlayer
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .ptGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.horizontal, 12)
            }
        }
    }

}

