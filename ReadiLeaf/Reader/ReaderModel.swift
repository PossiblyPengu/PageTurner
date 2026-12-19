import Combine
import Foundation
import ReadiumNavigator
import ReadiumShared
import SwiftUI
import WebKit

/// A footnote or endnote the reader tapped — shown in a sheet instead of jumping to it.
struct Footnote: Identifiable {
    let id = UUID()
    let text: String
    /// What it was called where it was cited: "3", "†".
    let label: String?
    let link: ReadiumShared.Link
}

@MainActor
final class ReaderModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case ready
        case failed(String)
    }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var book: Book
    @Published private(set) var showChrome = true
    @Published var settings: ReaderSettings
    /// Whether this book keeps a look of its own (`BookLooks`): what is changed in the Reading sheet is saved with the
    /// book rather than for every book, and the book opens in it again next time.
    @Published private(set) var usesOwnLook = false
    @Published var toc: [ReadiumShared.Link] = []
    /// The pending save is the voice's slow one (`scheduleSaveForVoice`).
    private var savesForVoice = false
    @Published var canReadAloud = false
    @Published var isSearchable = false
    @Published private(set) var readAloud: ReadAloud? {
        didSet {
            guard readAloud !== oldValue else { return }
            playingSink = readAloud?.$isPlaying
                .sink { [weak self] playing in
                    guard let self else { return }
                    let was = self.readAloudPlaying
                    self.readAloudPlaying = playing
                    guard was, !playing else { return }
                    // paused or ended: the place the voice got to is written now, not at its next slow save
                    if self.savesForVoice { self.scheduleSave() }
                    // and BookMaster is told it now — a pause from the lock screen or the headphones ends no sitting,
                    // so nothing else would send it until the book is next opened (the 15-minute send is only a net)
                    self.pushProgress(every: 0)
                }
            if readAloud == nil {
                readAloudPlaying = false
                // the voice has ended: bring the page to where it stopped. A page still
                // behind — one that could not be driven while the screen was locked —
                // agrees before the next place it reports can take the save
                // — done in front: a chapter loaded into a web view in the background is often never painted,
                // so a voice that ended with the phone locked (the sleep timer, the book's end) leaves it for the wake
                if let ahead = narrationAhead {
                    if UIApplication.shared.applicationState == .active {
                        catchUp(to: ahead)
                    } else {
                        catchUpOnWake = ahead
                        // nothing in front will save it: a voice that ended behind a locked screen writes its place now
                        saveTask?.cancel()
                        saveTask = nil
                        writeReading()
                        library.flushSaves()
                    }
                }
            }
        }
    }
    /// Whether the voice is going right now — republished here so a view needn't subscribe inside.
    @Published private(set) var readAloudPlaying = false
    private var playingSink: AnyCancellable?
    @Published var notice: String?
    @Published private(set) var isCurrentLocationBookmarked = false
    /// The chapter the reader is in, for the title chip. Nil for comics and PDFs without an outline.
    @Published private(set) var chapterTitle: String?
    /// Where each contents entry starts, 0…1 — the scrubber's ticks. Empty until located.
    @Published private(set) var chapterTicks: [Double] = []
    /// The top-level contents entries and where each begins (0…1) — what the scrubber's caption
    /// names while it is dragged. Empty when the outline was too big to locate every entry.
    @Published private(set) var chapterMarks: [ChapterMark] = []
    /// Where each print page begins, 0…1, the first page first (`PageNumbers`) — the footer's page, and where a page
    /// number turns to. Empty until the page list is read once, and for a book that gives no pages.
    @Published private(set) var pageTicks: [Double] = []
    /// The contents entry the reader is in, to mark it and scroll to it in the Contents sheet.
    @Published private(set) var currentChapterID: String?
    @Published private(set) var searchInFlight = false
    @Published private(set) var searchResults: [Locator] = []
    /// The query the current results answer — "No matches" is only true once a search for what is typed has finished.
    @Published private(set) var searchedQuery = ""
    /// The last search could not run at all (as opposed to finding nothing).
    @Published private(set) var searchFailed = false
    /// Which match the reader is on, so the next/previous arrows know where to step from.
    @Published private(set) var searchHitIndex: Int?
    /// Whether font, spacing and margins mean anything for this book (a PDF's pages are fixed).
    @Published private(set) var adjustsType = true
    /// Where a "Back" button would return to after a jump.
    @Published private(set) var history = JumpHistory()
    @Published var footnote: Footnote?
    /// The highlight whose colour and note are being edited.
    @Published var editingHighlight: Highlight?
    /// The word being taught to the voice ("Pronounce" in the selection menu).
    @Published var pronouncing: Pronunciation?
    /// The name asked about ("Who's This?" in the selection menu).
    @Published var askingWho: WhoQuestion?
    struct WhoQuestion: Identifiable, Equatable {
        let name: String
        var id: String { name }
    }

    private let library: LibraryStore
    private var publication: Publication?
    private var navigator: (any VisualNavigator)?
    private(set) var navigatorController: UIViewController?
    private var directionalAdapter: DirectionalNavigationAdapter?
    /// Whether the page in front has been told the bionic switch's current state.
    private var bionicApplied = false
    /// The reader's own font families the open book's navigator was built with, and those a page has been given by
    /// script since — a font added while the book is open is not in the navigator's own declarations.
    private var declaredFonts: Set<String> = []
    /// Each such family's `@font-face` script. Every chapter's web view is its own: one built after the font came in
    /// gets these at load (`setupUserScripts`), and one already loaded gets them when it comes into view.
    private var injectedFonts: [String: String] = [:]
    /// Whether it is after dark right now — kept fresh by `refreshNight`, so a theme that follows the
    /// clock changes while the book is open.
    @Published private(set) var nightNow = ReaderSettings.isNight(Date())

    /// The settings as the page shows them: the reader's choices, with the evening theme applied.
    var activeSettings: ReaderSettings { settings.resolved(night: nightNow) }

    func refreshNight() {
        let night = ReaderSettings.isNight(Date())
        guard night != nightNow else { return }
        nightNow = night
        if settings.autoNight { applySettings() }
    }

    /// Night Light's schedule, looked at while the reader is open: inside its window the page takes the warmth and
    /// the dimming, and outside it the light is given back — unless the schedule is off, or the reader turned the
    /// light by hand that day (the schedule stands aside for the rest of it). Following the sun, today's sunset
    /// and sunrise at the phone's own place are the window, asked for once a day (`SunWatch`), and the times set
    /// stand on a day without them. A book with a look of its own keeps its own schedule.
    func refreshNightLight() {
        let now = Date()
        let schedule = settings.nightLightSchedule
        // following the sun looks at today's sun: its sunset and sunrise, or the times set when the day has none
        if schedule == .sun { SunWatch.shared.look() }
        guard let lit = NightLight.scheduleNow(schedule, from: settings.nightLightFrom, to: settings.nightLightTo,
                                              sun: SunWatch.shared.sun, pausedDay: settings.nightLightPausedDay,
                                              today: NightLight.day(now), minute: NightLight.minute(now)) else { return }
        guard lit != settings.nightLight else { return }
        var next = settings
        next.setScheduledNightLight(lit)
        settings = next
    }
    private var inputTokens: Set<InputObservableToken> = []
    /// Every page turn used to re-encode and rewrite the whole catalogue
    /// JSON — a disk write per page. Coalesced here and flushed on close.
    private var saveTask: Task<Void, Never>?
    private var currentLocator: Locator?
    /// Where read-aloud has carried the book while the reader was away: the page is behind it until the reader is
    /// back and has caught up, so the navigator's own location is not the place to save.
    private var narrationAhead: Locator?
    /// Where and when this sitting began, for the BookMaster session push.
    private var sessionStart: (at: Date, progression: Double)?
    /// The last page turn or return to the book — a book left open on a table stops counting five minutes after it.
    private var lastActivityAt = Date()
    /// How much of the book was actually read this sitting — page turns, not jumps.
    private var reading = ReadingSpan()
    /// What the read-aloud voice read of this sitting: kept apart, so the reader's own pace is not the voice's.
    private var voice = VoiceTally()
    private var searchTask: Task<Void, Never>?
    private var searchGeneration = 0
    /// Where the reader was when this app began a jump, and the location before
    /// the latest one — together they tell a jump's origin however the two
    /// callbacks (jumped / location changed) happen to be ordered.
    private var pendingOrigin: Locator?
    private var previousLocator: Locator?
    /// Set while "Back" is navigating, so returning isn't recorded as a jump.
    private var returning = false
    private var chromeHideTask: Task<Void, Never>?
    nonisolated static let highlightGroup = "user-highlights"
    nonisolated static let searchHitGroup = "search-hit"
    private var searchHitGeneration = 0

    /// The book's record as the library last had it, as far as this reader knows. A save writes only what the
    /// reader changed since (`LibraryStore.saveReading(_:since:)`), and a change made elsewhere is taken in
    /// (`libraryChanged`): a reader holds its copy for hours — a book left open, narration behind a locked
    /// screen — and writing the whole of it back undid Mark as Finished, Start Over, a saved word deleted from
    /// the list, a highlight merged in.
    private var stored: Book
    private var libraryChanges: AnyCancellable?
    /// Following the sun has found today's sunset and sunrise (or found none): the page looks at its light again.
    private var sunChanges: AnyCancellable?
    /// `open()` is under way: the Reading tab starts it again on every return, and two at once built two navigators.
    private var opening = false

    /// The book was not finished when this reader took it (or was started over since): reaching its end here is
    /// finishing it, which `ReaderView` asks about when the reader is left (`finishedHere`).
    private var openedUnfinished: Bool

    /// The end of the story has been read to (`BookEnding.showsEnd`) and the page has not gone back into the book since:
    /// the place is saved as all of it (`shareRead`). The place a page reports is where it *starts*, so the last page
    /// saved 99%, and a reader done with the story stopped short of the acknowledgements after it.
    private var endReached: Bool
    /// Where the story ends when back matter closes the book (`BookEnding.storyEnd`, from the contents).
    private var storyEnd: Double?
    /// What Readium last said is on the page, top to bottom, as shares of the book.
    private var lastViewport: NavigatorViewport?

    /// The book was finished in this reader — it was not when it opened, and the library has it at its end now.
    var finishedHere: Bool {
        openedUnfinished && (library.books.first { $0.id == book.id }?.progression ?? 0) >= 0.995
    }

    init(book: Book, library: LibraryStore) {
        self.book = book
        self.stored = book
        self.library = library
        // a book with a look of its own opens exactly in it; every other book in the shared one
        let own = BookLooks.look(for: book.id)
        var look = own ?? ReaderSettings.load()
        // a font this phone doesn't have — a look restored from a backup made on another (the fonts aren't in it) —
        // reads in the book's own face, not WebKit's fallback under a name nothing declares
        if let family = look.font.customFamily, CustomFonts.shared.font(family: family) == nil {
            look.font = .book
        }
        settings = look
        usesOwnLook = own != nil
        openedUnfinished = (book.progression ?? 0) < 0.995
        endReached = (book.progression ?? 0) >= 0.995
        #if DEBUG
        // CI's Open-in run: a second reader made for the book being read aloud is the voice's controls lost
        NSLog("PTReaderMade %@", book.title)
        #endif
        // after the change has landed (a sink runs inside the library's own write), and read from the library
        // then — a queued value can be older than a save this reader made meanwhile
        libraryChanges = library.$books
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.libraryChanged() }
        sunChanges = NotificationCenter.default.publisher(for: SunWatch.changed)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshNightLight() }
    }

    /// Writes what this reader changed to the library, and takes in whatever changed there meanwhile.
    private func writeReading() {
        library.saveReading(book, since: stored)
        libraryChanged()
    }

    /// The library's record of the book changed: take in what changed there and not here. A place changed there on
    /// purpose (Start Over, Mark as Finished, Want to Read on the shelf, BookMaster's place taken) wins over this
    /// reader's: the voice stops — reading on, it would carry the old place straight back — and a book started
    /// over (or sent to a new place) goes there.
    private func libraryChanged() {
        guard let latest = library.books.first(where: { $0.id == book.id }), latest != stored else { return }
        let base = stored
        stored = latest
        var merged = latest
        let there = (latest.locatorJSON, latest.progression)
        let movedThere = there != (base.locatorJSON, base.progression) && there != (book.locatorJSON, book.progression)
        if !movedThere, (book.locatorJSON, book.progression) != (base.locatorJSON, base.progression) {
            // this reader's own move, not written yet
            merged.locatorJSON = book.locatorJSON
            merged.progression = book.progression
        }
        merged.bookmarks = LibraryStore.merge(book.bookmarks, since: base.bookmarks, onto: latest.bookmarks)
        merged.highlights = LibraryStore.merge(book.highlights, since: base.highlights, onto: latest.highlights)
        merged.words = LibraryStore.merge(book.words, since: base.words, onto: latest.words)
        if book.pages != base.pages { merged.pages = book.pages }
        if book.lastOpenedAt != base.lastOpenedAt { merged.lastOpenedAt = book.lastOpenedAt }
        if book.resumeDismissedAt != base.resumeDismissedAt { merged.resumeDismissedAt = book.resumeDismissedAt }
        let highlightsChanged = merged.highlights != book.highlights
        let bookmarksChanged = merged.bookmarks != book.bookmarks
        if merged != book { book = merged }
        if highlightsChanged { applyHighlights() }
        if bookmarksChanged, let currentLocator { isCurrentLocationBookmarked = bookmark(matching: currentLocator) != nil }
        guard movedThere else { return }
        // started over elsewhere: its end, reached again here, is finishing it again
        if (book.progression ?? 0) < 0.995 { openedUnfinished = true }
        endReached = (book.progression ?? 0) >= 0.995
        narrationAhead = nil
        catchUpOnWake = nil
        if readAloud != nil { stopReadAloud() }
        // a place given only as how far in (Start Over is 0) is found in the book; one with a locator — Mark as
        // Finished leaves it — is where the page already is
        guard book.locatorJSON == nil, let publication else { return }
        let progression = min(max(book.progression ?? 0, 0), 0.999)
        Task { @MainActor [weak self] in
            guard let place = await publication.locate(progression: progression), let self else { return }
            if UIApplication.shared.applicationState == .active {
                self.catchUp(to: place)
            } else {
                self.catchUpOnWake = place
            }
        }
    }

    /// The page taken where the reader's place is now (the voice ended ahead of it, or the place was moved
    /// elsewhere). Once there it no longer trails the voice: the next report is the reader's own again.
    private func catchUp(to place: Locator) {
        guard let navigator else { return }
        Task { @MainActor [weak self] in
            _ = await navigator.go(to: place.anchorable, options: NavigatorGoOptions(animated: false))
            // a page reports where it starts — at or before the sentence, rarely past it — so waiting for a report
            // "caught up" kept the lead (and skipped every save) long after the voice had ended
            if self?.readAloud == nil { self?.narrationAhead = nil }
        }
    }

    func open() async {
        // the Reading tab restarts this task on every return — open once
        guard publication == nil, phase == .loading, !opening else { return }
        opening = true
        defer { opening = false }
        do {
            let publication = try await Readium.shared.open(url: library.fileURL(for: book))
            self.publication = publication
            reading = ReadingSpan(startingAt: book.progression)
            var initial = book.locatorJSON.flatMap { try? Locator(jsonString: $0) }
            // opened from a highlight in the hub: land on it, not where the book was left
            if let requested = OpenAt.take(for: book.id), let place = await Self.resolve(requested, in: publication) {
                initial = place
            }
            // no saved place but a progression (a jump to where BookMaster has
            // the book, or a restored backup): find that point in the book
            if initial == nil, let progression = book.progression, progression > 0.001 {
                initial = await publication.locate(progression: min(progression, 0.999))
            }

            // comics (cbz) are opened by the EPUB navigator too — the CBZ one is deprecated
            if publication.conforms(to: .epub) || publication.conforms(to: .divina) {
                let fonts = CustomFonts.shared
                declaredFonts = Set(fonts.fonts.map(\.family))
                injectedFonts = [:]
                var config = EPUBNavigatorViewController.Configuration(
                    preferences: activeSettings.epubPreferences,
                    fontFamilyDeclarations: fonts.declarations
                )
                // custom action on the selection menu — handled by
                // ReaderContainerViewController in the responder chain
                // iOS's own (Copy, Look Up, Translate, Share), Highlight, and More… for the rest — Save Word, Read
                // Aloud from here, Pronounce, Who's This?, Quote — in a sheet (`SelectionChoicesSheet`): eleven items
                // in the menu paged it twice
                config.editingActions = EditingAction.defaultActions + [
                    EditingAction(
                        title: "Highlight",
                        action: #selector(ReaderContainerViewController.highlightSelection)
                    ),
                    EditingAction(
                        title: "More…",
                        action: #selector(ReaderContainerViewController.moreSelection)
                    ),
                ]
                // how read-aloud lights the word and the line it is on
                config.decorationTemplates[.spokenWord] = .spokenWord()
                config.decorationTemplates[.spokenLine] = .spokenLine()
                let nav = try EPUBNavigatorViewController(
                    publication: publication,
                    initialLocation: initial,
                    config: config
                )
                nav.delegate = self
                install(navigator: nav, controller: nav)
            } else if publication.conforms(to: .pdf) {
                var actions = EditingAction.defaultActions
                actions.append(EditingAction(title: "Save Word", action: #selector(ReaderContainerViewController.saveWordSelection)))
                if BookMaster.shared.isLinked {
                    actions.append(EditingAction(title: "Quote", action: #selector(ReaderContainerViewController.quoteSelection)))
                }
                actions.append(EditingAction(title: "Look Up", action: #selector(ReaderContainerViewController.lookUpSelection)))
                let nav = try PDFNavigatorViewController(
                    publication: publication,
                    initialLocation: initial,
                    config: .init(preferences: activeSettings.pdfPreferences, editingActions: actions),
                    delegate: self
                )
                adjustsType = false
                install(navigator: nav, controller: nav)
            } else {
                phase = .failed("This book's format isn't supported yet.")
                return
            }

            book.lastOpenedAt = Date()
            writeReading()
            canReadAloud = ReadAloud.canSpeak(publication)
            isSearchable = publication.isSearchable
            toc = (try? await publication.tableOfContents().get()) ?? []
            // a comic's reading order is every page — not a contents worth listing, and a
            // one-item order (a PDF without an outline) is no contents either. Untitled
            // entries stay untitled here: the list labels them "Section N" for display only.
            if toc.isEmpty, !publication.conforms(to: .divina), publication.readingOrder.count > 1 {
                toc = publication.readingOrder
            }
            if publication.conforms(to: .divina) { adjustsType = false }
            learnChapterTicks(publication: publication)
            learnPageCount(publication: publication)
            learnPageSpots(publication: publication)
            phase = .ready
            // a voice still going from a reader that is gone (the app was left locked with it speaking): this one takes it
            adoptStray()
            autoHideChrome()
            #if DEBUG
            Task { await debugTurn() }
            #endif
        } catch {
            // a task cancelled by a tab switch is not a failed book — the next appearance retries
            if Task.isCancelled, publication == nil { return }
            Log.error("reader", "open failed for \(book.title): \(error.localizedDescription)")
            // the technical detail is in the log; the reader gets a sentence
            phase = .failed("This book couldn’t be opened. The file may be damaged or missing.")
        }
    }

    /// Open again after a failure.
    func retry() {
        publication = nil
        phase = .loading
        Task { await open() }
    }

    /// Edge taps turn pages (DirectionalNavigationAdapter); anything left over
    /// toggles the chrome — same setup as the Readium Test App.
    private func install(navigator: any VisualNavigator, controller: UIViewController) {
        self.navigator = navigator

        // container puts our selection-action selectors in the responder chain
        let container = ReaderContainerViewController(contentController: controller)
        container.onHighlightSelection = { [weak self] in self?.highlightSelection() }
        container.onQuoteSelection = { [weak self] in self?.quoteSelection() }
        container.onSaveWordSelection = { [weak self] in self?.saveWordSelection() }
        container.onReadAloudSelection = { [weak self] in self?.readAloudSelection() }
        container.onLookUpSelection = { [weak self] in self?.lookUpSelection() }
        container.onPronounceSelection = { [weak self] in self?.pronounceSelection() }
        container.onWhoSelection = { [weak self] in self?.whoSelection() }
        container.onMoreSelection = { [weak self] in self?.moreSelection() }
        navigatorController = container

        // which side of the page was tapped, for the way a page turn leaves (the adapter's own callback has no side)
        navigator.addObserver(.tap { [weak self] event in
            if let width = self?.navigatorController?.view.bounds.width, width > 0 {
                self?.tapOnLeft = event.location.x < width / 2
            }
            return false
        }).store(in: &inputTokens)

        navigator.addObserver(.click { [weak self] event in
            if let width = self?.navigatorController?.view.bounds.width, width > 0 {
                self?.tapOnLeft = event.location.x < width / 2
            }
            return false
        }).store(in: &inputTokens)
        navigator.addObserver(.key { [weak self] event in
            switch event.key {
            case .arrowLeft, .arrowUp: self?.tapOnLeft = true
            case .arrowRight, .arrowDown, .space: self?.tapOnLeft = false
            default: break
            }
            return false
        }).store(in: &inputTokens)

        let adapter = DirectionalNavigationAdapter(
            animatedTransition: settings.pageTurn == .slide || settings.scroll,
            onNavigation: { [weak self] in self?.pageIsTurning() })
        adapter.pointerPolicy.horizontalEdgeThresholdPercent = settings.tapZone.percent
        adapter.pointerPolicy.minimumHorizontalEdgeSize = settings.tapZone.minimumEdge
        adapter.bind(to: navigator)
        directionalAdapter = adapter

        navigator.addObserver(.activate { [weak self] _ in
            self?.toggleChrome()
            return true
        }).store(in: &inputTokens)

        applyHighlights()
        (navigator as? DecorableNavigator)?.observeDecorationInteractions(inGroup: Self.highlightGroup) { [weak self] event in
            self?.highlightActivated(event.decoration.id)
        }

        // the leaf that follows the finger — only when the style asks for it
        // and the book is paged (a scrolling page has nothing to peel)
        container.canCurl = { [weak self] in
            guard let self else { return false }
            // never while text is selected: a drag then belongs to the selection handles
            // Reduce Motion turns pages with a fade (the tap path), so a drag has no peel to follow either
            return self.settings.pageTurn == .curl && !UIAccessibility.isReduceMotionEnabled
                && !(self.navigator?.presentation.scroll ?? true)
                && (self.navigator as? SelectableNavigator)?.currentSelection == nil
        }
        container.onCurlStep = { [weak self] forward in
            await self?.curlStep(forward) ?? false
        }
        container.onCurlCommit = { [weak self] in self?.curlCommitted() }
        container.onCurlCancel = { [weak self] in await self?.curlCancelled() }
        container.rightToLeft = navigator.presentation.readingProgression == .rtl
    }

    private var tapOnLeft = false

    /// Turn a page as a tap at its edge would — with the reader's turn, rustle and tap — for the volume buttons and
    /// the hands-free turner. False when there was no page that way (or no book yet).
    @discardableResult
    func turnPage(forward: Bool) async -> Bool {
        guard case .ready = phase, let navigator else { return false }
        // the side a tap would have been on, for the way the page leaves
        tapOnLeft = forward == (navigator.presentation.readingProgression == .rtl)
        pageIsTurning()
        // the slide, when the reader chose it, or a scrolling page, which has no leaf to turn: Readium animates it
        let options = NavigatorGoOptions(animated: settings.pageTurn == .slide || (navigator.presentation.scroll ?? false))
        return forward ? await navigator.goForward(options: options) : await navigator.goBackward(options: options)
    }

    // MARK: Hands-free

    /// Pages turned for the reader at their own pace (`HandsFreePace`) — nil while off.
    struct HandsFree: Equatable {
        var secondsPerPage: TimeInterval
        /// Held: a sheet over the page, or the app away. The page waits, and its full time starts again after.
        var held = false
        /// When the page turns next; nil while held.
        var turnsAt: Date?
    }

    @Published private(set) var handsFree: HandsFree?
    private var handsFreeTask: Task<Void, Never>?
    /// The reader set the pace for this book: theirs, not worked out again from the pages.
    private var handsFreeTuned = false
    /// The latest page steps (`HandsFreePace.noting`), for how much of the book a page is.
    private var pageSteps: [Double] = []
    /// When the turner last turned the page itself — a place reported just after is that turn's, not the reader's.
    private var lastHandsFreeTurn = Date.distantPast

    private var handsFreeKey: String { "handsfree-seconds-\(book.id.uuidString)" }

    /// The pace the pages turned and the reader's sittings give; nil until there is enough of both.
    private var measuredPageSeconds: TimeInterval? {
        HandsFreePace.seconds(
            pageShare: HandsFreePace.pageShare(steps: pageSteps),
            minutesPerBook: ReadingPace.minutesPerBook(ReadingLog.shared.sessions, bookID: book.id))
    }

    /// Turn the pages for the reader: at the pace they last set for this book, else the one their reading gives,
    /// else a page of prose at an ordinary pace. The voice, which turns its own pages, stops.
    func startHandsFree() {
        guard case .ready = phase else { return }
        if readAloud != nil { stopReadAloud() }
        let saved = UserDefaults.standard.double(forKey: handsFreeKey)
        handsFreeTuned = saved > 0
        let seconds = saved > 0 ? HandsFreePace.clamped(saved) : (measuredPageSeconds ?? HandsFreePace.fallback)
        handsFree = HandsFree(secondsPerPage: seconds)
        scheduleHandsFree()
        let whose = handsFreeTuned ? " (set by the reader)" : ""
        Log.event("reader", "hands-free: a page every \(Int(seconds)) s\(whose)")
    }

    func stopHandsFree() {
        handsFreeTask?.cancel()
        handsFreeTask = nil
        if handsFree != nil { handsFree = nil }
    }

    /// A step quicker or slower — kept for this book, and the page's time starts again at it.
    func handsFreeQuicker(_ quicker: Bool) {
        guard var state = handsFree else { return }
        state.secondsPerPage = HandsFreePace.adjusted(state.secondsPerPage, quicker: quicker)
        handsFree = state
        handsFreeTuned = true
        UserDefaults.standard.set(state.secondsPerPage, forKey: handsFreeKey)
        scheduleHandsFree()
    }

    /// A sheet over the page, or the app away, holds the turning (`ReaderView.holdsHandsFree`).
    func holdHandsFree(_ held: Bool) {
        guard var state = handsFree, state.held != held else { return }
        state.held = held
        handsFree = state
        scheduleHandsFree()
    }

    private func scheduleHandsFree() {
        handsFreeTask?.cancel()
        handsFreeTask = nil
        guard var state = handsFree else { return }
        guard !state.held else {
            if state.turnsAt != nil {
                state.turnsAt = nil
                handsFree = state
            }
            return
        }
        let seconds = state.secondsPerPage
        state.turnsAt = Date().addingTimeInterval(seconds)
        handsFree = state
        handsFreeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.handsFree != nil else { return }
            self.lastHandsFreeTurn = Date()
            let turned = await self.turnPage(forward: true)
            self.lastHandsFreeTurn = Date()
            guard !Task.isCancelled, self.handsFree != nil else { return }
            guard turned else {
                self.stopHandsFree()
                self.notice = "That’s the end of the book"
                return
            }
            // the pages say how long one takes, until the reader says otherwise
            if !self.handsFreeTuned, let measured = self.measuredPageSeconds, var now = self.handsFree {
                now.secondsPerPage = measured
                self.handsFree = now
            }
            self.scheduleHandsFree()
        }
    }

    /// The volume buttons as page turns, while `ReaderView` says the page is in front with nothing over it.
    private lazy var volumePager: VolumeButtonPager = {
        let pager = VolumeButtonPager()
        pager.mayTurn = { [weak self] in self?.volumeMayTurn ?? false }
        pager.onTurn = { [weak self] down in
            guard let self else { return }
            let forward = down != self.settings.volumeSwapped
            Task { await self.turnPage(forward: forward) }
        }
        return pager
    }()

    func volumeButtons(_ on: Bool) {
        if on, let host = navigatorController?.view {
            volumePager.start(in: host)
        } else {
            volumePager.stop()
        }
    }

    /// A press turns the page only while nothing of ours makes sound — a voice, an audiobook, a sample.
    private var volumeMayTurn: Bool {
        settings.volumeTurns && !readAloudPlaying && SpeechPreview.shared.playing == nil
            && PlaybackCoordinator.shared.player?.isPlaying != true
    }

    /// Called just before the adapter changes the page: when the reader has chosen another turn than
    /// Readium's slide, the page as it is now leaves over what comes next.
    private func pageIsTurning(frozenAt: Double? = nil) {
        defer { tapOnLeft = false }
        // a finger's curl still lifting when a tap (or a key) turns the page: its gesture is cut short and never says
        // whether it landed, and the hold it put on saves would stay — every page after went unsaved. The tap's turn
        // is where the reader is now.
        if curling {
            curling = false
            curlBefore = nil
            curlMoved = false
        }
        // a turn forward with the end of the book on the page: there is no page after it — the book is done
        if let navigator, let viewport = lastViewport,
           navigator.presentation.readingProgression == .rtl ? tapOnLeft : !tapOnLeft,
           BookEnding.showsEnd(visibleUpTo: viewport.progression.upperBound, storyEnd: nil) {
            reachedEnd()
            offerFinish()
        }
        if settings.turnHaptic { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        if settings.turnSound { PageTurnSound.shared.play() }
        guard settings.pageTurn != .slide, !(navigator?.presentation.scroll ?? false),
              let container = navigatorController as? ReaderContainerViewController
        else { return }
        // nothing to turn to — the first page tapped backward, the last tapped forward: no turn to show
        if let navigator {
            let forward = navigator.presentation.readingProgression == .rtl ? tapOnLeft : !tapOnLeft
            let place = navigator.currentLocation?.locations.totalProgression ?? 0.5
            if forward ? place >= 0.9999 : place <= 0.0001 { return }
        }
        // less motion asked for: a cross-fade, never a swing
        let style: PageTurnStyle = UIAccessibility.isReduceMotionEnabled ? .fade : settings.pageTurn
        if style == .curl {
            container.beginCurl(towardLeft: !tapOnLeft, frozenAt: frozenAt)
            return
        }
        container.beginTurn(towardLeft: !tapOnLeft, style: style, frozenAt: frozenAt)
    }

    // MARK: Reading timer

    /// The reading timer: when the reader set it and when it runs out (`ReadingTimer`). Nil while none is; its chip
    /// counts down over the page, and its notification is the app's own (`NoticePost`, `NoticeKind.timer`).
    @Published private(set) var timer: ReadingTimer.State?
    private var timerTask: Task<Void, Never>?
    /// The notification being lined up for the timer, or taken back: one after another, so a tap on the chip a moment
    /// after setting one takes back what was lined up rather than racing it.
    private var timerPost: Task<Void, Never>?

    /// Set a reading timer for `minutes` from now (`ReadingTimer.choices`): its notification is lined up — Time’s Up,
    /// the book's name and the minutes read — and its chip counts down over the page. One already set is taken back
    /// first.
    func startTimer(minutes: Int) {
        cancelTimer()
        let now = Date()
        guard let state = ReadingTimer.state(minutes: minutes, from: now) else { return }
        timer = state
        let id = ReadingTimer.identifier(for: book.id)
        let body = ReadingTimer.body(title: book.title, minutes: minutes)
        let bookID = book.id
        let ends = state.endsAt
        let before = timerPost
        timerPost = Task {
            // whatever was lined up before is taken back first: a timer set right after another does not come out
            // with no notification
            await before?.value
            // its Time's Up is a notification, so iOS is asked the first time — setting a timer is the reader asking
            // for one. Without the permission it ran out with nothing said at all: the chip just went
            guard await NoticePost.ask() else {
                Log.event("timer", "notifications are off: the timer will only end with a buzz while ReadiLeaf is open")
                return
            }
            let took = await NoticePost.schedule(.timer, identifier: id, body: body, at: ends, book: bookID)
            if !took { Log.error("timer", "could not line up the notification for the reading timer") }
        }
        timerTask = Task { [weak self] in
            let seconds = max(state.endsAt.timeIntervalSince(now), 0)
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // running out with the reader in front: a buzz as the chip goes, so it is felt even where the notification
            // is not allowed (iOS shows the banner over the book too when it is)
            if UIApplication.shared.applicationState == .active {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            self?.timerElapsed()
        }
        Log.event("timer", "\(minutes) minutes from now")
    }

    /// A tap on the chip, or leaving the reader: the timer goes and its notification is taken back.
    func cancelTimer() {
        guard timer != nil else { return }
        clearTimer()
        let id = ReadingTimer.identifier(for: book.id)
        let lined = timerPost
        timerPost = Task {
            // the notification lined up a moment ago may not have landed yet: wait for it, then take it back
            await lined?.value
            NoticePost.cancel(identifiers: [id])
        }
        Log.event("timer", "cancelled")
    }

    /// In front again: a timer that ran out while the app was away goes, and is not lined up again on the way back
    /// (`ReadingTimer.isLive`). What iOS put up stays where it is.
    func timerShown() {
        guard let timer, !ReadingTimer.isLive(timer, now: Date()) else { return }
        timerElapsed()
    }

    /// It ran out: the chip goes, and nothing is lined up again — iOS has put the notification up, the app's own. The
    /// sitting goes into the log as any other.
    private func timerElapsed() {
        guard timer != nil else { return }
        clearTimer()
        Log.event("timer", "ran out")
    }

    private func clearTimer() {
        timerTask?.cancel()
        timerTask = nil
        if timer != nil { timer = nil }
    }

    // MARK: - Page curl

    /// While a finger-tracked curl holds the navigator: the page underneath
    /// has already been moved to wherever the leaf lands, so position saves,
    /// jump history and BookMaster sync must wait for it to settle — or be
    /// put back on cancel.
    private(set) var curling = false
    /// Where the reader was when the leaf was caught — the place to return to
    /// if the peel is released. `curlMoved` tracks whether the navigator
    /// actually moved, so a cancelled turn that never did isn't restored onto
    /// itself (a `go` to the current page can reload the resource visibly).
    private var curlBefore: Locator?
    private var curlMoved = false

    /// Silently steps the navigator one page with all side-effects held.
    /// False = no page that way (the gesture aborts).
    private func curlStep(_ forward: Bool) async -> Bool {
        guard let navigator else { return false }
        if curlBefore == nil { curlBefore = navigator.currentLocation; curlMoved = false }
        curling = true
        let moved = forward
            ? await navigator.goForward(options: NavigatorGoOptions(animated: false))
            : await navigator.goBackward(options: NavigatorGoOptions(animated: false))
        curlMoved = curlMoved || moved
        return moved
    }

    /// The leaf landed: release the hold and let the arrived page count.
    private func curlCommitted() {
        if settings.turnHaptic { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        if settings.turnSound { PageTurnSound.shared.play() }
        curling = false
        curlBefore = nil
        curlMoved = false
        if let navigator, let locator = navigator.currentLocation {
            self.navigator(navigator, locationDidChange: locator)
        }
    }

    /// The leaf sprang back: silently restore the page it was lifted from.
    private func curlCancelled() async {
        guard curling, let navigator else { curlBefore = nil; curlMoved = false; return }
        if curlMoved, let before = curlBefore {
            _ = await navigator.go(to: before, options: NavigatorGoOptions(animated: false))
        }
        curling = false
        curlBefore = nil
        curlMoved = false
    }

    #if DEBUG
    /// CI simulator run: turn the page once and hold the turn part way for the photograph (-PTDebugTurn flip).
    func debugTurn() async {
        guard let raw = UserDefaults.standard.string(forKey: "PTDebugTurn"), let style = PageTurnStyle(rawValue: raw),
              let navigator else { return }
        try? await Task.sleep(nanoseconds: 6_000_000_000)   // until the page has painted, or the turn is of a spinner
        settings.pageTurn = style
        // -PTDebugTurnBack YES: the turn back, a tap on the left edge — the page peels away over the one before it
        let back = UserDefaults.standard.bool(forKey: "PTDebugTurnBack")
        tapOnLeft = back
        pageIsTurning(frozenAt: 0.5)
        _ = back
            ? await navigator.goBackward(options: NavigatorGoOptions(animated: false))
            : await navigator.goForward(options: NavigatorGoOptions(animated: false))
    }
    #endif

    func toggleChrome() {
        if showChrome {
            hideChrome()
        } else {
            revealChrome()
        }
    }

    func revealChrome() {
        if !showChrome { withAnimation { showChrome = true } }
        autoHideChrome()
    }

    func holdChrome() {
        chromeHideTask?.cancel()
        if !showChrome { withAnimation { showChrome = true } }
    }

    private func hideChrome() {
        chromeHideTask?.cancel()
        withAnimation { showChrome = false }
    }

    private func autoHideChrome() {
        chromeHideTask?.cancel()
        guard !UIAccessibility.isVoiceOverRunning else { return }
        #if DEBUG
        // CI simulator run: keep the controls up for the screenshots (Debug/DebugScenario.swift)
        if UserDefaults.standard.bool(forKey: "PTDebugKeepChrome") { return }
        #endif
        chromeHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, let self, self.showChrome else { return }
            self.hideChrome()
        }
    }

    func go(to link: ReadiumShared.Link) {
        guard let navigator else { return }
        navigate { await navigator.go(to: link, options: NavigatorGoOptions(animated: true)) }
    }

    /// A search hit: jump there and mark the match for a few seconds, so it can be found on a full page.
    func goToSearchHit(_ locator: Locator) {
        searchHitIndex = searchResults.firstIndex(of: locator)
        go(to: locator)
        guard let decorable = navigator as? DecorableNavigator else { return }
        searchHitGeneration += 1
        let generation = searchHitGeneration
        decorable.apply(
            decorations: [Decoration(id: "search-hit", locator: locator.anchorable, style: .highlight(tint: .systemYellow))],
            in: Self.searchHitGroup
        )
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard let self, generation == self.searchHitGeneration else { return }
            (self.navigator as? DecorableNavigator)?.apply(decorations: [], in: Self.searchHitGroup)
        }
    }

    /// The next (+1) or previous (-1) match of the last search; wraps around.
    func stepSearchHit(_ delta: Int) {
        guard let i = searchHitIndex, !searchResults.isEmpty else { return }
        let count = searchResults.count
        goToSearchHit(searchResults[((i + delta) % count + count) % count])
    }

    /// Put the match arrows away.
    func endSearchStepping() { searchHitIndex = nil }

    func go(to locator: Locator) {
        guard let navigator else { return }
        // a locator made from the book's text (a search hit) can carry a cssSelector the page
        // can't parse — repair it so the text anchor resolves (see Locator.anchorable)
        navigate { await navigator.go(to: locator.anchorable, options: NavigatorGoOptions(animated: true)) }
    }

    /// The scrubber: jump to a point `progression` (0…1) through the book — animated, as every other jump is.
    func go(toProgression progression: Double) {
        guard let publication, let navigator else { return }
        navigate {
            guard let target = await publication.locate(progression: min(max(progression, 0), 0.999)) else { return false }
            return await navigator.go(to: target, options: NavigatorGoOptions(animated: true))
        }
    }

    /// Learn the file's real page count once, so pushes to BookMaster can carry
    /// `total_pages` and a page-less ebook's percent stops being its only
    /// position. PDFs and comics page honestly (one locator per page); an EPUB
    /// answers only when it ships a page list — a reflowed position list is
    /// pseudo-pages, not pages, and stays unpushed.
    /// Where the top-level contents entries begin — ticks on the scrubber. Locating is
    /// per-entry async work, so only the outline's first level ticks (deeper entries
    /// would crowd the bar); an entry that doesn't locate is skipped, never guessed.
    private func learnChapterTicks(publication: Publication) {
        let links = toc
        guard !links.isEmpty else { chapterTicks = []; chapterMarks = []; return }
        // the same book, opened again: the ticks are kept with it, so every contents entry need not be located again
        let stamp = fileStamp
        // a cache with neither ticks nor marks for a book that has contents was kept while Readium's locate left every
        // entry unplaced (`BookPlaces`): it is worked out again rather than read back empty for good
        if let cache = book.chapterCache, let stamp, cache.covers(size: stamp.size, modified: stamp.modified),
           !cache.ticks.isEmpty || !cache.marks.isEmpty {
            chapterTicks = cache.ticks
            chapterMarks = cache.marks
            // where the story ends, when acknowledgements and the like close the book
            storyEnd = BookEnding.storyEnd(cache.marks.map { (title: $0.title, start: $0.at) })
            return
        }
        // a book with no real outline ticks every file in it — hundreds would smear the bar; sample evenly so the
        // spread stays at a mark's worth of meaning
        let strideBy = max(links.count / 48, 1)
        Task { [weak self] in
            var ticks: [Double] = []
            var marks: [ChapterMark] = []
            // where each entry begins in the book, from the positions — not `locate(link)`, which places a link only
            // in its file and left every one of these unplaced (`BookPlaces`)
            let places = await Self.places(of: links, in: publication)
            var unplaced = false
            for (i, link) in links.enumerated() where i % strideBy == 0 {
                guard let progress = places[i] else {
                    unplaced = true
                    continue
                }
                if !ticks.contains(progress) { ticks.append(progress) }
                let title = (link.title ?? "").isEmpty ? "Section \(i + 1)" : link.title!
                marks.append(ChapterMark(at: progress, title: title))
            }
            guard let self, !Task.isCancelled else { return }
            self.chapterTicks = ticks.filter { $0 > 0.001 && $0 < 0.999 }
            // the scrubber's caption names the section a spot falls in — only when every entry
            // was placed, since a sampled outline, or one with a chapter that could not be placed, would name a
            // neighbour, and a wrong chapter is worse than none
            self.chapterMarks = strideBy == 1 && !unplaced ? marks.sorted { $0.at < $1.at } : []
            // where the story ends, when acknowledgements and the like close the book
            self.storyEnd = strideBy == 1 && !unplaced
                ? BookEnding.storyEnd(marks.map { (title: $0.title, start: $0.at) }) : nil
            self.keepChapterTicks()
        }
    }

    /// The book's first file's size and when it was last written — what a chapter cache is filed under. Nil for a book
    /// whose file is not here (a Google Drive book read from the stream), which locates every contents entry each open.
    private var fileStamp: (size: Int, modified: Date)? {
        guard let url = library.fileURLs(for: book).first,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize,
              let modified = values.contentModificationDate
        else { return nil }
        return (size, modified)
    }

    /// The ticks and pages just located, kept with the book — unless there is neither to read back, or the file's
    /// stamp has gone.
    private func keepChapterTicks() {
        guard let stamp = fileStamp, !chapterTicks.isEmpty || !pageTicks.isEmpty else { return }
        let cache = ChapterCache(size: stamp.size, modified: stamp.modified,
                                 ticks: chapterTicks, marks: chapterMarks, pageTicks: pageTicks)
        guard cache != book.chapterCache else { return }
        library.mutate(book.id) { $0.chapterCache = cache }
        book.chapterCache = cache
    }

    /// Where each print page begins, once: from the publication's page list (an EPUB that ships one), or from its
    /// positions (a PDF or a comic, one page a position) — kept with the chapter ticks (`ChapterCache.pageTicks`),
    /// so a second open reads them back instead of walking the list again. A book that gives no pages keeps none.
    private func learnPageSpots(publication: Publication) {
        let listed = publication.pageList
        guard !listed.isEmpty || ["pdf", "cbz"].contains(book.ext) else { return }
        let stamp = fileStamp
        if let cache = book.chapterCache, let stamp, cache.covers(size: stamp.size, modified: stamp.modified),
           let kept = cache.pageTicks, !kept.isEmpty {
            pageTicks = kept
            return
        }
        Task { [weak self] in
            var spots: [Double] = []
            if listed.isEmpty {
                // a PDF or a comic pages honestly: one position a page, and a position is where its page begins
                guard let positions = try? await publication.positions().get() else { return }
                for locator in positions {
                    guard let at = locator.locations.totalProgression, at.isFinite else { continue }
                    spots.append(min(max(at, 0), 1))
                }
            } else {
                // an EPUB's page list: where each entry's file begins in the book, and its pages spread through it
                // (`PageNumbers.spread`) — Readium's locate places a link only in its file, never in the book, so
                // every entry used to be skipped. Worked out once, kept, never walked again
                guard let byFile = await Self.positionsByFile(of: publication) else { return }
                let files = listed.map { publication.readingOrder.firstIndexWithHREF($0.url()) }
                spots = PageNumbers.spread(files: files, starts: BookPlaces.fileStarts(byFile))
            }
            guard let self, !Task.isCancelled, !spots.isEmpty else { return }
            self.pageTicks = spots
            self.keepChapterTicks()
        }
    }

    /// "page 214 of 452" at a place — the footer's readout, and the thumb's while it is dragged. Nil for a book
    /// that gives no pages (an EPUB without a page list), whose footer stays the percent and the chapter.
    func pageLabel(at progression: Double) -> String? {
        guard let page = PageNumbers.page(at: progression, in: pageTicks) else { return nil }
        return PageNumbers.label(page, of: pageTicks.count)
    }

    /// The page the reader is on — where the footer's and Book Info's fields start.
    var pageNow: Int? { PageNumbers.page(at: book.progression ?? 0, in: pageTicks) }

    /// Turn to a page the book has: where it begins. Answers false for a number the book does not have — 0, the
    /// 453rd of 452 — which the field says rather than turning to the nearest page.
    @discardableResult
    func go(toPage page: Int) -> Bool {
        guard let spot = PageNumbers.spot(of: page, in: pageTicks) else { return false }
        // an EPUB's page list names the very place its page begins: that is turned to, as Book Info's Go to Page does
        // (`OpenAt`), and the spot — spread through its file — only says which page the reader is on
        if let listed = publication?.pageList, listed.count == pageTicks.count, listed.indices.contains(page - 1) {
            go(to: listed[page - 1])
        } else {
            go(toProgression: spot)
        }
        return true
    }

    // MARK: The end

    /// The share of the book to save for a place: all of it while the end stays reached — a look back at the last
    /// chapter keeps it finished; reading further back than `BookEnding.finishedReach` is reading it again.
    private func shareRead(_ progression: Double) -> Double {
        guard endReached else { return progression }
        if progression >= (storyEnd ?? 1) - BookEnding.finishedReach { return 1 }
        endReached = false
        return progression
    }

    /// The end of the story is on the page and was read to: the book is finished — saved as all of it, and BookMaster
    /// told now.
    private func reachedEnd() {
        endReached = true
        guard (book.progression ?? 0) < 1 else { return }
        book.progression = 1
        let what = storyEnd.map { "the story (back matter from \(Int(($0 * 100).rounded()))%)" } ?? "the book"
        Log.event("reader", "read to the end of \(what)")
        flushSave()
        pushProgress(every: 0)
    }

    /// The book is done: asked about now (`FinishedBookSheet`, once per finish), not when the reader is left.
    private func offerFinish() {
        guard !FinishedAsk.asked(book.id) else { return }
        flushSave()
        IntentRouter.shared.request = .bookFinished(book.id)
    }

    /// The section a spot on the scrubber falls in — the mark at or just before it, or the first
    /// mark when the spot is earlier than that.
    func chapterMark(at progression: Double) -> String? {
        chapterMarks.last { $0.at <= progression }?.title ?? chapterMarks.first?.title
    }

    /// "Ch 3 of 12, 63% in": the place in the outline and how far through this section —
    /// for the header's second line. Nil when there is no outline or no page yet.
    var chapterProgress: (index: Int, count: Int, fraction: Double)? {
        guard let locator = currentLocator,
              let entry = chapterEntry(for: locator),
              let top = entry.id.split(separator: ".").first.flatMap({ Int($0) }),
              let fraction = locator.locations.progression, fraction.isFinite
        else { return nil }
        return (top + 1, toc.count, fraction)
    }

    private func learnPageCount(publication: Publication) {
        guard book.pages == nil else { return }
        Task {
            let count: Int?
            if !publication.pageList.isEmpty {
                count = publication.pageList.count
            } else if ["pdf", "cbz"].contains(book.ext) {
                count = try? await publication.positions().get().count
            } else {
                count = nil
            }
            guard let count, count > 0, book.pages == nil else { return }
            book.pages = count
            writeReading()
        }
    }

    /// A jump the reader asked for: where they are now is the way back. (The
    /// navigator reports the jump itself from inside `go`, so the origin only
    /// needs to stand until it returns.)
    private func navigate(_ jump: @escaping () async -> Bool) {
        pendingOrigin = currentLocator
        narrationAhead = nil   // a jump the reader asked for gives the page the lead back
        Task {
            _ = await jump()
            pendingOrigin = nil
        }
    }

    /// Each file's positions as shares of the whole book, in reading order — nil when Readium has none to give.
    private static func positionsByFile(of publication: Publication) async -> [[Double]]? {
        guard let byFile = try? await publication.positionsByReadingOrder().get(),
              byFile.count == publication.readingOrder.count else { return nil }
        return byFile.map { file in file.compactMap { $0.locations.totalProgression } }
    }

    /// Where each link begins in the whole book, 0…1, or nil where that cannot be known without rendering it
    /// (`BookPlaces.entryStarts`).
    private static func places(of links: [ReadiumShared.Link], in publication: Publication) async -> [Double?] {
        guard let byFile = await positionsByFile(of: publication) else { return links.map { _ in nil } }
        return BookPlaces.entryStarts(
            files: links.map { publication.readingOrder.firstIndexWithHREF($0.url()) },
            fragments: links.map { $0.url().fragment },
            positions: byFile)
    }

    /// A place asked for from outside (the highlights hub, the switch between a PDF and its text version), found in
    /// the open book.
    private static func resolve(_ place: OpenAt.Place, in publication: Publication) async -> Locator? {
        switch place {
        case let .locator(json):
            return try? Locator(jsonString: json)
        case let .position(n):
            guard let positions = try? await publication.positions().get(), !positions.isEmpty else { return nil }
            return positions[min(max(n - 1, 0), positions.count - 1)]
        case let .page(n):
            // the book's own print pages: its page list (an EPUB that ships one), or its positions (a PDF, a comic,
            // one page a position) — the page the number names, never the nearest one
            if !publication.pageList.isEmpty {
                guard publication.pageList.indices.contains(n - 1),
                      let at = await publication.locate(publication.pageList[n - 1])
                else { return nil }
                return at
            }
            guard let positions = try? await publication.positions().get(), positions.indices.contains(n - 1)
            else { return nil }
            return positions[n - 1]
        case let .chapter(index, progression):
            guard publication.readingOrder.indices.contains(index),
                  let start = await publication.locate(publication.readingOrder[index])
            else { return nil }
            return start.copy(locations: { $0.progression = min(max(progression, 0), 1) })
        case let .companion(place):
            // where each contents entry begins, then the place among them
            let toc = Array(((try? await publication.tableOfContents().get()) ?? []).prefix(400))
            var marks: [Companion.Mark] = []
            // placed from the positions (`BookPlaces`): `locate(link)` gave none of them a place in the book, so the
            // audiobook's chapter never counted and the ebook opened at the bare share
            let places = await Self.places(of: toc, in: publication)
            for (link, at) in zip(toc, places) {
                if let at { marks.append(Companion.Mark(title: link.title ?? "", start: at)) }
            }
            marks.sort { $0.start < $1.start }
            let target = Companion.locate(place, in: marks, end: 1)
            return await publication.locate(progression: min(max(target, 0), 0.999))
        }
    }

    /// The audiobook of this book, when the library has one (`Companion`).
    /// The other edition, when it can be opened: one kept without its file is not offered.
    var companion: Book? { Companion.match(for: book, in: library.books.filter { !library.hasNoFile($0) }) }

    /// Where the page is, as the audiobook will find it: its chapter, how far into it, how far through the book.
    var companionPlace: Companion.Place {
        Companion.place(
            at: book.progression ?? 0,
            in: chapterMarks.map { Companion.Mark(title: $0.title, start: $0.at) },
            end: 1)
    }

    /// Where this book is now, as the other version of it would open it: a PDF's page (0-based), or a text
    /// version's chapter and how far into it.
    var versionPlace: (page: Int?, chapter: (index: Int, progression: Double)?) {
        guard let locator = navigator?.currentLocation ?? book.locatorJSON.flatMap({ try? Locator(jsonString: $0) }) else {
            return (nil, nil)
        }
        if book.ext == "pdf" {
            return (locator.locations.position.map { $0 - 1 }, nil)
        }
        let href = locator.href.string
        guard let index = publication?.readingOrder.firstIndex(where: { $0.url().isEquivalentTo(locator.href) })
                ?? Self.chapterNumber(in: href).map({ $0 - 1 })
        else { return (nil, nil) }
        return (nil, (index, locator.locations.progression ?? 0))
    }

    /// A PDF's saved page (0-based), for opening its text version there from outside the reader.
    static func savedPDFPage(of book: Book) -> Int? {
        book.locatorJSON.flatMap { try? Locator(jsonString: $0) }?.locations.position.map { $0 - 1 }
    }

    /// A text version's saved chapter (0-based, in reading order) and how far into it.
    static func savedChapter(of book: Book) -> (index: Int, progression: Double)? {
        guard let locator = book.locatorJSON.flatMap({ try? Locator(jsonString: $0) }),
              let number = chapterNumber(in: locator.href.string)
        else { return nil }
        return (number - 1, locator.locations.progression ?? 0)
    }

    /// "OEBPS/ch012.xhtml" → 12: the text importer's chapter files.
    private static func chapterNumber(in href: String) -> Int? {
        guard let range = href.range(of: #"ch([0-9]+)\.xhtml"#, options: .regularExpression) else { return nil }
        return Int(href[range].dropFirst(2).dropLast(6))
    }

    // MARK: - What was read

    /// The navigator says a jump was made. One the reader asked for (or a link they followed) is not
    /// reading; read-aloud following the narration is.
    fileprivate func noteJump() {
        guard pendingOrigin != nil || readAloud?.isFollowingNarration != true else { return }
        reading.jumped()
    }

    // MARK: - Back

    /// A jump was made (the contents, a search hit, a link in the page, the
    /// scrubber): remember where the reader was, so Back can return.
    fileprivate func recordJump(to target: Locator) {
        guard !returning else { return }
        // Read aloud follows the narration with jumps of its own; only a jump the
        // reader asked for counts then
        let own = pendingOrigin
        let reading = readAloud?.isFollowingNarration == true
        guard let origin = own ?? (reading ? nil : origin(ofJumpTo: target)),
              let from = spot(origin), let landed = spot(target)
        else { return }
        history.record(origin: from, landed: landed)
    }

    /// The origin of a jump the navigator made on its own (a link in the page):
    /// the current location — or, when it has already moved on to the target
    /// by the time this is told, the one before.
    private func origin(ofJumpTo target: Locator) -> Locator? {
        guard let current = currentLocator else { return nil }
        let moved = current.href.isEquivalentTo(target.href)
            && abs((current.locations.progression ?? 0) - (target.locations.progression ?? 0)) < 0.02
        return moved ? (previousLocator ?? current) : current
    }

    private func spot(_ locator: Locator) -> JumpHistory.Spot? {
        guard let json = try? locator.jsonString() else { return nil }
        return JumpHistory.Spot(
            locatorJSON: json, href: locator.href.string,
            progression: locator.locations.totalProgression ?? 0)
    }

    func goBack() {
        guard let spot = history.goBack(),
              let locator = try? Locator(jsonString: spot.locatorJSON),
              let navigator
        else { return }
        returning = true
        narrationAhead = nil   // a move back the reader asked for gives the page the lead
        Task {
            _ = await navigator.go(to: locator, options: NavigatorGoOptions(animated: true))
            returning = false
        }
    }

    func dismissBack() { history.clear() }

    /// "Back to 45%" — what the chip says.
    var backLabel: String? {
        history.back.map { "\(Int((min(max($0.progression, 0), 1) * 100).rounded()))%" }
    }

    // MARK: - Bookmarks

    private func bookmark(matching locator: Locator) -> Bookmark? {
        book.bookmarks.first { bm in
            guard let bl = try? Locator(jsonString: bm.locatorJSON) else { return false }
            return sameSpot(bl, locator)
        }
    }

    /// Full Locator equality never holds across a font change or in scroll mode, so a
    /// bookmark is "here" when it is in the same resource at the same page or nearly the same point.
    private func sameSpot(_ a: Locator, _ b: Locator) -> Bool {
        guard a.href.isEquivalentTo(b.href) else { return false }
        if let pa = a.locations.position, let pb = b.locations.position { return pa == pb }
        if let ta = a.locations.totalProgression, let tb = b.locations.totalProgression {
            return abs(ta - tb) < 0.003
        }
        return a == b
    }

    func toggleBookmark() {
        guard let locator = currentLocator,
              let json = try? locator.jsonString()
        else { return }
        if let here = bookmark(matching: locator) {
            book.bookmarks.removeAll { bm in
                guard let bl = try? Locator(jsonString: bm.locatorJSON) else { return false }
                return sameSpot(bl, locator)
            }
            // offered back for a few seconds, as it was (`undoable`)
            offerUndo(.bookmark(here))
        } else {
            let title = locator.title
                ?? chapterTitle(for: locator)
                ?? "Bookmark \(book.bookmarks.count + 1)"
            book.bookmarks.append(Bookmark(
                title: title,
                locatorJSON: json,
                progression: locator.locations.totalProgression
            ))
            // a page bookmarked again has nothing to put back: an earlier note would only be in the way
            undoable = nil
        }
        isCurrentLocationBookmarked = bookmark(matching: locator) != nil
        flushSave()
    }

    func removeBookmark(_ bookmark: Bookmark) {
        book.bookmarks.removeAll { $0.id == bookmark.id }
        // the header's icon follows the page's bookmark — which may just have been this one
        isCurrentLocationBookmarked = currentLocator.map { self.bookmark(matching: $0) != nil } ?? false
        offerUndo(.bookmark(bookmark))
        flushSave()
    }

    /// The bookmark keeping this page, when there is one — the one the bookmark button holds to name.
    var bookmarkHere: Bookmark? {
        guard let locator = currentLocator else { return nil }
        return bookmark(matching: locator)
    }

    /// Hold the bookmark button (or add one and hold it): the page's bookmark, made if it has none, ready to be named
    /// and coloured — `EditingBookmark` is what the sheet is shown for.
    func bookmarkHereForEditing() -> Bookmark? {
        guard let locator = currentLocator, let json = try? locator.jsonString() else { return nil }
        if let existing = bookmark(matching: locator) { return existing }
        let title = locator.title
            ?? chapterTitle(for: locator)
            ?? "Bookmark \(book.bookmarks.count + 1)"
        let made = Bookmark(title: title, locatorJSON: json, progression: locator.locations.totalProgression)
        book.bookmarks.append(made)
        isCurrentLocationBookmarked = true
        flushSave()
        return made
    }

    /// A bookmark's note and colour saved from its sheet: onto the page's own bookmark, and written with the book.
    func setBookmarkNote(_ id: UUID, note: String?, color: HighlightColor) {
        guard let i = book.bookmarks.firstIndex(where: { $0.id == id }) else { return }
        book.bookmarks[i] = BookmarkNote.saving(note, color: color, on: book.bookmarks[i])
        flushSave()
    }

    func goToBookmark(_ bookmark: Bookmark) {
        guard let locator = try? Locator(jsonString: bookmark.locatorJSON) else { return }
        go(to: locator)
    }

    /// The TOC is an outline — a bookmark's chapter is the deepest entry whose
    /// file matches the locator's href (fragments ignored, last match wins
    /// because the spine is ordered).
    func chapterTitle(for locator: Locator) -> String? { chapterLink(for: locator)?.title }

    func chapterLink(for locator: Locator) -> ReadiumShared.Link? { chapterEntry(for: locator)?.link }

    /// The contents entry for a place, with its position in the outline ("2.0.1") — two entries can share a file,
    /// so the position is what says which one the reader is in.
    func chapterEntry(for locator: Locator) -> (link: ReadiumShared.Link, id: String)? {
        var flat: [(link: ReadiumShared.Link, id: String)] = []
        func flatten(_ links: [ReadiumShared.Link], _ path: String) {
            for (i, link) in links.enumerated() {
                let id = path.isEmpty ? "\(i)" : "\(path).\(i)"
                flat.append((link, id))
                flatten(link.children, id)
            }
        }
        flatten(toc, "")
        let base = locator.href.string.split(separator: "#").first.map(String.init) ?? locator.href.string
        // a file with several entries in the contents (one per section, `file.xhtml#section`): without
        // knowing where the sections lie, the entry for the whole file — else the first — is the safe
        // answer; the last would name the end of the chapter on its first page
        var wholeFile: (link: ReadiumShared.Link, id: String)?
        var first: (link: ReadiumShared.Link, id: String)?
        for entry in flat {
            let url = entry.link.url().string
            let parts = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            guard (parts.first.map(String.init) ?? url) == base else { continue }
            if first == nil { first = entry }
            if parts.count < 2 || parts[1].isEmpty, wholeFile == nil { wholeFile = entry }
        }
        return wholeFile ?? first
    }

    /// "~1 h 12 min left" at `progress`, from how fast this reader has read — or, a book they have been listening
    /// to, how fast the voice reads it at the speed set now. Nil without enough history.
    func timeLeftText(at progress: Double) -> String? {
        ReadingPace.bookMinutesLeft(ReadingLog.shared.sessions, bookID: book.id, progress: progress,
                                    voiceRate: settings.speechRate)
            .map { ReadingPace.label(minutesLeft: $0) }
    }

    // MARK: - Search

    func search(_ query: String) {
        searchTask?.cancel()
        // one search at a time owns the spinner and the list: an older one finishing late must not touch either
        searchGeneration += 1
        let generation = searchGeneration
        let q = query.trimmingCharacters(in: .whitespaces)
        searchFailed = false
        if q != searchedQuery { searchHitIndex = nil }
        guard let publication, !q.isEmpty else {
            searchResults = []
            searchedQuery = ""
            searchInFlight = false
            return
        }
        searchInFlight = true
        searchTask = Task { @MainActor in
            defer { if generation == searchGeneration { searchInFlight = false } }
            switch await publication.search(query: q) {
            case let .success(iterator):
                var found: [Locator] = []
                // LocatorCollections stream in pages; cap so a common word in a
                // huge book doesn't produce an unbounded list.
                while let page = try? await iterator.next().get() {
                    if Task.isCancelled { return }
                    found.append(contentsOf: page.locators)
                    if found.count >= 200 { break }
                }
                guard generation == searchGeneration, !Task.isCancelled else { return }
                searchResults = found
                searchedQuery = q
            case .failure:
                guard generation == searchGeneration, !Task.isCancelled else { return }
                searchResults = []
                searchFailed = true
            }
        }
    }

    func applySettings() {
        // whichever way the voice was changed (the Reading sheet, the read-aloud bar, a voice that failed),
        // the speed has to be one the new voice can do
        let fitted = settings.fittedSpeechRate
        if fitted != settings.speechRate { settings.speechRate = fitted }
        saveSettings()
        (navigator as? EPUBNavigatorViewController)?
            .submitPreferences(pagePreferences)
        (navigator as? PDFNavigatorViewController)?
            .submitPreferences(activeSettings.pdfPreferences)
        if settings.bionic != bionicApplied {
            bionicApplied = settings.bionic
            let command = BionicReading.command(on: settings.bionic)
            Task { _ = await (navigator as? EPUBNavigatorViewController)?.evaluateJavaScript(command) }
        }
        applyCustomFont()
        directionalAdapter?.pointerPolicy.horizontalEdgeThresholdPercent = settings.tapZone.percent
        directionalAdapter?.pointerPolicy.minimumHorizontalEdgeSize = settings.tapZone.minimumEdge
        directionalAdapter?.animatedTransition = settings.pageTurn == .slide || settings.scroll
        readAloud?.setRate(settings.speechRate)
        readAloud?.setVoice(settings.voiceIdentifier)
        readAloud?.setHighlights(settings.highlights)
        // a schedule set, or its window moved, lights the page at once when the reader is inside it
        refreshNightLight()
    }

    // MARK: - This book's own look

    /// Keep the look this book has now to itself: from here on what is changed in the Reading sheet is saved with the
    /// book, and every other book keeps the shared look it had.
    func keepLookForThisBook() {
        guard !usesOwnLook else { return }
        usesOwnLook = true
        BookLooks.set(settings, for: book.id)
        Log.event("reader", "“\(book.title)” keeps its own look")
    }

    /// Back on the shared look: the book's own is forgotten, and the shared settings are taken up at once. (An
    /// audiobook's speed is its own, kept by `AudioPlayer` on the audiobook — the reader never opens one.)
    func resetLook() {
        guard usesOwnLook else { return }
        usesOwnLook = false
        BookLooks.clear(for: book.id)
        settings = ReaderSettings.load()
        applySettings()
        Log.event("reader", "“\(book.title)” is back on the shared look")
    }

    /// Writes the settings where they belong: with the book while it keeps a look of its own, else for every book.
    private func saveSettings() {
        if usesOwnLook {
            BookLooks.set(settings, for: book.id)
        } else {
            settings.save()
        }
    }

    // MARK: - Laying the pages out again

    /// A font the reader brought in after this book was opened is not in the navigator's declarations, which are
    /// fixed when it is built: the page in front gets its `@font-face` by script, a chapter's web view built after it
    /// gets it at load (`setupUserScripts`), and one already loaded beside it gets it when it comes into view
    /// (`injectFonts`).
    private func applyCustomFont() {
        guard let family = settings.font.customFamily,
              !declaredFonts.contains(family),
              injectedFonts[family] == nil,
              let font = CustomFonts.shared.font(family: family),
              let script = CustomFonts.shared.styleScript(for: font)
        else { return }
        injectedFonts[family] = script
        Task { _ = await (navigator as? EPUBNavigatorViewController)?.evaluateJavaScript(script) }
    }

    /// Gives the page in front every font brought in while the book is open: a chapter's web view may have been
    /// loaded beside the old one before the font came in. A script leaves a page that already has its font alone.
    private func injectFonts() {
        guard !injectedFonts.isEmpty, let epub = navigator as? EPUBNavigatorViewController else { return }
        let scripts = Array(injectedFonts.values)
        Task { for script in scripts { _ = await epub.evaluateJavaScript(script) } }
    }

    /// Whether `fit` has been flipped to make Readium lay its pages out again (see `reloadPages`). Kept, so the
    /// next change of any setting does not flip it back and lay them out a second time.
    private var pagesFlipped = false

    /// The reader's settings as Readium takes them — with `fit` as `reloadPages` left it.
    private var pagePreferences: EPUBPreferences {
        var preferences = activeSettings.epubPreferences
        if pagesFlipped { preferences.fit = .width }
        return preferences
    }

    /// The page stopped following the voice and will not be turned: a move Readium's navigator began never finished
    /// (it then refuses every later one), or a web view stopped answering — blank pages, and a page that is not turned
    /// for minutes. Readium lays its pages out again — dropping whatever it was in the middle of, and keeping the place
    /// — whenever a layout preference changes, and `fit` is one that only matters to fixed-layout books, so flipping
    /// it changes nothing the reader sees but the pages being made again.
    func reloadPages() {
        guard let epub = navigator as? EPUBNavigatorViewController, phase == .ready, !curling else { return }
        pagesFlipped.toggle()
        Log.event("reader", "laying the pages out again")
        epub.submitPreferences(pagePreferences)
        refreshAwakeSoon()
    }

    // MARK: - Highlights

    /// Send the selected passage to BookMaster as a quote on this book.
    private func quoteSelection() {
        guard let picked = takeSelection() else { return }
        quote(picked)
    }

    private func quote(_ picked: Locator) {
        guard let text = picked.text.highlight?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return }
        let ref = book.bookMasterRef
        let progression = picked.locations.totalProgression
        Task {
            let ok = await BookMaster.shared.postQuote(ref: ref, content: text, percent: progression)
            notice = ok.message
        }
    }

    /// "Save Word" in the selection menu — the word and the line around it, kept with the book.
    private func saveWordSelection() {
        guard let picked = takeSelection() else { return }
        saveWord(picked)
    }

    private func saveWord(_ picked: Locator) {
        let text = picked.text
        guard let word = SavedWord.clean(text.highlight ?? "") else {
            notice = "Select a word or a short phrase to save"
            return
        }
        if book.words.contains(where: { $0.word.localizedCaseInsensitiveCompare(word) == .orderedSame }) {
            notice = "“\(word)” is already saved"
            return
        }
        let saved = SavedWord(
            word: word,
            context: SavedWord.context(before: text.before, word: word, after: text.after),
            chapter: chapterTitle(for: picked)
        )
        book.words.append(saved)
        flushSave()
        notice = "Saved “\(word)”"
        // its definition, kept with it — on the book this reader holds, so its next save doesn't undo it
        Task { [weak self] in
            guard let definition = await WordDefinitions.lookUp(word),
                  let self, let i = self.book.words.firstIndex(where: { $0.id == saved.id })
            else { return }
            self.book.words[i].definition = definition
            self.scheduleSave()
        }
    }

    /// "Highlight" in the selection menu — stores the locator, notes where in the
    /// book it was, and repaints.
    private func highlightSelection() {
        guard let selectable = navigator as? SelectableNavigator,
              let selection = selectable.currentSelection,
              let json = try? selection.locator.jsonString()
        else { return }
        let made = Highlight(
            locatorJSON: json,
            text: selection.locator.text.highlight ?? "",
            chapter: chapterTitle(for: selection.locator),
            progression: selection.locator.locations.totalProgression
        )
        book.highlights.append(made)
        applyHighlights()
        selectable.clearSelection()
        flushSave()
        autoQuote(made)
    }

    /// "Read Aloud" in the selection menu — the voice starts at the selected passage.
    private func readAloudSelection() {
        guard let start = takeSelection() else { return }
        speakFrom(start)
    }

    private func speakFrom(_ start: Locator) {
        if let readAloud {
            readAloud.start(from: start)
        } else {
            startReadAloud(from: start)
        }
    }

    /// "Look Up" in the selection menu — the system dictionary on the selected words.
    private func lookUpSelection() {
        guard let selectable = navigator as? SelectableNavigator,
              let selection = selectable.currentSelection,
              let term = selection.locator.text.highlight?.trimmingCharacters(in: .whitespacesAndNewlines),
              !term.isEmpty,
              let container = navigatorController
        else { return }
        container.present(UIReferenceLibraryViewController(term: term), animated: true)
    }

    /// "Pronounce" in the selection menu — teach the voice how to say the selected word. What it knew already is
    /// what the sheet starts from; a new one is for this book until the toggle says every book.
    private func pronounceSelection() {
        guard let picked = takeSelection() else { return }
        pronounce(picked)
    }

    private func pronounce(_ locator: Locator) {
        let picked = locator.text.highlight ?? ""
        guard let word = Pronunciations.cleaned(picked) else {
            notice = "Select a word or a name to teach the voice"
            return
        }
        pronouncing = PronunciationStore.shared.entry(for: word, book: book.id)
            ?? Pronunciation(written: word, said: "", bookID: book.id)
    }

    /// "Who's This?" in the selection menu — the name, asked about in a sheet (`WhoSheet`).
    private func whoSelection() {
        guard let picked = takeSelection() else { return }
        askWho(picked)
    }

    private func askWho(_ locator: Locator) {
        let picked = (locator.text.highlight ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name = Pronunciations.cleaned(picked) else {
            notice = "Select a name to ask about"
            return
        }
        askingWho = WhoQuestion(name: name)
    }

    /// The selection, taken off the page: what it was, and the page no longer showing it.
    private func takeSelection() -> Locator? {
        guard let selectable = navigator as? SelectableNavigator,
              let selection = selectable.currentSelection
        else { return nil }
        selectable.clearSelection()
        return selection.locator
    }

    // MARK: More… on a selection

    /// The less used things to do with a selection, in a sheet ("More…" in the selection menu): the selection's
    /// menu has room for Highlight and iOS's own (Copy, Look Up, Translate, Share) without paging.
    struct PickedText: Identifiable {
        let id = UUID()
        let locator: Locator
        var text: String { (locator.text.highlight ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        /// A word or a short name — what saving, teaching the voice and "who's this" are for.
        var isWord: Bool { Pronunciations.cleaned(text) != nil }
    }

    enum SelectionChoice {
        case saveWord, readAloud, pronounce, who, quote
    }

    @Published var picked: PickedText?

    private func moreSelection() {
        guard let locator = takeSelection() else { return }
        picked = PickedText(locator: locator)
    }

    /// One of the sheet's choices, on the text it was opened with — after the sheet is down, for those that open
    /// one of their own.
    func act(_ choice: SelectionChoice, on picked: PickedText) {
        self.picked = nil
        let locator = picked.locator
        switch choice {
        case .saveWord: saveWord(locator)
        case .readAloud: speakFrom(locator)
        case .quote: quote(locator)
        case .pronounce, .who:
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                if choice == .pronounce { self?.pronounce(locator) } else { self?.askWho(locator) }
            }
        }
    }

    /// The book up to the reader's place, for the on-device model (`StoryTeller`): each chapter of the reading
    /// order before it whole, the one the reader is in cut at their place, with the contents' name for each — and
    /// those with next to no text, and the front of the book (a contents page, a dedication, the copyright page),
    /// left out. Nothing past the place is read.
    func textSoFar() async -> [StoryChapter] {
        guard let publication, let here = navigator?.currentLocation ?? currentLocator else { return [] }
        let order = publication.readingOrder
        guard let at = order.firstIndex(where: { $0.url().isEquivalentTo(here.href) }) else { return [] }
        // each file's name from the contents, the first entry that points into it
        func flatten(_ links: [ReadiumShared.Link]) -> [ReadiumShared.Link] { links.flatMap { [$0] + flatten($0.children) } }
        let entries = flatten(toc)
        var chapters: [StoryChapter] = []
        for i in 0 ... at {
            let link = order[i]
            guard let resource = publication.get(link), let data = try? await resource.read().get() else { continue }
            let title = entries.first { $0.url().removingFragment().isEquivalentTo(link.url()) }?.title
                ?? link.title ?? "Section \(i + 1)"
            let href = link.url().string
            let cut: Double? = i == at ? (here.locations.progression ?? 0) : nil
            // Made per chapter, off the main thread, keeping only the text: holding every chapter's HTML until the
            // end is the whole book in memory at once, which a big anthology does not survive (it was collected as
            // Data first and converted afterwards).
            guard let chapter = await Task.detached(operation: { () -> StoryChapter? in
                var text = BookText.plain(fromHTML: String(decoding: data, as: UTF8.self))
                if let cut { text = StoryRecap.upTo(cut, of: text) }
                text = StoryRecap.story(in: text)
                guard text.count >= 200 || cut != nil, !text.isEmpty,
                      !StoryRecap.isFrontMatter(title: title, text: text) else { return nil }
                return StoryChapter(href: href, title: title, text: text, partial: cut != nil)
            }).value else { continue }
            chapters.append(chapter)
        }
        return chapters
    }

    /// A chapter of The Story So Far, tapped: the book goes to the start of that file (`StoryChapter.href`).
    func goToChapter(href: String) {
        guard let link = publication?.readingOrder.first(where: { $0.url().string == href }) else { return }
        go(to: link)
    }

    /// With "Send new highlights as quotes" on, a new highlight goes to BookMaster as well — once. A passage
    /// that could not be sent stays unmarked, so it is not mistaken for sent.
    private func autoQuote(_ highlight: Highlight) {
        let text = highlight.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AppPrefs.quotesAutoSend, BookMaster.shared.isLinked, !text.isEmpty else { return }
        let ref = book.bookMasterRef
        Task {
            let result = await BookMaster.shared.postQuote(ref: ref, content: text, percent: highlight.progression)
            if result != .failed { markQuoted(highlight.id) }
        }
    }

    private func markQuoted(_ id: UUID) {
        guard let i = book.highlights.firstIndex(where: { $0.id == id }) else { return }
        book.highlights[i].quoted = true
        flushSave()
    }

    func removeHighlight(_ highlight: Highlight) {
        book.highlights.removeAll { $0.id == highlight.id }
        if editingHighlight?.id == highlight.id { editingHighlight = nil }
        offerUndo(.highlight(highlight))
        applyHighlights()
        flushSave()
    }

    // MARK: - Undo

    /// A highlight or a bookmark just taken away, and the way back: the reader's undo note (`ReaderView`) offers
    /// Undo for a few seconds, then the deletion stands.
    struct Removal: Identifiable {
        enum Item {
            case highlight(Highlight)
            case bookmark(Bookmark)
        }

        let id = UUID()
        let item: Item

        /// What the note says, the way a removed sitting's does.
        var line: String {
            switch item {
            case .highlight: return "Highlight removed"
            case .bookmark: return "Bookmark removed"
            }
        }

        /// The symbol beside it.
        var symbol: String {
            switch item {
            case .highlight: return "highlighter"
            case .bookmark: return "bookmark"
            }
        }
    }

    /// The highlight or bookmark whose Undo is offered, for the few seconds it is; nil when there is none.
    @Published private(set) var undoable: Removal?

    /// Remember what was just taken away, and say so to VoiceOver — once, wherever the note is drawn.
    private func offerUndo(_ item: Removal.Item) {
        let removal = Removal(item: item)
        undoable = removal
        AccessibilityNotification.Announcement("\(removal.line). Undo is available.").post()
    }

    /// Undo: the highlight or bookmark goes back into the book exactly as it was — a highlight with its colour, note,
    /// chapter and place, a bookmark with its title, place and date — and is written at once; a highlight is painted
    /// on the page again.
    func undoRemoval() {
        guard let removal = undoable else { return }
        undoable = nil
        switch removal.item {
        case let .highlight(highlight):
            if !book.highlights.contains(where: { $0.id == highlight.id }) { book.highlights.append(highlight) }
            applyHighlights()
            Log.event("reader", "the highlight is back")
        case let .bookmark(bookmark):
            if !book.bookmarks.contains(where: { $0.id == bookmark.id }) { book.bookmarks.append(bookmark) }
            isCurrentLocationBookmarked = currentLocator.map { self.bookmark(matching: $0) != nil } ?? false
            Log.event("reader", "the bookmark is back")
        }
        flushSave()
    }

    /// The Undo has gone: the deletion stands.
    func finishRemoval() { undoable = nil }

    func goToHighlight(_ highlight: Highlight) {
        guard let locator = try? Locator(jsonString: highlight.locatorJSON) else { return }
        go(to: locator)
    }

    /// A tap on a highlight in the page opens its editor.
    private func highlightActivated(_ decorationID: String) {
        let prefix = "user-highlight-"
        guard decorationID.hasPrefix(prefix),
              let id = UUID(uuidString: String(decorationID.dropFirst(prefix.count))),
              let highlight = book.highlights.first(where: { $0.id == id })
        else { return }
        editingHighlight = highlight
    }

    /// Save a highlight's colour and note from the editor.
    func updateHighlight(_ id: UUID, color: HighlightColor, note: String) {
        guard let i = book.highlights.firstIndex(where: { $0.id == id }) else { return }
        book.highlights[i].color = color == .standard ? nil : color.rawValue
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        book.highlights[i].note = trimmed.isEmpty ? nil : trimmed
        applyHighlights()
        flushSave()
    }

    /// Send a highlight to BookMaster as a quote.
    /// Returns the result's message, for the editor sheet to show inline (an alert can't present over a sheet).
    func quoteHighlight(_ highlight: Highlight) async -> BookMaster.QuoteDelivery? {
        let text = highlight.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let result = await BookMaster.shared.postQuote(ref: book.bookMasterRef, content: text, percent: highlight.progression)
        if result != .failed { markQuoted(highlight.id) }
        return result
    }

    /// The book's highlights and notes as Markdown.
    func highlightsMarkdown() -> String {
        HighlightExport.markdown(title: book.title, author: book.author, highlights: book.highlights)
    }

    /// The Markdown written to a temporary file, for the share sheet.
    func highlightsFile() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(HighlightExport.fileName(for: book.title))
        do {
            try highlightsMarkdown().write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Re-applies every saved highlight to the document (the decorations group
    /// is replaced wholesale — same pattern as the read-aloud highlight).
    private func applyHighlights() {
        guard let decorable = navigator as? DecorableNavigator else { return }
        let decorations: [Decoration] = book.highlights.compactMap { h in
            guard let locator = try? Locator(jsonString: h.locatorJSON) else { return nil }
            return Decoration(
                id: "user-highlight-\(h.id.uuidString)",
                locator: locator,
                style: .highlight(tint: HighlightColor(saved: h.color).uiColor)
            )
        }
        decorable.apply(decorations: decorations, in: Self.highlightGroup)
    }

    // MARK: - Read aloud

    func toggleReadAloud() {
        if let readAloud {
            readAloud.playPause()
        } else {
            startReadAloud()
        }
    }

    private func startReadAloud(from start: Locator? = nil) {
        // the voice turns the pages now
        stopHandsFree()
        // one voice: a book still being read aloud with its reader left gives way
        ReadAloudHost.shared.show(self)
        guard let publication, let navigator,
              let readAloud = ReadAloud(
                  publication: publication,
                  navigator: navigator,
                  settings: settings,
                  displayTitle: book.title,
                  displayAuthor: book.author
              )
        else { return }
        readAloud.onError = { [weak self] message in self?.notice = message }
        // whose voice it is: a voice that outlives its reader is found (and taken over) by the next reader of the book
        readAloud.owner = self
        readAloud.bookID = book.id
        // the page was moved to the voice after waking: the web views are asked to paint it again as they wake
        readAloud.onPageCaughtUp = { [weak self] in self?.refreshAwakeSoon() }
        readAloud.onPageStuck = { [weak self] in self?.reloadPages() }
        // a session that ends itself (sleep timer, repeated failures) must not leave a dead one here
        readAloud.onStopped = { [weak self, weak readAloud] in
            guard let self, let readAloud, self.readAloud === readAloud else { return }
            self.readAloud = nil
            ReadAloudHost.shared.narrationEnded(self)
        }
        readAloud.onNarrated = { [weak self, weak readAloud] locator in
            guard let self, let readAloud, self.readAloud === readAloud else { return }
            self.narrated(to: locator)
        }
        // the voice's stretches go with the sitting they were spoken in (none open: nothing to add them to)
        readAloud.onSpoke = { [weak self, weak readAloud] seconds, rate, from, to in
            guard let self, let readAloud, self.readAloud === readAloud, self.sessionStart != nil else { return }
            self.voice.spoke(seconds: seconds, rate: rate, from: from, to: to)
        }
        // "sleep at the end of the chapter" knows its chapter through the reader's contents
        readAloud.chapterID = { [weak self] locator in self?.chapterEntry(for: locator)?.id }
        readAloud.onVoiceFallback = { [weak self] in
            guard let self else { return }
            settings.voiceIdentifier = nil
            saveSettings()
            notice = "That voice can't play — switched to the automatic voice."
            Log.error("readaloud", "chosen voice failed — fell back to automatic")
        }
        self.readAloud = readAloud
        let voice = settings.voiceIdentifier ?? "auto"
        Log.event("readaloud", "started — voice \(voice), rate \(settings.speechRate)")
        if let start {
            readAloud.start(from: start)
        } else {
            readAloud.start()
        }
    }

    /// The voice's own `stop` ends the session (`onStopped` clears `readAloud` and lets the host go).
    func stopReadAloud() {
        guard let readAloud else { return }
        readAloud.stop()
        if self.readAloud === readAloud { self.readAloud = nil }   // a stop that reported nothing back
    }

    // MARK: - Read aloud with the reader away (`ReadAloudHost`)

    /// The reader is in front: the voice marks and follows the page again, catching it up first.
    /// The repaint kick covers the path .active misses — the app was resumed with this reader away
    /// (its strip on another tab), so its webview may have gone stale while nobody looked at it.
    func readerShown() {
        // what the log needs to tell, after the fact, whether the controls knew the voice was going
        let mine: String = readAloud.map { $0.isPlaying ? "speaking" : "not speaking" } ?? "none"
        Log.event("readaloud", "reader in front — its voice: \(mine); the app's: \(ReadAloud.summary)")
        adoptStray()
        readAloud?.setOnScreen(true)
        #if DEBUG
        // CI's background-and-back run (Tools/simulator-shots.sh, 69): the controls must now know what the app's
        // voice is doing — a voice speaking that the reader called its own "none" was the second voice started over it
        let after: String = readAloud.map { $0.isPlaying ? "speaking" : "paused" } ?? "none"
        NSLog("PTInFront mine=%@ app=%@", after, ReadAloud.summary)
        #endif
        if let place = catchUpOnWake, readAloud == nil {
            catchUpOnWake = nil
            catchUp(to: place)
        }
        // opened again at a place (a highlight in the hub, the other version's page) while already open: `open()`
        // only takes a request once, so an open reader takes it here
        if phase == .ready, let publication, let requested = OpenAt.take(for: book.id) {
            Task { @MainActor [weak self] in
                guard let place = await Self.resolve(requested, in: publication), let self else { return }
                if self.readAloud != nil { self.stopReadAloud() }
                self.go(to: place)
            }
        }
        refreshAwake()
        refreshAwakeSoon()
    }

    /// A voice is still going that no reader owns: its reader went (a view torn down while it spoke, with the phone
    /// locked) and nothing shows it, so the controls offered to start one — and a second began over it. This reader
    /// takes it over: it is stopped, and begun again from the sentence it was on if it is this book's and speaking.
    private func adoptStray() {
        guard phase == .ready, readAloud == nil, let stray = ReadAloud.stray else { return }
        let place = stray.sentence
        let speaking = stray.isPlaying
        let ours = stray.bookID == book.id
        let state = speaking ? "speaking" : "paused"
        let whose = ours ? "" : " (another book's)"
        Log.event("readaloud", "a voice with no reader was still \(state)\(whose) — stopped")
        stray.stop()
        guard ours, speaking, let place else { return }
        startReadAloud(from: place)
    }

    /// Where a voice that ended in the background stopped: the page goes there once the app is in front.
    private var catchUpOnWake: Locator?

    /// The reader was left with the voice still going: nothing is chased or painted until it is back.
    func readerHidden() { readAloud?.setOnScreen(false) }

    /// The narration of a book whose reader was away has ended: its place and its sitting are written down now.
    /// The write is drained as well — this runs while the app may already be suspended-bound in the
    /// background (a sleep timer or the book's end), where no scene-phase handler will flush it after.
    /// In front the writer's own queue lands it in a blink, so the wait is not paid there.
    func readerLetGo() {
        saveTask?.cancel()
        saveTask = nil
        writeReading()
        if UIApplication.shared.applicationState != .active { library.flushSaves() }
        endSession()
        // the voice read the book to its end with the reader away: there is no leaving of the reader to ask on
        if finishedHere { IntentRouter.shared.request = .bookFinished(book.id) }
    }

    /// Read-aloud's place: where the voice is, is where the reader is — saved, and told to
    /// BookMaster as a page turn would be, and kept ahead of the page until the page reaches it.
    func narrated(to locator: Locator) {
        // a report that outlived its own session (a delegate call queued before the stop)
        // must not take the place back — the catch-up page has it
        guard readAloud != nil else { return }
        closeIdleSitting()
        currentLocator = locator
        narrationAhead = locator
        lastActivityAt = Date()
        if let json = try? locator.jsonString() { book.locatorJSON = json }
        if let progression = locator.locations.totalProgression, progression.isFinite {
            book.progression = shareRead(progression)
        }
        let entry = chapterEntry(for: locator)
        chapterTitle = entry?.link.title
        currentChapterID = entry?.id
        scheduleSaveForVoice()
        beginSession()
        reading.moved(to: locator.locations.totalProgression)
        pushProgress(every: Self.voiceProgressEvery)
        #if DEBUG
        NSLog("PTNarrated %@ %.4f", entry?.link.title ?? "?", locator.locations.totalProgression ?? -1)
        #endif
    }

    /// The speeds the bar's menu offers — the same steps a tap on its speed has cycled through, in order.
    var rateSteps: [Double] {
        SpeechRateMap.cycle(neural: settings.voiceIdentifier.map { NeuralVoice.key(fromID: $0) != nil } ?? false)
    }

    func goToFootnote(_ note: Footnote) {
        footnote = nil
        go(to: note.link)
    }

    /// Persist the position soon-ish rather than instantly, and immediately
    /// when the reader is going away (called from ReaderView.onDisappear).
    private func scheduleSave() {
        saveTask?.cancel()
        savesForVoice = false
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            saveTask = nil
            writeReading()
        }
    }

    /// The voice has moved on a sentence: the place is written within twenty seconds, not after every sentence —
    /// a write is the whole catalogue encoded and the library told, and an hour of listening was a thousand of
    /// them. Whatever ends the listening (a pause, the reader or the app going away) writes at once.
    private func scheduleSaveForVoice() {
        guard saveTask == nil else { return }
        savesForVoice = true
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled else { return }
            saveTask = nil
            savesForVoice = false
            writeReading()
        }
    }

    /// Write the place to disk now. Called when the reader or the app is
    /// going away — also snapshots the navigator's own location, so a turn
    /// whose callback never landed isn't the page that is lost.
    func flushSave() {
        saveTask?.cancel()
        saveTask = nil
        // only a place the navigator never reported: one it did is in `book` already, or was overruled on purpose
        // (Mark as Finished elsewhere keeps the page but not its progression)
        if !curling, narrationAhead == nil, let locator = navigator?.currentLocation, locator != currentLocator {
            // a locator that won't encode (a non-finite progression from a
            // half-reloaded page) keeps the last good place rather than
            // wiping it — and NaN in progression would fail the whole
            // catalogue write, not just this field
            if let json = try? locator.jsonString() { book.locatorJSON = json }
            if let prog = locator.locations.totalProgression, prog.isFinite {
                book.progression = shareRead(prog)
            }
        }
        writeReading()
    }

    /// Locking the screen can leave the page's webview holding a stale
    /// compositing surface — the app wakes fine but the page stays blank
    /// until something forces the remote layer to re-present. A killed web
    /// process is already healed by the navigator itself; this covers the
    /// surviving-but-stale case. Harmless when nothing went stale.
    func refreshAwake() {
        guard let view = navigatorController?.view else { return }
        Self.repaintWebViews(in: view)
    }

    /// The web views wake a little after the app does, and a repaint asked of one that is still waking is lost: asked
    /// again as they come up.
    func refreshAwakeSoon() {
        for delay in [0.35, 1.2] as [Double] {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                self?.refreshAwake()
            }
        }
    }

    /// A page's photograph laid over it for the time the app is asleep: a web view
    /// killed in the background re-renders on wake and blanks for a moment — the
    /// cover hides that. It comes off when the page next reports a place
    /// (`locationDidChange` → what it uncovers is the page painted), or when the
    /// wake's hold gives up waiting — a stale surface reports nothing and only the
    /// repaint was needed.
    private var coverHold: Task<Void, Never>?

    /// `.inactive`: photograph the page over itself before the screen can freeze it.
    func sleepCover(_ on: Bool) {
        coverHold?.cancel()
        coverHold = nil
        let container = navigatorController as? ReaderContainerViewController
        if on {
            container?.showSleepCover()
        } else {
            container?.hideSleepCover()
        }
    }

    /// `.active`: hold the cover a beat for the page to report a place — a reloaded one does, a merely-stale one
    /// does not and only needed the repaint `readerShown` gives it. The cover always comes off.
    func wakeFromSleep() {
        coverHold?.cancel()
        coverHold = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.sleepCover(false)
        }
    }

    /// Ask every webview under `view` to re-commit its remote layer: the same
    /// offset again (a commit round-trip), a display pass, and a half-point
    /// geometry nudge. All invisible — the frame is restored within the tick.
    private static func repaintWebViews(in view: UIView) {
        if let webView = view as? WKWebView {
            webView.scrollView.setContentOffset(webView.scrollView.contentOffset, animated: false)
            webView.setNeedsDisplay()
            let frame = webView.frame
            webView.frame.size.width += 0.5
            webView.frame = frame
        }
        view.setNeedsLayout()
        view.subviews.forEach(repaintWebViews)
    }

    /// A new sitting begins now, from wherever the book is open.
    func beginSession() {
        closeIdleSitting()
        if sessionStart == nil, let p = book.progression {
            sessionStart = (Date(), p)
            lastActivityAt = Date()
            reading.restart(at: p)
            voice = VoiceTally()
        }
    }

    /// Tell BookMaster how far this sitting got — called when the reader is
    /// left or the app goes to the background, not on every save. The pages
    /// counted are the ones turned to, not the distance between where the
    /// sitting began and ended: jumping from 10% to 50% and closing the book
    /// is not 40% read. A peek that read under half a percent is not a session.
    func endSession() {
        guard let start = sessionStart else { return }
        sessionStart = nil
        // a book removed while it was open: no sitting to log, no place to tell BookMaster
        guard library.books.contains(where: { $0.id == book.id }) else { return }
        let end = book.progression ?? start.progression
        let span = min(reading.span, 1)
        let reported = reading.reportable(end)
        reading.restart(at: nil)
        let listened = voice
        voice = VoiceTally()
        let endedAt = max(min(Date(), lastActivityAt.addingTimeInterval(300)), start.at)
        let minutes = endedAt.timeIntervalSince(start.at) / 60
        let moved = span * 100 >= 0.5
        // the local log keeps any real sitting — time spent, even where it hardly moved the page
        if moved || minutes >= 2 {
            // stamped when the reading stopped, not now: a sitting closed by the next morning's page turn
            // (`closeIdleSitting`) belongs to the night it was read
            ReadingLog.shared.record(book: book, minutes: minutes, from: max(end - span, 0), to: end, audio: false,
                                     voice: listened, at: endedAt)
        }
        let ref = book.bookMasterRef
        let key = book.id.uuidString
        Task { [weak self] in
            // wherever the book was left, however it got there
            await BookMaster.shared.syncProgress(
                bookKey: key, ref: ref, percent: reported, isAudio: false, force: true,
                pinned: { [weak self] id in self?.pin(id) })
        }
        // its own task: both are written to the queue before they are sent, but the sitting must not wait
        // on the position's round trip — a phone locked on a slow link is suspended in the middle of it
        guard moved else { return }
        Task {
            await BookMaster.shared.syncSession(
                ref: ref, percentStart: max(reported - span, 0), percentEnd: reported,
                minutes: minutes, at: endedAt)
        }
    }

    /// More than five minutes since the last page turn or sentence: the sitting ended then (a book left open on a
    /// table, narration paused and come back to), and what comes next is a new one. Called before anything counts as
    /// activity — a sitting kept open across the gap counted all of it once the next page was turned.
    private func closeIdleSitting() {
        guard sessionStart != nil, Date().timeIntervalSince(lastActivityAt) > 300 else { return }
        endSession()
    }

    private func pin(_ id: String) {
        guard book.bookmasterId != id else { return }
        book.bookmasterId = id
        library.updateBookMaster(book.id) { $0.bookmasterId = id }
    }
}

// MARK: - Navigator delegates

extension ReaderModel: EPUBNavigatorDelegate, PDFNavigatorDelegate {
    /// Every chapter's web view gets the bionic-reading script, started on or off as the reader has it, and the
    /// fonts brought in since the book was opened (each web view has its own scripts: Readium asks for them per view).
    func navigator(_ navigator: EPUBNavigatorViewController, setupUserScripts userContentController: WKUserContentController) {
        userContentController.addUserScript(WKUserScript(
            source: BionicReading.script(startOn: settings.bionic),
            injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        for script in injectedFonts.values {
            userContentController.addUserScript(WKUserScript(
                source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        }
    }

    /// What is on the page, top to bottom: the end of the story there, read to and not jumped to, finishes the book;
    /// a page that is all back matter asks about it at once.
    func navigator(_ navigator: any ViewportObservingNavigator, viewportDidChange viewport: NavigatorViewport?) {
        guard let viewport, !curling, readAloud?.onScreen != false else { return }
        lastViewport = viewport
        guard BookEnding.showsEnd(visibleUpTo: viewport.progression.upperBound, storyEnd: storyEnd) else { return }
        // a peek at the last page from the scrubber is not reading it (a turn forward from it is, `pageIsTurning`)
        if !endReached, reading.reachedByJump { return }
        reachedEnd()
        if let storyEnd, viewport.progression.lowerBound >= storyEnd - 0.0005 { offerFinish() }
    }

    func navigator(_ navigator: Navigator, didJumpTo locator: Locator) {
        guard !curling else { return }   // the curl's own silent move
        recordJump(to: locator)
        noteJump()
    }

    /// A footnote or endnote reference: show the note in a sheet instead of
    /// jumping to the end of the chapter and losing the place.
    func navigator(_ navigator: Navigator, shouldNavigateToNoteAt link: ReadiumShared.Link, content: String, referrer: String?) -> Bool {
        let text = BookText.plain(fromHTML: content).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return true }   // nothing to show — follow the link as usual
        let label = referrer.map { BookText.plain(fromHTML: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
        footnote = Footnote(text: text, label: (label?.isEmpty ?? true) ? nil : label, link: link)
        return false
    }

    func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
        guard !curling else { return }   // the curl replays it on commit
        // the reader is away with the voice going on: the page behind it is stale, whatever it reports
        guard readAloud?.onScreen != false else { return }
        // the page painted in front — a wake's cover has done its job (a report from behind the lock screen is not
        // a painted page, and took the cover off before the unlock)
        if UIApplication.shared.applicationState == .active { sleepCover(false) }
        closeIdleSitting()
        previousLocator = currentLocator
        currentLocator = locator
        lastActivityAt = Date()
        // into another chapter: its web view may have been loaded before a font was brought in
        if !(previousLocator?.href.isEquivalentTo(locator.href) ?? false) { injectFonts() }
        // how much of the book a page is, for the hands-free turner: a step within one chapter
        if let before = previousLocator, before.href.isEquivalentTo(locator.href),
           let from = before.locations.totalProgression, let to = locator.locations.totalProgression {
            pageSteps = HandsFreePace.noting(to - from, in: pageSteps)
        }
        // a page the reader turned (or a page laid out again) while the turner runs: its full time starts now
        if handsFree != nil, Date().timeIntervalSince(lastHandsFreeTurn) > 1.5 { scheduleHandsFree() }
        // While the voice holds the place, a page still catching up — or a webview reloaded
        // to where it was when the screen locked — must not pull the saved place back with it.
        // One at or past the narrated spot may take it.
        let caughtUp = NarrationLead.caughtUp(
            reported: locator.locations.totalProgression,
            narrated: narrationAhead?.locations.totalProgression)
        if caughtUp {
            narrationAhead = nil   // the page is where the voice was, or the reader moved past it
            if let json = try? locator.jsonString() { book.locatorJSON = json }
            if let prog = locator.locations.totalProgression, prog.isFinite {
                book.progression = shareRead(prog)
            }
            // reading on from where a jump landed lets the way back go
            if history.back != nil { history.readOn(to: locator.locations.totalProgression ?? book.progression ?? 0) }
            reading.moved(to: locator.locations.totalProgression)
            let entry = chapterEntry(for: locator)
            chapterTitle = entry?.link.title
            currentChapterID = entry?.id
        }
        isCurrentLocationBookmarked = bookmark(matching: locator) != nil
        scheduleSave()
        beginSession()
        pushProgress()
    }

    /// Tell BookMaster how far the book has got, when that has changed enough to be worth a call — at most every
    /// `interval` seconds.
    fileprivate func pushProgress(every interval: TimeInterval = 30) {
        let ref = book.bookMasterRef
        let key = book.id.uuidString
        let progression = reading.reportable(book.progression ?? 0)
        // the push's own dedup still decides inside the task; this just skips
        // paying for a task the dedup would only throw away
        if BookMaster.shared.wantsProgress(bookKey: key, percent: progression, every: interval) {
            Task { [weak self] in
                await BookMaster.shared.syncProgress(
                    bookKey: key, ref: ref, percent: progression, isAudio: false, every: interval,
                    pinned: { [weak self] id in self?.pin(id) })
            }
        }
    }

    /// While a voice reads, the place moves every few seconds, and a push every half minute woke the radio for the
    /// whole of a listen behind the lock. The place goes to BookMaster when the voice pauses (`readAloud`'s playing
    /// sink) and when the listening ends (`endSession` forces it); this is the net for what neither catches — iOS
    /// ending the app in the middle of a long listen — and lets a reading partner see the place move meanwhile.
    private static let voiceProgressEvery: TimeInterval = 900

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        Log.error("reader", "navigator error: \(error)")
        notice = "This action isn't allowed in this publication."
    }
}
