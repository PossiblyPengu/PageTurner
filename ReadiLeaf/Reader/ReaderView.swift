import ReadiumNavigator
import ReadiumShared
import SwiftUI

struct ReaderView: View {
    @StateObject private var model: ReaderModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @State private var showContents = false
    /// A highlight whose editor opens once Contents has gone (`showContents`' onDismiss): a sheet asked for while
    /// another is still going away is refused by iOS.
    @State private var editAfterContents: Highlight?
    @State private var showSettings = false
    /// The book's colour, on the glass of the controls over the page (`ptGlassTint`).
    @State private var chromeTint: SwiftUI.Color?
    @State private var showVoices = false
    @State private var showGoTo = false
    /// The field for a page number (`GoToPageSheet`) — the footer's page, for a book that gives its print pages.
    @State private var showPage = false
    @State private var showLight = false
    @State private var showStory = false
    /// The bookmark whose note and colour are being named (held from the bookmark button, or a row in Contents).
    @State private var namingBookmark: Bookmark?
    /// A bookmark from the Contents list to name once Contents has gone: the sheet is a sheet too, and two at once are
    /// refused.
    @State private var bookmarkAfterContents: Bookmark?
    /// The scrubber's value while the finger is on it (or until the page catches up).
    @State private var scrubbing: Double?
    @AppStorage("readerShowsTimeLeft") private var showsTimeLeft = false
    @State private var dragging = false
    @State private var scrubTask: Task<Void, Never>?
    /// Whether the reader is on screen: a book left open in the Reading tab stays mounted while another tab is
    /// shown, and must not start sittings or keep the screen awake from there.
    @State private var visible = false
    @State private var exportFile: ShareItem?
    @State private var copied = false
    @State private var contentsTab: ContentsTab = .chapters
    /// The switch to a PDF's text version (or back) is under way — making a text version takes a moment.
    @State private var switchingVersion = false
    /// The wait before the screen is turned down while the voice reads (`applyDim`).
    @State private var dimTask: Task<Void, Never>?

    /// The way out of the book: the Reading tab is the book's home, so leaving
    /// it is a tab switch, not a dismissal.
    private let onBack: () -> Void
    private let library: LibraryStore
    /// The cover's small lean-in while the book loads.
    @State private var opening = false

    init(book: Book, library: LibraryStore, onBack: @escaping () -> Void) {
        // a book still being read aloud after its reader was left comes back as the same reader
        _model = StateObject(wrappedValue: ReadAloudHost.shared.take(for: book) ?? ReaderModel(book: book, library: library))
        self.library = library
        self.onBack = onBack
    }

    /// The page's own light or dark — the chrome, the sheets and the status bar follow it.
    private var scheme: ColorScheme { model.activeSettings.theme.isDark ? .dark : .light }

    var body: some View {
        // grouped, so no one expression is a long chain the compiler has to solve at once
        sheets(lifecycle(layout))
            .preferredColorScheme(scheme)
    }

    private var layout: some View {
        ZStack {
            content
                .ptAnimation(.smooth(duration: 0.4), value: model.phase)
            // Night Light's veil and the ruler sit over the page, under the controls
            ReaderVeil(nightLight: model.settings.nightLight, warmth: model.settings.warmth, dim: model.settings.dim)
            if model.settings.ruler, model.phase == .ready {
                ReadingRuler(y: Binding(get: { model.settings.rulerY }, set: { model.settings.rulerY = $0 }))
            }
            if model.phase == .ready {
                VStack(spacing: 8) {
                    if model.showChrome {
                        header.transition(.move(edge: .top).combined(with: .opacity))
                    }
                    // a highlight or bookmark just taken away: the shell's glass Undo note, at the top of the page
                    ReaderUndoNote(model: model)
                    // the reading timer counts down over the page beside the top bar, whether or not the chrome is:
                    // a tap on the chip takes it back (`ReadingTimer`)
                    if let timer = model.timer {
                        timerChip(timer)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Spacer(minLength: 0)
                    // shown whether or not the chrome is: it appears because the reader scrolled away
                    if let readAloud = model.readAloud {
                        NarrationReturnChip(readAloud: readAloud)
                    }
                    if model.showChrome {
                        if let label = model.backLabel {
                            backChip(label)
                        }
                        if let index = model.searchHitIndex {
                            searchStepper(index: index, count: model.searchResults.count)
                        }
                        if let readAloud = model.readAloud, readAloud.isActive {
                            ReadAloudBar(
                                readAloud: readAloud,
                                rate: model.settings.speechRate,
                                rates: model.rateSteps,
                                onInteraction: model.revealChrome,
                                // a speed picked from the list, not cycled through to get to it
                                onRate: { step in
                                    model.settings.speechRate = step
                                    model.revealChrome()
                                },
                                onVoice: { model.holdChrome(); showVoices = true },
                                onStop: { model.stopReadAloud(); model.revealChrome() }
                            )
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        } else {
                            if let handsFree = model.handsFree {
                                HandsFreeBar(
                                    state: handsFree,
                                    onSlower: { model.handsFreeQuicker(false); model.revealChrome() },
                                    onQuicker: { model.handsFreeQuicker(true); model.revealChrome() },
                                    onStop: { model.stopHandsFree(); model.revealChrome() })
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                            footer.transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
                // the controls over the page take the book's colour — its cover's, or its jacket's — as a breath on the
                // glass, as Now Playing and Book Info take it on their backdrops
                .ptGlassTint(chromeTint)
            }
        }
        .task(id: model.book.id) {
            chromeTint = BookCoverView.tint(for: model.book, cover: library.coverThumbnail(for: model.book, maxPixels: 160))
        }
        .statusBarHidden(!model.showChrome)
        // the book fills the tab while it is read — the dock returns with the rest of the chrome
        .ptDockHidden(!model.showChrome)
        // a bookmark or highlight added is felt, not just seen
        .sensoryFeedback(trigger: model.book.bookmarks.count) { old, new in new > old ? .impact(weight: .light) : .selection }
        .sensoryFeedback(trigger: model.book.highlights.count) { old, new in new > old ? .success : nil }
        // the chrome breathes in and out rather than snapping — a soft spring, and none when motion is reduced
        .ptAnimation(.spring(duration: 0.45, bounce: 0.08), value: model.showChrome)
        .ptAnimation(.spring(duration: 0.45, bounce: 0.08), value: model.readAloud?.isActive)
        .ptAnimation(.spring(duration: 0.45, bounce: 0.08), value: model.backLabel)
        .ptAnimation(.spring(duration: 0.45, bounce: 0.08), value: model.timer)
    }

    /// The screen stays on while a book is open and on screen (unless the reader switched that off).
    private func keepAwake(_ on: Bool) {
        // pages turned hands-free need the screen as much as the reader does
        UIApplication.shared.isIdleTimerDisabled = on && (model.settings.keepAwake || model.handsFree != nil)
    }

    /// Dim the page while it is read aloud and the hands are off — the voice doesn't need the
    /// light. Chrome showing means a touch within a few seconds; a sheet must stay readable.
    private var wantsDim: Bool {
        visible && model.settings.dimWhileNarrating && model.readAloudPlaying
            && !model.showChrome && !sheetUp && model.notice == nil
    }

    /// Something is over the page: a sheet, a footnote, a highlight or a word being edited — every sheet the reader
    /// puts up, the quick Light sheet and the two "Go to" sheets among them, so the page waits behind each.
    private var sheetUp: Bool {
        if showContents || showSettings || showVoices || showStory { return true }
        if showLight || showGoTo || showPage { return true }
        if namingBookmark != nil { return true }
        if exportFile != nil || model.footnote != nil || model.editingHighlight != nil { return true }
        return model.pronouncing != nil || model.askingWho != nil || model.picked != nil
    }

    /// The volume buttons turn pages: asked for, the book in front with nothing over it, the app active, and no
    /// voice of ours speaking (the buttons are volume then).
    private var wantsVolumeTurns: Bool {
        visible && scenePhase == .active && model.phase == .ready && model.settings.volumeTurns && !model.readAloudPlaying
            && !sheetUp
    }

    /// Pages turned hands-free wait while something is over the page or the app is away.
    private var holdsHandsFree: Bool {
        !(visible && scenePhase == .active) || sheetUp
    }

    /// Turn the screen down once the hands have been off for a while (`NarrationDim.delay`), and back up at once
    /// when they return — a tap shows the controls, which ends `wantsDim`.
    private func applyDim(_ dim: Bool) {
        dimTask?.cancel()
        dimTask = nil
        guard dim else {
            ScreenDimmer.restore()
            return
        }
        dimTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(NarrationDim.delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            ScreenDimmer.dim()
        }
    }

    /// Opening, saving, and the sitting that BookMaster is told about.
    private func lifecycle<V: View>(_ content: V) -> some View {
        content
            .task {
                await model.open()
                // coming back to the tab starts a new sitting; beginSession is a no-op while one runs
                if model.phase == .ready {
                    model.beginSession()
                    // Night Light's schedule, looked at as the page opens: lit inside its window, given back outside it
                    model.refreshNightLight()
                }
            }
            .onChange(of: model.settings) { _, _ in model.applySettings() }
            .onChange(of: model.settings.keepAwake) { _, _ in keepAwake(true) }
            .onChange(of: wantsDim) { _, dim in applyDim(dim) }
            .onChange(of: wantsVolumeTurns) { _, on in model.volumeButtons(on) }
            .onChange(of: holdsHandsFree) { _, held in model.holdHandsFree(held) }
            .onChange(of: model.handsFree != nil) { _, _ in keepAwake(visible) }
            // A theme that follows the clock: look again every few minutes. A publisher built here was rebuilt on
            // every body evaluation, so each page turn and each show/hide of the chrome restarted its countdown —
            // with Auto Night on, refreshNight() could never fire while the reader was turning pages.
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(300))
                    guard !Task.isCancelled else { break }
                    model.refreshNight()
                }
            }
            // Night Light's schedule, looked at every half minute while the reader is open: the page lights inside its
            // window and gives the light back outside it
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    guard !Task.isCancelled else { break }
                    model.refreshNightLight()
                }
            }
            .onAppear {
                visible = true
                BookMaster.shared.place = "reader"
                keepAwake(true)
                ReadAloudHost.shared.show(model)
            }
            .onDisappear {
                visible = false
                model.volumeButtons(false)
                model.stopHandsFree()
                model.cancelTimer()   // leaving the reader takes the reading timer back, with its notification
                model.finishRemoval()  // an undo note does not outlive the reader it was offered in
                model.sleepCover(false)   // a cover put up as the app went inactive must not outlive the reader
                keepAwake(false)
                applyDim(false)
                model.flushSave()
                model.endSession()
                // narration under way goes on, with the now-playing strip to control it; anything else stops
                ReadAloudHost.shared.leave(model)
                // finished in this sitting: a rating, and what to do with the file (asked once — `FinishedAsk`)
                if model.finishedHere { IntentRouter.shared.request = .bookFinished(model.book.id) }
                BookMaster.shared.place = "library"
            }
            // a sitting ends when the app leaves the screen — not whenever it is next opened.
            // .inactive is its own case: locking the screen can park the app there without a
            // .background ever arriving (keep-awake or a live read-aloud session), so the
            // position lands on disk there too — only the session end waits for .background.
            .onChange(of: scenePhase) { old, phase in
                switch phase {
                // the catalogue write is queued behind the main thread: draining it here keeps
                // the place from being lost whether this or the app's own .background flush runs
                // first, and whether a .background ever arrives at all
                case .inactive:
                    // the brightness the reader turned down outlives the app on the home screen: given back first
                    applyDim(false)
                    // the cover is a photograph of the page as it leaves the screen — on the way back in
                    // (background → inactive) the page may be the blank one it hides
                    if old == .active, visible { model.sleepCover(true) }
                    model.flushSave(); library.flushSaves()
                    // locked with the voice going on, iOS can keep the app here without a .background: the page is
                    // nobody's to follow either way (following it behind the lock was the blank page on unlocking)
                    if visible { model.readerHidden() }
                case .background:
                    // (the reader was hidden on the way, at .inactive)
                    model.flushSave(); library.flushSaves(); model.endSession(); keepAwake(false)
                case .active:
                    // the cover always comes off, wherever the reader is now
                    model.wakeFromSleep()
                    guard visible else { break }
                    // in front again: the marks and the page catch up to the voice, now that they will paint
                    model.readerShown()
                    model.timerShown()   // one that ran out while the app was away goes, not lined up again
                    model.beginSession(); keepAwake(true); applyDim(wantsDim)
                default: break
                }
            }
            // once the page has caught up with the scrubber it lets go
            .onChange(of: model.book.progression) { _, _ in
                if !dragging { scrubbing = nil }
            }
            #if DEBUG
            // CI simulator run: put a sheet up once the book has opened (Debug/DebugScenario.swift)
            .task {
                guard let sheet = DebugScenario.readerSheet else { return }
                // the ones that act on the open book wait for it to open
                let needsBook = ["jump", "pdfsearch", "readaloud", "readaloudaway", "finishbook"].contains(sheet)
                try? await Task.sleep(nanoseconds: needsBook ? 7_000_000_000 : 3_000_000_000)
                switch sheet {
                case "pdfsearch":
                    model.search("fox")
                    contentsTab = .search
                    showContents = true
                case "contents": showContents = true
                // The Story So Far with a made-up recap, and while it is read aloud (`StorySoFarSheet`)
                case "story", "storylisten": showStory = true
                // Who's This? with a made-up answer, and while it is read aloud
                case "who", "wholisten": model.askingWho = ReaderModel.WhoQuestion(name: "Queequeg")
                case "settings": showSettings = true
                case "voices": showVoices = true
                case "search":
                    contentsTab = .search
                    showContents = true
                case "hidechrome": model.toggleChrome()
                // read aloud with the highlights and voice the launch asks for, to see them on the page
                case "readaloud":
                    DebugScenario.configureReadAloud(&model.settings)
                    model.applySettings()   // pushes a debug scroll-mode switch into the navigator
                    model.toggleReadAloud()
                // read aloud, then leave the reader: the voice must go on, with the now-playing strip over the library
                case "readaloudaway":
                    DebugScenario.configureReadAloud(&model.settings)
                    model.applySettings()
                    model.toggleReadAloud()
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    onBack()
                // a jump far ahead: the Back chip should appear
                case "jump": model.go(toProgression: 0.8)
                // read to the end: to the last pages, then turn forward past the last one — the "you finished it" sheet
                case "finishbook":
                    FinishedAsk.forget(model.book.id)
                    model.go(toProgression: 0.999)
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    _ = await model.turnPage(forward: true)
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    _ = await model.turnPage(forward: true)
                case "footnote":
                    model.footnote = Footnote(
                        text: "Ishmael is the narrator; the name is an invitation, not a claim.",
                        label: "1", link: ReadiumShared.Link(href: "chapter-1.xhtml"))
                case "highlight":
                    model.editingHighlight = Highlight(
                        locatorJSON: "{}", text: "It is a way I have of driving off the spleen and regulating the circulation.",
                        color: "blue", note: "Love this line.", chapter: "Chapter 1", progression: 0.03)
                default: break
                }
            }
            #endif
    }

    private func sheets<V: View>(_ content: V) -> some View {
        panels(content)
            .sheet(isPresented: $showVoices, onDismiss: model.revealChrome) {
                voiceSheet.preferredColorScheme(scheme)
            }
    }

    private func panels<V: View>(_ content: V) -> some View {
        content
            // a sheet is its own presentation: it doesn't inherit the reader's colour scheme
            .sheet(isPresented: $showContents, onDismiss: {
                model.revealChrome()
                if let highlight = editAfterContents {
                    editAfterContents = nil
                    model.editingHighlight = highlight
                } else if let bookmark = bookmarkAfterContents {
                    bookmarkAfterContents = nil
                    namingBookmark = bookmark
                }
            }) {
                contentsSheet.preferredColorScheme(scheme)
            }
            .sheet(isPresented: $showSettings, onDismiss: model.revealChrome) {
                settingsSheet.preferredColorScheme(scheme)
            }
            .sheet(isPresented: $showLight, onDismiss: model.revealChrome) {
                QuickLightSheet(settings: $model.settings)
                    .preferredColorScheme(scheme)
            }
            .sheet(isPresented: $showGoTo, onDismiss: model.revealChrome) {
                GoToSheet(at: shownProgress) { model.go(toProgression: $0) }
                    .preferredColorScheme(scheme)
            }
            .sheet(isPresented: $showPage, onDismiss: model.revealChrome) {
                GoToPageSheet(
                    page: model.pageNow ?? 1, count: model.pageTicks.count,
                    spot: { PageNumbers.spot(of: $0, in: model.pageTicks) },
                    onGo: { model.go(toPage: $0) })
                    .preferredColorScheme(scheme)
            }
            .sheet(item: $model.footnote) { note in
                FootnoteSheet(note: note) { model.goToFootnote(note) }
                    .preferredColorScheme(scheme)
            }
            .sheet(isPresented: $showStory) {
                StorySoFarSheet(
                    bookID: model.book.id, title: model.book.title,
                    voiceID: model.settings.voiceIdentifier, rate: model.settings.fittedSpeechRate,
                    jump: { model.goToChapter(href: $0) }
                ) { await model.textSoFar() }
                    .preferredColorScheme(scheme)
            }
            .sheet(item: $model.picked) { picked in
                SelectionChoicesSheet(picked: picked, canQuote: BookMaster.shared.isLinked) { choice in
                    model.act(choice, on: picked)
                }
                .preferredColorScheme(scheme)
            }
            .sheet(item: $model.askingWho) { question in
                WhoSheet(
                    name: question.name, book: model.book.title, bookID: model.book.id,
                    voiceID: model.settings.voiceIdentifier, rate: model.settings.fittedSpeechRate
                ) { await model.textSoFar() }
                    .preferredColorScheme(scheme)
            }
            .sheet(item: $model.pronouncing) { entry in
                PronunciationEditor(
                    entry: entry,
                    book: .init(id: model.book.id, title: model.book.title),
                    voiceID: model.settings.voiceIdentifier,
                    rate: model.settings.fittedSpeechRate)
                .preferredColorScheme(scheme)
            }
            .sheet(item: $model.editingHighlight) { highlight in
                HighlightEditorSheet(
                    highlight: highlight,
                    canQuote: BookMaster.shared.isLinked,
                    onSave: { color, note in model.updateHighlight(highlight.id, color: color, note: note) },
                    onDelete: { model.removeHighlight(highlight) },
                    onQuote: { await model.quoteHighlight(highlight) },
                    bookTitle: model.book.title,
                    bookAuthor: model.book.author,
                    cardTheme: model.activeSettings.theme
                )
                .preferredColorScheme(scheme)
            }
            .sheet(item: $namingBookmark, onDismiss: model.revealChrome) { bookmark in
                BookmarkNoteSheet(bookmark: bookmark, place: namingPlace(bookmark)) { color, note in
                    model.setBookmarkNote(bookmark.id, note: note, color: color)
                }
                .preferredColorScheme(scheme)
            }
            .alert("ReadiLeaf", isPresented: Binding(
                get: { model.notice != nil },
                set: { if !$0 { model.notice = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.notice ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            openingCover
        case .ready:
            if let controller = model.navigatorController {
                NavigatorRepresentable(controller: controller)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        case let .failed(message):
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(Color.ptMuted)
                Text(message)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                HStack(spacing: 12) {
                    Button("Try Again") { model.retry() }
                        .buttonStyle(.bordered)
                    Button("Back to Library") { onBack() }
                        .ptButtonStyle(prominent: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PTRoom().ignoresSafeArea())
        }
    }

    /// While the book loads: its jacket leans in over the page's own colour, so the flip
    /// to the text is a settling fade, not a spinner on blank. A book whose cover was opened a moment ago
    /// (`BookOpeningLayer`) shows its page alone: the cover leaning in again would be the book shutting.
    @ViewBuilder
    private var openingCover: some View {
        if router.openedByCover == model.book.id {
            openedPage
        } else {
            standingCover
        }
    }

    /// The page the opened cover left, until the text is on it — a spinner only if that takes a while.
    private var openedPage: some View {
        pageBackground
            .ignoresSafeArea()
            .overlay {
                ProgressView()
                    .controlSize(.small)
                    .opacity(opening ? 0.6 : 0)
            }
            .onAppear { withAnimation(.easeIn(duration: 0.3).delay(0.8)) { opening = true } }
            .transition(.opacity)
    }

    private var standingCover: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            BookSolidView(book: model.book, cover: library.coverThumbnail(for: model.book, maxPixels: 720), delay: 0.05)
                .frame(width: 200)
                .scaleEffect(opening ? 1 : 0.9)
                .opacity(opening ? 1 : 0)
            Text(model.book.title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .padding(.horizontal, 40)
                .opacity(opening ? 1 : 0)
            ProgressView().controlSize(.small)
                .opacity(opening ? 0.7 : 0)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pageBackground.ignoresSafeArea())
        .onAppear { withAnimation(.smooth(duration: 0.45)) { opening = true } }
        .transition(.opacity)
    }

    /// The page's own colour while it is coming up.
    private var pageBackground: SwiftUI.Color {
        let hex = model.activeSettings.theme.background
        // ReadiumShared.Color shares the name — the background is for SwiftUI here
        return SwiftUI.Color(red: Double((hex >> 16) & 0xFF) / 255,
                             green: Double((hex >> 8) & 0xFF) / 255,
                             blue: Double(hex & 0xFF) / 255)
    }

    /// Back, the title, and the page's tools — floating on glass over the page.
    private var header: some View {
        PTGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                PTIconButton(systemImage: "chevron.left", label: "Back to library") { onBack() }

                VStack(spacing: 0) {
                    Text(model.book.title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                    if let chapter = secondLine {
                        Text(chapter)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .ptGlassCapsule()
                .accessibilityElement(children: .combine)

                HStack(spacing: 0) {
                    if model.book.ext == "pdf" || hasOriginalPDF {
                        versionButton
                    }
                    toolButton(
                        model.isCurrentLocationBookmarked ? "bookmark.fill" : "bookmark",
                        label: model.isCurrentLocationBookmarked ? "Remove bookmark" : "Add bookmark"
                    ) { model.toggleBookmark(); model.revealChrome() }
                    // held, it names the page's bookmark: its note and its colour
                    .contextMenu {
                        Button {
                            model.holdChrome()
                            namingBookmark = model.bookmarkHereForEditing()
                        } label: {
                            Label(model.bookmarkHere?.note == nil ? "Add a Note…" : "Edit Note…", systemImage: "text.bubble")
                        }
                    }
                    .accessibilityAction(named: "Note and Colour") { namingBookmark = model.bookmarkHereForEditing() }
                    toolButton("list.bullet", label: "Contents, bookmarks and highlights") { model.holdChrome(); showContents = true }
                    moreMenu
                }
                .padding(.horizontal, 4)
                .ptGlassCapsule()
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
        }
    }

    /// Text settings, how far along you are, and read aloud.
    private var footer: some View {
        PTGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                PTIconButton(systemImage: "textformat.size", label: "Reading settings") { model.holdChrome(); showSettings = true }
                    // press and hold skips to the light controls
                    .contextMenu {
                        Button { showLight = true } label: {
                            Label("Night Light…", systemImage: "sun.max")
                        }
                    }
                    .accessibilityAction(named: "Night Light") { showLight = true }

                HStack(spacing: 10) {
                    progressLabel
                    // a page either side, and a thumb a finger can hold: the slider's was smaller than a finger wants
                    ReaderScrubber(
                        progression: Binding(get: { shownProgress }, set: { scrubbing = $0 }),
                        chapters: model.chapterTicks,
                        // where the thumb is: the book's own page for a book that gives its print pages, and the
                        // section it falls in otherwise — the tooltip and VoiceOver both read it
                        mark: { model.pageLabel(at: $0) ?? model.chapterMark(at: $0) },
                        onChange: { value, editing in
                            dragging = editing
                            scrubTask?.cancel()
                            if editing { model.holdChrome() } else { model.revealChrome() }
                            guard !editing else { return }
                            model.go(toProgression: value)
                            // if the page never reports back, let go anyway — unless a newer drag has begun
                            scrubTask = Task {
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                if !Task.isCancelled, !dragging { scrubbing = nil }
                            }
                        },
                        onStep: { forward in
                            Task {
                                await model.turnPage(forward: forward)
                                model.revealChrome()
                            }
                        },
                        // a dot tapped, or an arrow held: straight to the beginning of that section
                        onChapter: { value in go(toSection: value) })
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .ptGlassCapsule()
                .overlay(alignment: .top) {
                    // where the dragged thumb would land — floats over the page like a tooltip
                    if scrubbing != nil,
                       let mark = model.pageLabel(at: shownProgress) ?? model.chapterMark(at: shownProgress) {
                        Text(mark)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .ptGlassCapsule()
                            .offset(y: -30)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }

                if model.canReadAloud {
                    PTIconButton(
                        systemImage: model.readAloud != nil ? "speaker.wave.2.fill" : "speaker.wave.2",
                        label: model.readAloud != nil ? "Stop reading aloud" : "Start reading aloud"
                    ) { model.toggleReadAloud(); model.revealChrome() }
                    // the button says what a tap does now, and that the voice is going
                    .accessibilityAddTraits(model.readAloud != nil ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
    }

    /// Under the title: the chapter and how far into it — unless that is only
    /// the title again — or else the author.
    private var secondLine: String? {
        let author = model.book.author.isEmpty ? nil : model.book.author
        if let chapter = model.chapterTitle, !chapter.isEmpty,
           chapter.caseInsensitiveCompare(model.book.title) != .orderedSame {
            guard let progress = model.chapterProgress else { return chapter }
            return "\(chapter) · \(Int((progress.fraction * 100).rounded()))%"
        }
        // an untitled section still says where in the book the page sits
        guard let progress = model.chapterProgress else { return author }
        return "Section \(progress.index)/\(progress.count) · \(Int((progress.fraction * 100).rounded()))%"
    }

    /// Where the reader is: "page 214 of 452" for a book that gives its print pages — a tap takes a number and goes
    /// there — and otherwise the percent, a tap swapping it for the time left at this reader's pace.
    @ViewBuilder
    private var progressLabel: some View {
        let page = model.pageLabel(at: shownProgress)
        let percent = "\(Int((shownProgress * 100).rounded()))%"
        let available = page == nil ? model.timeLeftText(at: shownProgress) : nil
        let left = showsTimeLeft ? available : nil
        let text = page ?? left ?? percent
        let label = Text(text)
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .layoutPriority(1)
            .frame(minWidth: 36, minHeight: 44, alignment: .leading)
            .ptNumberRoll(on: text)
        if page != nil {
            Button {
                showPage = true
                model.holdChrome()
            } label: {
                label.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(page ?? percent)
            .accessibilityHint("Takes a page number and goes there")
        } else if available != nil {
            Button { showsTimeLeft.toggle(); model.revealChrome() } label: { label.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(left ?? "\(percent) through the book")
                .accessibilityHint("Switches between percent and time left")
                .contextMenu {
                    Button { showGoTo = true } label: {
                        Label("Go to Percentage…", systemImage: "arrow.right.to.line")
                    }
                }
                .accessibilityAction(named: "Go to percentage") { showGoTo = true }
        } else {
            label
                .accessibilityLabel("\(percent) through the book")
                .contextMenu {
                    Button { showGoTo = true } label: {
                        Label("Go to Percentage…", systemImage: "arrow.right.to.line")
                    }
                }
                .accessibilityAction(named: "Go to percentage") { showGoTo = true }
        }
    }

    private var shownProgress: Double {
        min(max(scrubbing ?? model.book.progression ?? 0, 0), 1)
    }

    /// The reading timer, counting down over the page (`ReadingTimer`): the time left, and a tap takes the timer
    /// back, with its notification (`ReaderModel.cancelTimer`).
    private func timerChip(_ timer: ReadingTimer.State) -> some View {
        Button { model.cancelTimer() } label: {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
                Text(timerInterval: timer.startedAt ... timer.endsAt, countsDown: true)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(minWidth: 44)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .ptGlassCapsule(interactive: true)
        .accessibilityLabel("Reading timer")
        .accessibilityHint("Cancels the timer")
    }

    /// "Back to 45%" — after a jump, one tap returns to where the reader was.
    private func backChip(_ label: String) -> some View {
        HStack(spacing: 0) {
            Button { model.goBack(); model.revealChrome() } label: {
                Label("Back to \(label)", systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .padding(.leading, 16)
                    .padding(.trailing, 10)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { model.dismissBack(); model.revealChrome() } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(minWidth: 38, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(.primary)
        .ptGlassCapsule(interactive: true)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// The start of a section — a dot tapped, or an arrow held — with the thumb left on it until the page catches up.
    private func go(toSection value: Double) {
        scrubbing = value
        dragging = false
        model.go(toProgression: value)
        model.revealChrome()
        // if the page never reports back, let go anyway — unless a newer drag has begun
        scrubTask?.cancel()
        scrubTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled, !dragging { scrubbing = nil }
        }
    }

    /// "‹ 3 of 12 ›" — step through the matches of the last search without reopening it.
    private func searchStepper(index: Int, count: Int) -> some View {
        HStack(spacing: 0) {
            Button { model.stepSearchHit(-1); model.revealChrome() } label: {
                Image(systemName: "chevron.up").frame(minWidth: 44, minHeight: 40).contentShape(Rectangle())
            }
            .accessibilityLabel("Previous match")
            Text("\(index + 1) of \(count)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.8)
            Button { model.stepSearchHit(1); model.revealChrome() } label: {
                Image(systemName: "chevron.down").frame(minWidth: 44, minHeight: 40).contentShape(Rectangle())
            }
            .accessibilityLabel("Next match")
            Button { model.endSearchStepping(); model.revealChrome() } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).frame(minWidth: 38, minHeight: 40).contentShape(Rectangle())
            }
            .accessibilityLabel("Done with search")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .ptGlassCapsule(interactive: true)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// A text version whose PDF is still in the library and on this iPhone — removed, there is nothing to switch to.
    private var hasOriginalPDF: Bool {
        guard let original = model.book.textVersionOf else { return false }
        return library.books.contains { $0.id == original } && !library.missing.contains(original)
            && !library.inCloud.contains(original)
    }

    /// A PDF's text version (made the first time), or a text version's PDF — opened at the same place.
    @ViewBuilder
    private var versionButton: some View {
        let toText = model.book.ext == "pdf"
        if switchingVersion {
            ProgressView().frame(width: 42, height: 44)
                // the switch failed (a scanned PDF, the original gone): the button is back at once, not in 20 s
                .onReceive(library.$lastError.dropFirst()) { error in
                    if error != nil { switchingVersion = false }
                }
        } else {
            toolButton(toText ? "doc.plaintext" : "doc.richtext",
                       label: toText ? "Switch to the text version" : "Switch to the original PDF") {
                let place = model.versionPlace
                model.flushSave()
                switchingVersion = true
                IntentRouter.shared.request = .switchVersion(
                    from: model.book.id, page: place.page,
                    chapter: place.chapter?.index, progression: place.chapter?.progression)
                // the reader is replaced when the other book opens; a PDF with no text says so, and the button is back
                Task {
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                    switchingVersion = false
                }
            }
        }
    }

    /// What the page can do besides: turn itself, and what comes later.
    private var moreMenu: some View {
        Menu {
            if let audio = model.companion {
                Button { listen(to: audio) } label: {
                    Label("Listen from Here", systemImage: "headphones")
                }
            }
            // a place in the book, asked for by name: reachable from here, not only by a press on the percent
            Button { model.holdChrome(); showGoTo = true } label: {
                Label("Go to Percentage…", systemImage: "arrow.right.to.line")
            }
            if StoryAI.isAvailable {
                Button { model.holdChrome(); showStory = true } label: {
                    Label("The Story So Far", systemImage: "text.book.closed")
                }
            }
            if model.handsFree == nil {
                Button { model.startHandsFree(); model.revealChrome() } label: {
                    Label("Turn Pages for Me", systemImage: "hand.raised.slash")
                }
            } else {
                Button { model.stopHandsFree(); model.revealChrome() } label: {
                    Label("Stop Turning Pages", systemImage: "hand.raised")
                }
            }
            Divider()
            // the reading timer: a countdown over the page that says when the time is up (`ReadingTimer`)
            Menu {
                ForEach(ReadingTimer.choices, id: \.self) { minutes in
                    Button { model.startTimer(minutes: minutes); model.revealChrome() } label: {
                        Text(ReadingTimer.label(minutes: minutes))
                    }
                }
            } label: {
                Label("Reading Timer", systemImage: "timer")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 42, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityLabel("More")
        .simultaneousGesture(TapGesture().onEnded { _ in model.holdChrome() })
    }

    /// Over to the audiobook of this book, at the same place: the page's chapter by name, or the same share.
    private func listen(to audio: Book) {
        model.stopHandsFree()
        if model.readAloud != nil { model.stopReadAloud() }
        AudioStartAt.request(model.companionPlace, for: audio.id)
        model.flushSave()
        library.flushSaves()
        router.open(audio, library: library)
    }

    /// Where a bookmark is, said in the sheet that names it: the bookmark's chapter, or its passage, and how far it
    /// is through the book.
    private func namingPlace(_ bookmark: Bookmark) -> String {
        guard let p = bookmark.progression, p > 0 else { return bookmark.title }
        return "\(bookmark.title) · \(Int((min(max(p, 0), 1) * 100).rounded()))%"
    }

    private func toolButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 42, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
    }

    /// The Contents sheet's tab: chapters unless there are none to show.
    private var contentsTabNow: ContentsTab {
        let available = ContentsTab.allCases.filter { contentsHas($0) }
        return available.contains(contentsTab) ? contentsTab : (available.first ?? .chapters)
    }

    private func contentsHas(_ tab: ContentsTab) -> Bool {
        switch tab {
        case .chapters: return !model.toc.isEmpty
        // always offered — its "Bookmark this page" is how the first one gets made
        case .bookmarks: return true
        case .highlights: return !model.book.highlights.isEmpty
        // searching the book is finding a place in it: here, not a button of its own on the page
        case .search: return model.isSearchable
        }
    }

    /// Chapters | Bookmarks | Highlights — only the ones with something in them, and only when there is a choice.
    @ViewBuilder
    private var contentsPicker: some View {
        let available = ContentsTab.allCases.filter { contentsHas($0) }
        if available.count > 1 {
            Picker("Show", selection: Binding(get: { contentsTabNow }, set: { contentsTab = $0 })) {
                ForEach(available) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var contentsSheet: some View {
        let tab = contentsTabNow
        return NavigationStack {
            Group {
                // the Bookmarks tab is always there — "Bookmark this page" works
                // even when a book ships no table of contents
                ScrollViewReader { proxy in
                    VStack(spacing: 0) {
                    contentsPicker
                    // a row swiped away in here stays undoable while the sheet is up
                    ReaderUndoNote(model: model)
                    if tab == .search {
                        SearchResultsView(model: model) { showContents = false }
                    } else {
                    PTList {
                        if tab == .highlights {
                            // the heading is a row, not a pinned section header: pinned over a list with no background of
                            // its own (the paper behind it) the rows scrolled up under its lettering
                            Section {
                                highlightsHeader
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.ptMuted)
                                    .listRowSeparator(.hidden)
                                ForEach(model.book.highlights.sorted { ($0.progression ?? 0) < ($1.progression ?? 0) }) { hl in
                                    highlightRow(hl)
                                }
                            }
                        }
                        if tab == .bookmarks {
                            // no heading: the tab above says it, and a pinned one is drawn over the rows (see highlights)
                            Section {
                                Button {
                                    model.toggleBookmark()
                                } label: {
                                    Label(model.isCurrentLocationBookmarked ? "This page is bookmarked" : "Bookmark this page",
                                          systemImage: model.isCurrentLocationBookmarked ? "bookmark.fill" : "bookmark")
                                }
                                .disabled(model.isCurrentLocationBookmarked)
                                ForEach(model.book.bookmarks.sorted { ($0.progression ?? 0) < ($1.progression ?? 0) }) { bm in
                                    Button {
                                        showContents = false
                                        model.goToBookmark(bm)
                                    } label: {
                                        Label {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(bm.title).lineLimit(1)
                                                if let note = bm.note, !note.isEmpty {
                                                    Text(note)
                                                        .font(.caption)
                                                        .foregroundStyle(Color.ptMuted)
                                                        .lineLimit(2)
                                                }
                                                if let p = bm.progression {
                                                    Text("\(Int((p * 100).rounded()))% through")
                                                        .font(.caption)
                                                        .foregroundStyle(Color.ptMuted)
                                                }
                                            }
                                        } icon: {
                                            Image(systemName: "bookmark.fill")
                                                .foregroundStyle(BookmarkNote.colour(bm).color)
                                        }
                                        .foregroundStyle(.primary)
                                    }
                                    // a bookmark's note and colour, without leaving the list: the sheet opens when
                                    // this one has gone (`editAfterContents`'s way — two at once are refused)
                                    .contextMenu {
                                        Button {
                                            nameBookmark(bm)
                                        } label: {
                                            Label(BookmarkNote.label(bm.note), systemImage: "text.bubble")
                                        }
                                        colourMenu(bm)
                                    }
                                    .swipeActions {
                                        Button { nameBookmark(bm) } label: {
                                            Label(BookmarkNote.label(bm.note), systemImage: "text.bubble")
                                        }
                                        .tint(.ptDenim)
                                        Button(role: .destructive) { model.removeBookmark(bm) } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                        if tab == .chapters {
                            Section {
                                OutlineRows(links: model.toc, depth: 0, current: model.currentChapterID) { link in
                                    showContents = false
                                    model.go(to: link)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    // open at the chapter the reader is in
                    .onAppear {
                        guard let current = model.currentChapterID else { return }
                        DispatchQueue.main.async { proxy.scrollTo("toc-" + current, anchor: .center) }
                    }
                    // and again when the reader comes back to the Chapters tab
                    .onChange(of: contentsTabNow) { _, now in
                        guard now == .chapters, let current = model.currentChapterID else { return }
                        DispatchQueue.main.async { proxy.scrollTo("toc-" + current, anchor: .center) }
                    }
                    }
                    }
                }
            }
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showContents = false }
                }
            }
            .sheet(item: $exportFile) { item in
                ShareSheet(items: [item.url])
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .preferredColorScheme(scheme)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// Name a bookmark from the Contents list: the sheet opens once the list has gone.
    private func nameBookmark(_ bm: Bookmark) {
        bookmarkAfterContents = bm
        showContents = false
    }

    /// Recolour a bookmark from its row, without the sheet: the standard yellow is kept as no colour (`BookmarkNote`).
    private func colourMenu(_ bm: Bookmark) -> some View {
        Menu {
            let current = BookmarkNote.colour(bm)
            ForEach(HighlightColor.allCases) { choice in
                Button {
                    model.setBookmarkNote(bm.id, note: bm.note, color: choice)
                } label: {
                    Label(choice.label, systemImage: current == choice ? "checkmark.circle.fill" : "circle.fill")
                }
            }
        } label: {
            Label("Change Colour", systemImage: "paintpalette")
        }
    }

    private func highlightRow(_ hl: Highlight) -> some View {
        Button {
            showContents = false
            model.goToHighlight(hl)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hl.text.isEmpty ? "Highlight" : hl.text)
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    if let note = hl.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(Color.ptMuted)
                            .lineLimit(2)
                    }
                }
            } icon: {
                Image(systemName: (hl.note ?? "").isEmpty ? "highlighter" : "note.text")
                    .foregroundStyle(HighlightColor(saved: hl.color).color)
            }
        }
        .swipeActions(allowsFullSwipe: false) {
            Button(role: .destructive) { model.removeHighlight(hl) } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                // the editor is a sheet too: it opens when this one has gone
                editAfterContents = hl
                showContents = false
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(.ptAccent)
        }
    }

    /// "Highlights" with a share / copy menu for the whole list as Markdown.
    private var highlightsHeader: some View {
        HStack {
            Text("Highlights")
            Spacer()
            Menu {
                Button {
                    if let url = model.highlightsFile() { exportFile = ShareItem(url: url) }
                } label: {
                    Label("Share as Markdown…", systemImage: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = model.highlightsMarkdown()
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label("Copy as Text", systemImage: "doc.on.doc")
                }
            } label: {
                Image(systemName: copied ? "checkmark" : "square.and.arrow.up")
                    .font(.subheadline)
            }
            .accessibilityLabel("Export highlights")
        }
    }

    /// Who reads aloud — reachable from the read-aloud bar, so a voice can be tried mid-page.
    /// The read-aloud bar's settings: speed, voice, dimming, highlighting, pronunciations (`ReadAloudSheetContent`).
    private var voiceSheet: some View {
        NavigationStack {
            ReadAloudSheetContent(settings: $model.settings)
                .navigationTitle("Read Aloud")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showVoices = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var settingsSheet: some View {
        NavigationStack {
            ReaderSettingsView(
                settings: $model.settings,
                adjustsType: model.adjustsType,
                usesOwnLook: model.usesOwnLook,
                onKeepLook: { model.keepLookForThisBook() },
                onResetLook: { model.resetLook() })
                .navigationTitle("Reading")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showSettings = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// The reader's Undo note: a highlight or a bookmark just taken away, offering Undo for a few seconds — the same glass
/// note a removed sitting gets at the top of the shell (`UndoNote`). It is drawn at the top of the page and inside the
/// Contents sheet, since a row can be swiped away there while the sheet is up; the removal is announced once by
/// `ReaderModel`, and the first note's timer to run out lets the deletion stand.
private struct ReaderUndoNote: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        Group {
            if let removal = model.undoable {
                UndoNote(symbol: removal.symbol, line: removal.line) { model.undoRemoval() }
                    .id(removal.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: removal.id) {
                        guard (try? await Task.sleep(for: .seconds(8))) != nil else { return }
                        if model.undoable?.id == removal.id { model.finishRemoval() }
                    }
            }
        }
        .ptAnimation(.smooth(duration: 0.3), value: model.undoable?.id)
    }
}

/// Hosts a Readium navigator (EPUB or PDF) inside SwiftUI.
private struct NavigatorRepresentable: UIViewControllerRepresentable {
    let controller: UIViewController

    func makeUIViewController(context: Context) -> UIViewController { controller }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

private struct OutlineRows: View {
    let links: [ReadiumShared.Link]
    let depth: Int
    /// Where this level starts in the outline ("" at the top), and the position of the entry the reader is in.
    var path = ""
    var current: String?
    let onSelect: (ReadiumShared.Link) -> Void

    var body: some View {
        ForEach(Array(links.enumerated()), id: \.offset) { i, link in
            let id = path.isEmpty ? "\(i)" : "\(path).\(i)"
            let here = id == current
            Button { onSelect(link) } label: {
                HStack {
                    Text(link.title.flatMap { $0.isEmpty ? nil : $0 } ?? (depth == 0 ? "Section \(i + 1)" : "Untitled"))
                        .padding(.leading, CGFloat(depth * 16))
                        .foregroundStyle(here ? Color.ptAccent : Color.primary)
                        .fontWeight(here ? .semibold : .regular)
                    if here {
                        Spacer(minLength: 8)
                        Image(systemName: "location.fill").font(.caption).foregroundStyle(Color.ptAccent)
                    }
                }
            }
            .id("toc-" + id)
            .accessibilityAddTraits(here ? .isSelected : [])
            OutlineRows(links: link.children, depth: depth + 1, path: id, current: current, onSelect: onSelect)
        }
    }
}

/// "Back to Narration": read-aloud in a scrolling book stops following when the page is scrolled away from the line
/// being said; one tap brings the page back and following on.
private struct NarrationReturnChip: View {
    @ObservedObject var readAloud: ReadAloud

    var body: some View {
        ZStack {
            if readAloud.isActive, readAloud.followHeld {
                Button { readAloud.resumeFollowing() } label: {
                    Label("Back to Narration", systemImage: "text.line.first.and.arrowtriangle.forward")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 40)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .ptGlassCapsule()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ptAnimation(.smooth(duration: 0.25), value: readAloud.isActive && readAloud.followHeld)
    }
}

private struct ReadAloudBar: View {
    @ObservedObject var readAloud: ReadAloud
    let rate: Double
    /// The speeds the menu offers, in order.
    let rates: [Double]
    let onInteraction: () -> Void
    let onRate: (Double) -> Void
    let onVoice: () -> Void
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            bookProgress
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    transportControls
                    rateButton
                    barButton("person.wave.2", label: "Voice and highlighting", action: onVoice)
                    sleepMenu
                    barButton("xmark", label: "Stop reading aloud", action: onStop)
                }
                HStack(spacing: 2) {
                    transportControls
                    rateButton
                    Menu {
                        Button("Voice and Highlighting", systemImage: "person.wave.2", action: onVoice)
                        Divider()
                        sleepChoices
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(minWidth: 40, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("More read-aloud controls")
                    .simultaneousGesture(TapGesture().onEnded { _ in onInteraction() })
                    barButton("xmark", label: "Stop reading aloud", action: onStop)
                }
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .ptGlassCapsule()
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    /// The whole book, which the footer's scrubber used to show before the voice took its place: how far through
    /// it the reading has got, and — once the voice has played enough to judge — how much of it is left.
    private var bookProgress: some View {
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let filled = NarrationProgress.fraction(readAloud.progression)
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.10))
                    Capsule()
                        .fill(Color.ptAccent)
                        .frame(width: filled > 0 ? max(proxy.size.width * filled, 3) : 0)
                        // a place that changes settles into the new one rather than snapping to it
                        .ptAnimation(.spring(duration: 0.7, bounce: 0.05), value: readAloud.progression)
                }
            }
            .frame(height: 3)
            HStack(spacing: 6) {
                Text(NarrationProgress.percent(readAloud.progression))
                Spacer(minLength: 8)
                if let left = readAloud.estimatedRemaining, left >= 60 {
                    Text(ReadingPace.label(minutesLeft: left / 60))
                }
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.top, 7)
        .padding(.bottom, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Through the book")
        .accessibilityValue(NarrationProgress.line(progression: readAloud.progression,
                                                    secondsLeft: readAloud.estimatedRemaining))
    }

    private var transportControls: some View {
        Group {
            barButton("backward.fill", label: "Previous sentence") { readAloud.previous() }
            barButton(readAloud.isPlaying ? "pause.fill" : "play.fill", label: readAloud.isPlaying ? "Pause" : "Play", large: true) {
                readAloud.playPause()
            }
            barButton("forward.fill", label: "Next sentence") { readAloud.next() }
        }
    }

    /// The speed, picked from a list rather than stepped through one tap at a time — the one being spoken at is ticked.
    /// (It used to cycle: four taps to reach 1.5×, and no way back to 1× but by going all the way round.)
    private var rateButton: some View {
        Menu {
            ForEach(rates, id: \.self) { step in
                Button { onRate(step) } label: {
                    if abs(step - rate) < 0.01 {
                        Label(SpeechRateMap.label(step), systemImage: "checkmark")
                    } else {
                        Text(SpeechRateMap.label(step))
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(SpeechRateMap.label(rate))
                    .ptNumberRoll(on: rate)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium).monospacedDigit())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Speaking speed")
        .accessibilityValue(SpeechRateMap.label(rate))
        .simultaneousGesture(TapGesture().onEnded { _ in onInteraction() })
    }

    private var sleepMenu: some View {
        Menu {
            sleepChoices
        } label: {
            Group {
                if let left = readAloud.sleepRemaining {
                    // ceil — "5:00 left" shows 5m until it drops under 4:00
                    Text("\(Int(left / 60) + 1)m").font(.subheadline.monospacedDigit())
                } else {
                    Image(systemName: readAloud.sleepAtChapterEnd ? "moon.fill" : "moon")
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Sleep timer")
        .accessibilityValue(readAloud.sleepRemaining.map { "\(Int($0 / 60) + 1) minutes left" }
            ?? (readAloud.sleepAtChapterEnd ? "At the end of the chapter" : "Off"))
        .simultaneousGesture(TapGesture().onEnded { _ in onInteraction() })
    }

    /// The timer that is set is ticked, so a reader can see what will stop the voice — not only how long is left.
    @ViewBuilder
    private var sleepChoices: some View {
        if let left = readAloud.estimatedRemaining {
            Text("\(ReadingPace.label(minutesLeft: left / 60)) in the book")
        }
        Button {
            onInteraction()
            readAloud.setSleepTimer(minutes: nil)
        } label: {
            if readAloud.sleepRemaining == nil, !readAloud.sleepAtChapterEnd {
                Label("Sleep timer off", systemImage: "checkmark")
            } else {
                Text("Sleep timer off")
            }
        }
        ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { minutes in
            Button {
                onInteraction()
                readAloud.setSleepTimer(minutes: minutes)
            } label: {
                if let left = readAloud.sleepRemaining, Int(left / 60) + 1 == minutes {
                    Label("Sleep in \(minutes) minutes", systemImage: "checkmark")
                } else {
                    Text("Sleep in \(minutes) minutes")
                }
            }
        }
        Button {
            onInteraction()
            readAloud.setSleepTimer(atChapterEnd: true)
        } label: {
            if readAloud.sleepAtChapterEnd {
                Label("Sleep at end of chapter", systemImage: "checkmark")
            } else {
                Text("Sleep at end of chapter")
            }
        }
    }

    private func barButton(_ symbol: String, label: String, large: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            onInteraction()
            action()
        } label: {
            Image(systemName: symbol)
                .font(large ? .title2 : .body)
                .ptSymbolSwap(on: symbol)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct SearchResultsView: View {
    @ObservedObject var model: ReaderModel
    let onPick: () -> Void
    @State private var query: String
    @State private var debounceTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    init(model: ReaderModel, onPick: @escaping () -> Void) {
        self.model = model
        self.onPick = onPick
        // reopening the sheet picks up where it was: the same query and its matches
        _query = State(initialValue: model.searchedQuery)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.ptMuted)
                TextField("Search this book", text: $query)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .onSubmit { model.search(query) }
                if model.searchInFlight { ProgressView() }
                if !query.isEmpty {
                    Button { query = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.ptMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(10)
            .background(Color.ptRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding([.horizontal, .top])

            if !model.searchResults.isEmpty {
                Text(model.searchResults.count >= 200 ? "200+ matches" : "\(model.searchResults.count) \(model.searchResults.count == 1 ? "match" : "matches")")
                    .font(.caption).foregroundStyle(Color.ptMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal).padding(.top, 8)
            }
            List(Array(model.searchResults.enumerated()), id: \.offset) { i, locator in
                Button {
                    onPick()
                    model.goToSearchHit(locator)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        // a PDF hit has no chapter title but does have its page
                        Text(locator.title ?? locator.locations.position.map { "Page \($0)" } ?? "Match \(i + 1)")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        if let highlight = locator.text.highlight, !highlight.isEmpty {
                (Text("…\((locator.text.before ?? "").trimmingCharacters(in: .whitespaces)) ")
                                + Text(highlight).bold().foregroundColor(.primary)
                                + Text(" \((locator.text.after ?? "").trimmingCharacters(in: .whitespaces))…"))
                                .font(.caption)
                                .foregroundStyle(Color.ptMuted)
                                .lineLimit(2)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            .listStyle(.plain)
            .overlay {
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                if model.searchFailed {
                    Text("This book can’t be searched.")
                        .foregroundStyle(Color.ptMuted)
                } else if !model.searchInFlight, model.searchResults.isEmpty, !trimmed.isEmpty,
                          model.searchedQuery == trimmed {
                    Text("No matches")
                        .foregroundStyle(Color.ptMuted)
                }
            }
        }
        // the keyboard is up and waiting when the sheet is
        .onAppear {
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of: query) { _, q in
            debounceTask?.cancel()
            // cleared: the old results go now, not after the pause
            if q.trimmingCharacters(in: .whitespaces).isEmpty { model.search(""); return }
            debounceTask = Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                model.search(q)
            }
        }
    }
}

/// The sections of the Contents sheet.
enum ContentsTab: String, CaseIterable, Identifiable {
    case chapters, bookmarks, highlights, search
    var id: String { rawValue }
    var label: String {
        switch self {
        case .chapters: return "Chapters"
        case .bookmarks: return "Bookmarks"
        case .highlights: return "Highlights"
        case .search: return "Search"
        }
    }
}
