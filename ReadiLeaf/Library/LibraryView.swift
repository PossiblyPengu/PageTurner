import SwiftUI
import UniformTypeIdentifiers

/// The library tab: pick up where you left off, then the shelf.
struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @AppStorage("librarySort") private var sortOrder = LibraryStore.SortOrder.recent.rawValue
    @AppStorage("libraryShelf") private var shelfKey = LibraryView.allKey
    /// How the shelf is laid out — covers, one per line, or a bookcase of spines — kept between launches.
    @AppStorage("libraryLayout") private var layoutRaw = ""
    /// The old list switch, read only until a layout is chosen, so an install already showing the list stays on it.
    @AppStorage("libraryListView") private var legacyListView = false

    /// The layout in use: the chosen one, else what the old list switch said.
    private var layout: LibraryLayout {
        LibraryLayout(rawValue: layoutRaw) ?? (legacyListView ? .list : .covers)
    }

    private var layoutChoice: Binding<LibraryLayout> {
        Binding(get: { layout }, set: { layoutRaw = $0.rawValue })
    }

    /// Whether the wall gathers its series by themselves — each series of more than one volume under its own name.
    /// On until turned off: a library of series reads as series, and a book outside one stays in the wall.
    @AppStorage("libraryGroupSeries") private var groupSeries = true

    // select mode
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var finding: (done: Int, total: Int)?
    @State private var findResult: String?
    @State private var findTask: Task<Void, Never>?
    /// The books "Find Details" couldn't match, offered by the result alert.
    @State private var findMisses: [UUID] = []
    /// The lookup sheet's fixture, for the simulator screenshot run only.
    @State private var debugLookup: Book?
    /// The misses being walked through one lookup sheet at a time — `reviewBook`
    /// is the one on screen, `reviewPicked` says its sheet ended on a pick (a
    /// pick steps the queue on, a cancel ends the review).
    @State private var reviewQueue: [UUID] = []
    @State private var reviewBook: Book?
    @State private var reviewPicked = false
    /// The folded-in Search tab's field — empty means the shelf shows.
    @State private var query = ""
    /// The books by one author, from a book page's author: a chip at the front of the filter row, ✕ or any other chip
    /// to go back. (It used to be typed into the search field, whose clear button iOS hides once the field isn't being
    /// edited — so there was no way back to the whole library.)
    @State private var authorFilter: String?
    /// The books just added, said at the bottom for a few seconds (`AppRouter.justAdded`).
    @State private var addedNote: [UUID] = []
    /// What Queue the Series did, said at the bottom for a few seconds: how many audiobooks went on the line.
    @State private var queueNote: String?
    @State private var showCatalogs = false
    /// The field for a book's link (`LinkBookSheet`).
    @State private var showLink = false
    /// The books coming down from Google Drive, each one's progress and the way to stop it.
    @State private var showDownloads = false
    /// Every bookmark in every book, from the toolbar's ⋯ menu.
    @State private var showBookmarks = false
    /// The shelf being put in the reader's own order (`ShelfArrangeView`).
    @State private var arranging: ShelfArrangeTarget?
    private let downloads = DriveDownloads.shared
    private let links = LinkDownload.shared
    /// Removing the ticked books is being asked — over the select bar's Remove, not the middle of the screen.
    @State private var removingSelected = false
    /// Back to Want to Read forgets a place, so the batch asks once — over the select bar's Status.
    @State private var confirmingWantToRead = false
    /// "Later" on the backup reminder, until the view is next built.
    @State private var backupSnoozed = false
    /// The shelf strip's gem slides from chip to chip in this.
    @Namespace private var shelfGem
    /// The shelf chip a cover is being dragged over: it lifts and takes a ring while the finger is above it.
    @State private var hovering: String?
    /// Drops filed on a shelf, so each one is felt with a quiet tick.
    @State private var filed = 0
    /// The last shelf a cover landed on: its chip bounces once.
    @State private var lastFiled: String?

    /// Comics and Markdown have no system type everywhere — match them by extension.
    private static let extraTypes = ["cbz", "md", "markdown", "fb2", "fbz"].compactMap { UTType(filenameExtension: $0) }
    /// `.folder`: an audiobook's tracks often come as a folder of parts.
    static let pickerTypes: [UTType] = [.epub, .pdf, .audio, .plainText, .html, .rtf, .zip, .folder] + extraTypes

    /// Built-in shelf filters carry a "~" a shelf name can't start with.
    private static let allKey = "~all"
    private static let upNextKey = "~upnext"
    /// Every series, each under its name with how far through it the reader is and the book that comes next.
    private static let seriesKey = "~series"
    /// The books set aside (`SetAside`), shown while any book is on it.
    private static let setAsideKey = "~setaside"

    /// The one row of filters: how far along, what kind, then shelves that fill themselves. Each shows only when it
    /// holds some of the library but not all of it — except Set Aside, which shows while any book is on it. (Status and
    /// kind used to be a segmented bar and a picker in the sort menu besides the chips: three places to look for one
    /// thing.)
    private static let smartShelves: [(key: String, label: String, includes: (Book) -> Bool)] = [
        ("~reading", "Reading", { SetAside.isReading($0) }),
        ("~unread", "Unread", { ($0.progression ?? 0) <= 0.001 }),
        ("~finished", "Finished", { ($0.progression ?? 0) >= 0.995 }),
        (setAsideKey, "Set Aside", { $0.setAside }),
        ("~books", "Books", { !$0.isAudio }),
        ("~audio", "Audiobooks", { $0.isAudio }),
    ]

    /// The same, after the series and the reader's own shelves.
    private static let laterShelves: [(key: String, label: String, includes: (Book) -> Bool)] = [
        ("~long", "Long reads", { !$0.isAudio && ($0.pages ?? 0) >= 300 }),
        ("~short", "Short reads", { !$0.isAudio && ($0.pages ?? 0) > 0 && ($0.pages ?? 0) < 150 }),
        ("~month", "Added this month", { $0.addedAt > Date().addingTimeInterval(-30 * 86_400) }),
    ]

    private static var allSmart: [(key: String, label: String, includes: (Book) -> Bool)] { smartShelves + laterShelves }

    private var order: LibraryStore.SortOrder {
        // the reader's own order is only a shelf's: anywhere else, the last real sort stands
        let chosen = LibraryStore.SortOrder(rawValue: sortOrder) ?? .recent
        if chosen == .yours, library.shelfOrder(activeShelfKey) == nil { return .recent }
        return chosen
    }

    /// Whether the shelf being shown is one the reader made, and so can be arranged.
    private var arrangesShelf: Bool { library.shelves.contains(activeShelfKey) && authorFilter == nil }

    /// The orders the sort menu offers: the reader's own for a shelf they arranged, and never for the whole library.
    private var offeredOrders: [LibraryStore.SortOrder] {
        var orders = LibraryStore.SortOrder.allCases.filter { $0 != .yours }
        if library.shelfOrder(activeShelfKey) != nil {
            orders.insert(.yours, at: 0)
        }
        return orders
    }

    private var shelfKeys: [String] {
        let upNext = library.books.contains { $0.bmUpNext == true }
        let series = library.books.contains { $0.series != nil }
        func useful(_ shelves: [(key: String, label: String, includes: (Book) -> Bool)]) -> [String] {
            shelves.filter { shelf in
                let n = library.books.filter(shelf.includes).count
                // a book set aside is its own mark: the shelf shows while any book is on it, even all of them
                if shelf.key == Self.setAsideKey { return n > 0 }
                return n > 0 && n < library.books.count
            }.map(\.key)
        }
        return [Self.allKey] + useful(Self.smartShelves) + (series ? [Self.seriesKey] : []) + (upNext ? [Self.upNextKey] : [])
            + library.shelves + useful(Self.laterShelves)
    }

    /// The chosen shelf, unless it has since been deleted or emptied of its reason to exist.
    private var activeShelfKey: String {
        shelfKeys.contains(shelfKey) ? shelfKey : Self.allKey
    }

    private func shelfLabel(_ key: String) -> String {
        switch key {
        case Self.allKey: return "All"
        case Self.upNextKey: return "Up next"
        case Self.seriesKey: return "Series"
        default: return Self.allSmart.first { $0.key == key }?.label ?? key
        }
    }

    /// How many books a shelf chip stands for — the shelf's own rule, before
    /// the search/status/type filters the grid then applies.
    private func shelfCount(_ key: String) -> Int {
        switch key {
        case Self.allKey: return library.books.count
        case Self.upNextKey: return library.books.filter { $0.bmUpNext == true }.count
        // how many series, not books
        case Self.seriesKey: return Set(library.books.compactMap { $0.series.map(SeriesShelf.key) }).count
        default:
            if let smart = Self.allSmart.first(where: { $0.key == key }) {
                return library.books.filter(smart.includes).count
            }
            return library.books.filter { $0.collections.contains(key) }.count
        }
    }

    /// A live query searches the whole library, like the folded-in tab did —
    /// the shelf and status filters belong to browsing.
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Whether the query is one looked through the books — two letters or more (`LibrarySearch.looksThrough`): a
    /// letter or none draws no passages under the books and no waiting line for them.
    private var searchingText: Bool { LibrarySearch.looksThrough(query) }

    private var visible: [Book] {
        var list = library.sortedBooks(order: order, query: query)
        // a shelf arranged by hand is read in that order, and in both the grid and the bookcase
        if order == .yours, let arranged = library.shelfOrder(activeShelfKey) {
            list = BookSort.inOrder(list, order: arranged)
        }
        guard !searching else { return list }
        // a PDF's text version is reached from the PDF (its cover is badged for it), not a second card on the shelf
        let ids = Set(library.books.map(\.id))
        list = list.filter { book in book.textVersionOf.map { !ids.contains($0) } ?? true }
        // an author's books are all of theirs, whichever shelf was chosen
        if let authorFilter { return list.filter { BMShelf.sameAuthor(authorFilter, $0.author) } }
        switch activeShelfKey {
        case Self.allKey: break
        case Self.upNextKey: list = list.filter { $0.bmUpNext == true }
        case Self.seriesKey: list = list.filter { $0.series != nil }
        default:
            if let smart = Self.allSmart.first(where: { $0.key == activeShelfKey }) {
                list = list.filter(smart.includes)
            } else {
                list = list.filter { $0.collections.contains(activeShelfKey) }
            }
        }
        return list
    }

    /// Missing what a lookup could fill — an author, a blurb, or a jacket on
    /// disk. One pass over the visible books per evaluation, not per cell.
    private func lacksDetails(_ book: Book) -> Bool {
        book.author.isEmpty || book.bookDescription == nil
            || !FileManager.default.fileExists(atPath: library.coverURL(for: book).path)
    }


    var body: some View {
        // grouped, so no one expression is a long chain the compiler has to solve at once
        NavigationStack {
            routing(sheets(
                Group {
                    if library.books.isEmpty {
                        emptyState
                    } else {
                        content
                    }
                }
                .allowsHitTesting(finding == nil)
                .navigationTitle(selecting ? "\(selected.count) Selected" : "Library")
                // the folded-in Search tab: browsing filters step aside for it
                .scrollDismissesKeyboard(.interactively)
                .searchable(text: $query, prompt: "Books and words in them")
                .toolbar { toolbar }
                // selecting takes over the bottom edge — the dock steps aside for the select bar
                .ptDockHidden(selecting)
                .safeAreaInset(edge: .bottom) {
                    if selecting {
                        selectionBar
                    } else if !addedNote.isEmpty {
                        addedBanner
                    } else if let queueNote {
                        queuedBanner(queueNote)
                    }
                }
                .overlay { if let finding { findingCard(finding) } }
            ))
            #if DEBUG
            // CI simulator run: start in select mode with two books ticked (`select`, or `select-end` with the bar already
            // scrolled to its trailing edge), or show the lookup sheet over a fixed set of matches
            // (Debug/DebugScenario.swift)
            .task {
                let mode = UserDefaults.standard.string(forKey: "PTDebugLibraryMode")
                if mode == "select" || mode == "select-end" {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    selecting = true
                    selected = Set(library.books.prefix(2).map(\.id))
                }
                if UserDefaults.standard.string(forKey: "PTDebugScreen") == "lookup" {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    debugLookup = library.books.first { $0.title == "Moby-Dick" } ?? library.books.first
                }
                if UserDefaults.standard.string(forKey: "PTDebugScreen") == "link" {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    showLink = true
                }
            }
            #endif
        }
    }

    /// The sheets and the Find Details result — their own function so the
    /// body's modifier chain stays short enough for the type checker.
    private func sheets<V: View>(_ content: V) -> some View {
        content
            .sheet(isPresented: $showCatalogs) { NavigationStack { OPDSCatalogsView() } }
            .sheet(isPresented: $showLink) { LinkBookSheet(address: Self.debugLinkAddress) { showCatalogs = true } }
            .sheet(isPresented: $showDownloads) { DownloadsSheet() }
            .sheet(isPresented: $showBookmarks) { BookmarksSheet() }
            .sheet(item: $arranging) { ShelfArrangeView(shelf: $0.shelf) }
            // the misses "Find Details" couldn't match, one lookup sheet at a time
            #if DEBUG
            // the simulator run's photograph of this sheet: a fixed answer set, no network
            .sheet(item: $debugLookup) { book in
                BookLookupSheet(book: book, initialResults: DebugScenario.lookupCandidates(),
                                onPick: { _, _ in })
            }
            #endif
            .sheet(item: $reviewBook, onDismiss: reviewSheetClosed) { book in
                BookLookupSheet(book: book, modeSwitchable: true,
                    onPick: { candidate, coverOnly in
                        reviewPicked = true
                        applyReview(candidate, to: book.id, coverOnly: coverOnly)
                    },
                    onPickCropped: { image in
                        reviewPicked = true
                        if let jpeg = image.jpegData(compressionQuality: 0.85),
                           library.setCover(jpeg, on: book.id, source: .pick) {
                            BookMaster.shared.coverChosen(book.id, library: library)
                        }
                    })
            }
            .alert("Find Details", isPresented: Binding(
                get: { findResult != nil },
                set: { if !$0 { findResult = nil; findMisses = [] } }
            )) {
                if !findMisses.isEmpty {
                    Button("Review \(findMisses.count)") {
                        reviewQueue = findMisses
                        reviewNext()
                    }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(findResult ?? "")
            }
    }

    /// Requests that arrive from outside: a book page's author lands here as
    /// that author's books, a chip at the front of the filter row.
    private func routing<V: View>(_ content: V) -> some View {
        content
            // books removed elsewhere (the confirmation lives at the root) drop out of the selection
            // compared by ids, not whole books: every saved page would otherwise compare every book's highlights
            .onChange(of: library.books.map(\.id)) { _, ids in
                selected = selected.intersection(Set(ids))
                if ids.isEmpty { selecting = false }
            }
            // a shelf's own order gone with it (deleted or renamed elsewhere): the sort falls back, not on a dead choice
            .onChange(of: library.shelfOrders) { _, _ in
                if sortOrder == LibraryStore.SortOrder.yours.rawValue, library.shelfOrder(activeShelfKey) == nil {
                    sortOrder = LibraryStore.SortOrder.recent.rawValue
                }
            }
            .onChange(of: router.librarySearch, initial: true) { _, search in
                guard let search else { return }
                router.librarySearch = nil
                // whatever sheet the tap came from (the book page) is put away first
                router.dismissPresentations()
                router.tab = .library
                query = ""
                authorFilter = search
            }
            .onChange(of: router.justAdded, initial: true) { _, ids in
                guard !ids.isEmpty else { return }
                router.justAdded = []
                // every filter off, so what came in is in view
                showAll()
                query = ""
                selecting = false
                withAnimation(.smooth) { addedNote = ids }
                AccessibilityNotification.Announcement(Self.addedLine(ids.count, title: library.books.first { $0.id == ids[0] }?.title)).post()
            }
            .task(id: addedNote) {
                guard !addedNote.isEmpty, (try? await Task.sleep(nanoseconds: 6_000_000_000)) != nil else { return }
                withAnimation(.smooth) { addedNote = [] }
            }
            .task(id: queueNote) {
                guard queueNote != nil, (try? await Task.sleep(nanoseconds: 4_000_000_000)) != nil else { return }
                withAnimation(.smooth) { queueNote = nil }
            }
            // the words in the books, looked for a moment after the typing settles — a newer query stops the older
            .task(id: query) {
                guard searchingText else {
                    LibraryTextSearch.shared.reset()
                    return
                }
                guard (try? await Task.sleep(nanoseconds: 450_000_000)) != nil else { return }
                LibraryTextSearch.shared.search(query, in: library)
            }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        // one filter + sort per render, not one per use
        let books = visible
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // books coming down from the Drive are said at the head of the wall, while any are
                if !searching, !selecting {
                    downloadsBar.padding(.horizontal, 18)
                }
                if !searching, !selecting, !backupSnoozed, AppPrefs.backupDue(books: library.books.map(\.addedAt)) {
                    BackupReminder {
                        router.showSettings = true
                        AppPrefs.backupSnoozeUntil = Date().addingTimeInterval(2 * 86_400).timeIntervalSince1970
                        backupSnoozed = true
                    } onLater: {
                        AppPrefs.backupSnoozeUntil = Date().addingTimeInterval(7 * 86_400).timeIntervalSince1970
                        backupSnoozed = true
                    }
                    .padding(.horizontal, 18)
                }
                // the shelves are a strip across the top of the wall, and the covers below it own the page
                if !searching, !selecting, shelfKeys.count > 1 || authorFilter != nil {
                    shelfStrip
                }
                booksColumn(books)
                // the words in the books themselves, under the shelf's own matches
                if searchingText { passages.padding(.horizontal, 18) }
                // the highlights and notes whose words match, under the passages
                if searchingText { notesFound.padding(.horizontal, 18) }
            }
            .padding(.bottom, 24)
            // a download starting, a book that is in, or one that stopped eases rather than snapping the wall
            .ptAnimation(.smooth(duration: 0.35), value: downloads.busyCount + downloads.failedCount)
        }
        .ptSoftScrollEdges()
        .ptDockScroll()
        .ptPage()
        .refreshable {
            library.refreshMissing()
            await FolderWatcher.shared.scan(library: library)
            if BookMaster.shared.isLinked {
                _ = await BookMaster.shared.pullShelf(into: library)
            }
        }
    }

    /// The books themselves: one series at a time on the series shelf, one run per series in series order, else —
    /// with the series gathered — each series of more than one volume under its own name and the books outside one
    /// after it, else the wall of covers — or the way out of an empty one.
    @ViewBuilder
    private func booksColumn(_ books: [Book]) -> some View {
        // the books with no file here, worked out once for the page: no series heading offers to queue them
        let away = away
        if !books.isEmpty {
            if activeShelfKey == Self.seriesKey, authorFilter == nil, !searching {
                ForEach(SeriesShelf.groups(books)) { series in seriesSection(series, away: away) }
            } else if order == .series, !searching {
                // a series together, under its name
                let grouped = SeriesShelf.groups(books)
                ForEach(seriesSections(books), id: \.title) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        runHeading(section, grouped: grouped, away: away)
                        BookGrid(books: section.books, selection: selecting ? $selected : nil, layout: layout,
                                 dragsToShelves: true)
                            .padding(.horizontal, 18)
                    }
                }
            } else if groupSeries, order != .yours, !searching, authorFilter == nil {
                gathered(books, away: away)
            } else {
                // the wall keeps a margin from the edges of the screen — a cover cut by the bezel is no cover
                BookGrid(books: books, selection: selecting ? $selected : nil, layout: layout, dragsToShelves: true)
                    .padding(.horizontal, 18)
            }
        } else if !searching {
            emptyShelf
        }
    }

    /// The books with no file here to play: still in Google Drive, or their file has gone from the phone. An audiobook
    /// there cannot join the line.
    private var away: Set<UUID> {
        Set(library.books.filter { library.inCloud.contains($0.id) || library.hasNoFile($0) }.map(\.id))
    }

    /// The wall with its series gathered: every series of more than one volume under its own name, in reading order
    /// — with what comes next — and the books outside such a series after them, in the order chosen. A series of a
    /// single volume is no group to make: its book stays in the wall. A shelf put in the reader's own order is never
    /// gathered: the order arranged is the one shown.
    private func gathered(_ books: [Book], away: Set<UUID>) -> some View {
        let split = SeriesShelf.gathered(books)
        return VStack(alignment: .leading, spacing: 24) {
            ForEach(split.series) { series in seriesSection(series, away: away) }
            if !split.rest.isEmpty {
                if !split.series.isEmpty {
                    Text("Other books")
                        .font(.ptDisplay(.title3))
                        .foregroundStyle(Color.ptMuted)
                        .padding(.horizontal, 18)
                        .accessibilityAddTraits(.isHeader)
                }
                BookGrid(books: split.rest, selection: selecting ? $selected : nil, layout: layout, dragsToShelves: true)
                    .padding(.horizontal, 18)
            }
        }
    }

    /// A run's heading in series order: a series' own, with its hold menu when two or more of its audiobooks are on
    /// the phone — or the plain "Other books".
    @ViewBuilder
    private func runHeading(_ section: (title: String, books: [Book]), grouped: [SeriesShelf.Series],
                            away: Set<UUID>) -> some View {
        let heading = Text(section.title)
            .font(.ptDisplay(.title3))
            .padding(.horizontal, 18)
            .accessibilityAddTraits(.isHeader)
        let key = section.books.first?.series.map(SeriesShelf.key)
        if let series = key.flatMap({ k in grouped.first { $0.key == k } }),
           SeriesShelf.audiobooks(series, away: away).count >= 2 {
            heading.contextMenu {
                Button { queue(series) } label: {
                    Label("Queue the Series", systemImage: "text.badge.plus")
                }
            }
        } else {
            heading
        }
    }

    /// Nothing on this shelf — or nothing at all — with the way out of it.
    private var emptyShelf: some View {
        let filtered = activeShelfKey != Self.allKey || authorFilter != nil
        return PTEmpty {
            Label(activeShelfKey == "~audio" ? "No Audiobooks" : "No Books",
                  systemImage: activeShelfKey == "~audio" ? "headphones" : "book.closed")
        } description: {
            if let authorFilter {
                Text("Nothing by \(authorFilter) in your library.")
            } else if filtered {
                Text("Nothing on this shelf.")
            } else {
                Text("Nothing matches yet.")
            }
        } actions: {
            if filtered {
                Button("Show All Books") { showAll() }
            } else {
                Button { BookFilePicker.present { await addFiles($0) } } label: {
                    Label("Add Books", systemImage: "plus")
                }
            }
        }
        .padding(.top, 40)
        .padding(.horizontal, 18)
        .ptSymbolBounceOnAppear()
        .ptEntrance()
    }

    // MARK: The words inside the books

    /// What the search found in the books themselves, beside the books whose titles match: a passage, opened at its
    /// place. While the books are being looked through the list grows, and says how far it has got.
    @ViewBuilder
    private var passages: some View {
        let finder = LibraryTextSearch.shared
        // the list answers the query as it is now: a keystroke not looked for yet shows nothing stale under it
        let settled = finder.answered == query.trimmingCharacters(in: .whitespaces)
        if !settled || (finder.searching && finder.hits.isEmpty) {
            VStack(spacing: 10) {
                ProgressView()
                Text(finder.looking > 0 && settled
                     ? "Looking through \(finder.looked) of \(finder.looking) books…"
                     : "Looking through your books…")
                    .font(.footnote)
                    .foregroundStyle(Color.ptMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
        } else if finder.hits.isEmpty {
            // only once the looking is over: a query still being looked through has found nothing *yet*
            PTEmpty.search(text: finder.answered)
                .padding(.top, 30)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    PTRunningHead(title: "In your books", folio: "\(finder.hits.count)")
                    if finder.searching { ProgressView().controlSize(.small) }
                }
                ForEach(finder.hits) { hit in
                    Button { open(hit) } label: { passageRow(hit) }
                        .buttonStyle(.plain)
                }
                if finder.searching {
                    Text("Found in \(finder.looked) of \(finder.looking) books so far.")
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                }
            }
        }
    }

    /// One passage: the book it is in, the words found and the sentence around them, and where the place is.
    private func passageRow(_ hit: LibrarySearch.Hit) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(hit.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Text("\(Int((min(max(hit.progression, 0), 1) * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)
                    .monospacedDigit()
            }
            Text(passage(hit))
                .font(.subheadline)
                .foregroundStyle(Color.ptMuted)
                .lineLimit(3)
            if let chapter = hit.chapter {
                Text(chapter).font(.caption2).foregroundStyle(Color.ptMuted).lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ptCard(cornerRadius: 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the book there")
    }

    /// The passage with the words found in it lit.
    private func passage(_ hit: LibrarySearch.Hit) -> AttributedString {
        var text = AttributedString(hit.before)
        var match = AttributedString(hit.match)
        match.foregroundColor = .ptAccent
        match.inlinePresentationIntent = .stronglyEmphasized
        text += match
        text += AttributedString(hit.after)
        return text
    }

    /// Open the hit's book at the passage, as a highlight in the hub does — the reader starts where it was found.
    private func open(_ hit: LibrarySearch.Hit) {
        guard let book = library.books.first(where: { $0.id == hit.bookID }) else { return }
        OpenAt.request(hit.locatorJSON, for: book.id)
        query = ""
        // a book already open is closed first, so the reader that opens reads the request
        if router.reading?.id == book.id { router.reading = nil }
        router.open(book, library: library)
    }

    // MARK: The highlights and notes

    /// The highlights and notes the query's words are in, under the passages: each its words, its note and its book,
    /// newest first, at most ten (`LibrarySearch.found`). A tap opens the book at the highlight; clearing the field
    /// takes the section away, as it does the passages'.
    @ViewBuilder
    private var notesFound: some View {
        let found = LibrarySearch.found(in: library.books, query: query)
        if !found.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PTRunningHead(title: "Highlights & notes", folio: "\(found.count)")
                ForEach(found) { item in
                    Button { open(item) } label: { foundRow(item) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    /// One highlight or note found: its words, its note, and the book it is on.
    private func foundRow(_ item: LibrarySearch.Found) -> some View {
        let highlight = item.highlight
        let text = highlight.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = highlight.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return VStack(alignment: .leading, spacing: 5) {
            if !text.isEmpty {
                Text(text)
                    .font(.subheadline)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        Capsule().fill(HighlightColor(saved: highlight.color).color).frame(width: 4)
                    }
            }
            if !note.isEmpty {
                Text(note)
                    .font(.footnote.italic())
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            Text(item.title)
                .font(.caption)
                .foregroundStyle(Color.ptMuted)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ptCard(cornerRadius: 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the book at this highlight")
    }

    /// Open the highlight's book at it — the search cleared with it, as a passage's tap does.
    private func open(_ item: LibrarySearch.Found) {
        guard let book = library.books.first(where: { $0.id == item.bookID }) else { return }
        OpenAt.request(item.highlight.locatorJSON, for: book.id)
        query = ""
        // a book already open is closed first, so the reader that opens reads the request
        if router.reading?.id == book.id { router.reading = nil }
        router.open(book, library: library)
    }

    /// What a shelf chip's number counts.
    private static func countNoun(_ key: String) -> String { key == seriesKey ? "series" : "books" }

    /// One series: its name, how many of its volumes are read, a way straight into the next, and its books in order.
    /// Held, the heading queues the series' audiobooks — when two or more of them are on the phone.
    private func seriesSection(_ series: SeriesShelf.Series, away: Set<UUID>) -> some View {
        let heading = HStack(alignment: .firstTextBaseline) {
            Text(series.name).font(.ptDisplay(.title3))
            Spacer(minLength: 8)
            Text(series.finished == series.volumes ? "All \(series.volumes) read" : "\(series.finished) of \(series.volumes) read")
                .font(.ptFolio(.caption))
                .foregroundStyle(Color.ptMuted)
        }
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 18)
        return VStack(alignment: .leading, spacing: 10) {
            if SeriesShelf.audiobooks(series, away: away).count >= 2 {
                heading.contextMenu {
                    Button { queue(series) } label: {
                        Label("Queue the Series", systemImage: "text.badge.plus")
                    }
                }
            } else {
                heading
            }
            if let next = series.next, !selecting {
                Button { router.open(next, library: library) } label: {
                    Label {
                        Text("Next: \(next.title)").lineLimit(1)
                    } icon: {
                        Image(systemName: next.isAudio ? "headphones" : "book")
                    }
                    .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(.ptAccent)
                .accessibilityHint(SeriesShelf.place(of: next) ?? "")
            }
            BookGrid(books: series.books, selection: selecting ? $selected : nil, layout: layout, dragsToShelves: true)
                .padding(.horizontal, 18)
        }
    }

    /// Queue the Series: the series' audiobooks on the phone, not yet finished, go on the line after what is already
    /// waiting — in reading order — and the note says how many went on it.
    private func queue(_ series: SeriesShelf.Series) {
        let books = SeriesShelf.queueable(series, away: away)
        let count = AudioQueue.shared.addSeries(books.map(\.id))
        let note = count == 0
            ? "Nothing left to queue — every audiobook of \(series.name) is finished"
            : "Queued \(count == 1 ? "1 audiobook" : "\(count) audiobooks") of \(series.name)"
        withAnimation(.smooth) { queueNote = note }
        AccessibilityNotification.Announcement(note).post()
    }

    /// The books, already in series order, cut into one run per series (the rest under "Other books").
    private func seriesSections(_ books: [Book]) -> [(title: String, books: [Book])] {
        var out: [(title: String, books: [Book])] = []
        for book in books {
            let title = book.series ?? "Other books"
            if out.last?.title == title { out[out.count - 1].books.append(book) } else { out.append((title, [book])) }
        }
        return out
    }

    /// Back to the whole library, from a shelf or an author.
    private func showAll() {
        shelfKey = Self.allKey
        authorFilter = nil
    }

    /// Files picked in Files, in the library: added, and the library says what came in (`AppRouter.justAdded`).
    private func addFiles(_ urls: [URL]) async {
        router.showAdded(await library.add(urls))
    }

    /// The shelves, as a strip of chips across the top of the wall: each one's word and its count, the shelf being shown
    /// poured like a gem. The covers below own the page — a strip over them, not a margin beside.
    @ViewBuilder
    private var shelfStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: 8) {
                if let authorFilter { authorStripChip(authorFilter) }
                ForEach(shelfKeys, id: \.self) { key in
                    // an author's books stand in for any shelf: none is shown as being on beside them
                    let active = authorFilter == nil && key == activeShelfKey
                    Button {
                        shelfKey = key
                        authorFilter = nil
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(shelfLabel(key))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text("\(shelfCount(key))")
                                .font(.ptFolio(.caption))
                                .foregroundStyle(active ? Color.ptOnAccent : Color.ptMuted)
                        }
                        .ptChip(active, in: shelfGem)
                    }
                    .buttonStyle(.plain)
                    // a cover dragged off the wall and let go here is filed on this shelf
                    .dropDestination(for: String.self) { items, _ in
                        file(items, on: key)
                    } isTargeted: { over in
                        // only a shelf of the reader's own takes one: Reading, Audiobooks and the rest are views
                        guard library.shelves.contains(key) else { return }
                        hovering = over ? key : (hovering == key ? nil : hovering)
                    }
                    // the chip lifts under a cover dragged over it, and bounces once when a cover lands on it
                    .scaleEffect(shelfChipScale(key))
                    .animation(.spring(duration: 0.35, bounce: 0.4), value: filed)
                    .animation(.spring(duration: 0.3, bounce: 0.2), value: hovering)
                    .overlay {
                        if hovering == key {
                            Capsule().strokeBorder(Color.ptAccent, lineWidth: 2)
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("\(shelfLabel(key)), \(shelfCount(key)) \(Self.countNoun(key))")
                    .accessibilityAddTraits(active ? .isSelected : [])
                    // a shelf of the reader's own: held, it offers to be arranged
                    .contextMenu {
                        if library.shelves.contains(key) {
                            Button {
                                shelfKey = key
                                authorFilter = nil
                                sortOrder = LibraryStore.SortOrder.yours.rawValue
                                arranging = ShelfArrangeTarget(shelf: key)
                            } label: {
                                Label("Arrange Shelf…", systemImage: "hand.draw")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            // room for the shown chip's shadow, which the strip would otherwise clip
            .padding(.vertical, 8)
            // the gem slides to the shelf picked, with a little spring
            .ptAnimation(.spring(duration: 0.45, bounce: 0.25), value: activeShelfKey)
            .ptAnimation(.spring(duration: 0.45, bounce: 0.25), value: authorFilter)
            .sensoryFeedback(.selection, trigger: activeShelfKey)
            // a cover filed: the drop is felt, not only seen in the chip's count
            .sensoryFeedback(.success, trigger: filed)
            // the chip lifts under a cover dragged over it, and settles when it is let go — the strip's own little spring
            .ptAnimation(.spring(duration: 0.3, bounce: 0.2), value: hovering)
        }
        .padding(.vertical, -6)
    }

    /// How big the chip is showing: lifted under a cover dragged over it, bouncing once when a cover lands on it.
    private func shelfChipScale(_ key: String) -> CGFloat {
        let lifted = hovering == key ? 1.05 : 1.0
        let bounced = lastFiled == key ? 1.18 : 1.0
        return max(lifted, bounced)
    }

    /// Covers dropped on a shelf chip: the books go onto that shelf. One already there is left as it is, so a drop
    /// never takes a book off a shelf — that is the Shelves sheet's own to do — and a drop that changes nothing is not
    /// answered with a tick.
    private func file(_ items: [String], on key: String) -> Bool {
        hovering = nil
        guard library.shelves.contains(key) else { return false }
        let ids = items.compactMap(UUID.init(uuidString:)).filter { id in library.books.contains { $0.id == id } }
        guard !ids.isEmpty, library.state(of: key, among: ids) != .all else { return false }
        library.setShelf(key, on: ids, member: true)
        filed += 1
        lastFiled = key
        // the bounce is one moment, not a new size: the chip settles back when it is over
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if lastFiled == key {
                withAnimation(.spring(duration: 0.35, bounce: 0.4)) { lastFiled = nil }
            }
        }
        let name = ids.count == 1
            ? "“\(library.books.first { $0.id == ids[0] }?.title ?? "The book")”"
            : "\(ids.count) books"
        AccessibilityNotification.Announcement("Added \(name) to \(key)").post()
        return true
    }

    /// "Added “Dune”", "Added 3 books".
    private static func addedLine(_ count: Int, title: String?) -> String {
        if count == 1, let title { return "Added “\(title)”" }
        return count == 1 ? "Added 1 book" : "Added \(count) books"
    }

    /// The books coming down from Google Drive, and the file coming down from a link, said at the head of the wall
    /// while any is: how many, how far they have got, and the way to the sheet that shows each one — and stops it.
    @ViewBuilder
    private var downloadsBar: some View {
        if links.busy || downloads.busyCount + downloads.failedCount > 0 {
            Button { showDownloads = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: links.busy ? "link" : "icloud.and.arrow.down")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.ptAccent)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(downloadsLine)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        if let fraction = downloadsFraction {
                            PTRibbon(fraction: fraction)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.ptMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .ptCard(cornerRadius: 18)
            .transition(.opacity.combined(with: .move(edge: .top)))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(downloadsLine)
            .accessibilityHint("Shows each download, to stop it or try it again")
        }
    }

    /// "Downloading “Dune.epub”" for a link, or "Downloading 2 books · 1 waiting", "Waiting to download 3 books",
    /// "1 download stopped" for the Drive.
    private var downloadsLine: String {
        if let name = links.name { return "Downloading “\(name)”" }
        let running = downloads.runningCount
        let waiting = downloads.waitingCount
        let stopped = downloads.failedCount
        if running > 0 {
            var line = running == 1 ? "Downloading 1 book" : "Downloading \(running) books"
            if waiting > 0 { line += waiting == 1 ? " · 1 waiting" : " · \(waiting) waiting" }
            if stopped > 0 { line += " · \(stopped) stopped" }
            return line
        }
        if waiting > 0 { return waiting == 1 ? "Waiting to download 1 book" : "Waiting to download \(waiting) books" }
        return stopped == 1 ? "1 download stopped" : "\(stopped) downloads stopped"
    }

    /// How far the one that is coming down has got: the link's file, or the Drive's books together.
    private var downloadsFraction: Double? {
        links.busy ? links.state?.fraction : downloads.fraction
    }

    /// The address the simulator run's link sheet is photographed with (`-PTDebugScreen link`).
    private static var debugLinkAddress: String {
        #if DEBUG
        return "https://www.gutenberg.org/cache/epub/2701/pg2701.epub"
        #else
        return ""
        #endif
    }

    /// What just came in, with Open when it is one book.
    @ViewBuilder
    private var addedBanner: some View {
        let books = addedNote.compactMap { id in library.books.first { $0.id == id } }
        if let first = books.first {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.ptAccent)
                Text(Self.addedLine(books.count, title: first.title))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if books.count == 1 {
                    Button("Open") {
                        addedNote = []
                        router.open(first, library: library)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .ptGlass(in: Capsule())
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// What Queue the Series did, said at the bottom for a few seconds: how many audiobooks went on the line.
    private func queuedBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "text.badge.plus").foregroundStyle(Color.ptAccent)
            Text(message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .ptGlass(in: Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// The author being shown, at the head of the strip: the ✕ goes back to all books.
    private func authorStripChip(_ author: String) -> some View {
        let count = library.books.filter { BMShelf.sameAuthor(author, $0.author) && $0.textVersionOf == nil }.count
        return Button { showAll() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "xmark").font(.caption2.weight(.bold))
                Text(author)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(count)")
                    .font(.ptFolio(.caption))
            }
            .ptChip(true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Books by \(author), \(count == 1 ? "1 book" : "\(count) books")")
        .accessibilityHint("Shows all books again")
        .accessibilityAddTraits(.isSelected)
    }

    private var emptyState: some View {
        PTEmpty {
            Label("No Books Yet", systemImage: "books.vertical")
        } description: {
            Text("Tap + to add books.")
                .font(.footnote)
        } actions: {
            if library.importing {
                ProgressView("Adding books…")
            } else {
                Button { BookFilePicker.present { await addFiles($0) } } label: {
                    Label("Add Books", systemImage: "plus")
                }
                .ptButtonStyle(prominent: true)
            }
            Button { router.showDrive = true } label: {
                Text("Add from Google Drive")
            }
            Button { showCatalogs = true } label: {
                Text("Browse online catalogs")
            }
            Button { router.showSettings = true } label: {
                Text("Watch a folder in Settings")
            }
        }
        .ptSymbolBounceOnAppear()
        .ptEntrance()
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if selecting {
            ToolbarItem(placement: .topBarLeading) {
                let books = visible
                let all = selected.count == books.count && !books.isEmpty
                let lacking = books.filter(lacksDetails)
                // what the old "Incomplete" filter was for: tick the books missing an author, a blurb or a cover,
                // then Find Details
                Menu {
                    Button(all ? "Deselect All" : "Select All") {
                        selected = all ? [] : Set(books.map(\.id))
                    }
                    if !lacking.isEmpty {
                        Button("Select \(lacking.count) Missing Details") { selected = Set(lacking.map(\.id)) }
                    }
                } label: {
                    Text("Select")
                }
                .accessibilityLabel("Select books")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") {
                    selecting = false
                    selected = []
                }
                .fontWeight(.semibold)
            }
        } else {
            ToolbarItem(placement: .topBarLeading) {
                // sorting and how the shelf is laid out — nothing else (filters are the chips)
                Menu {
                    Picker("Sort", selection: $sortOrder) {
                        ForEach(offeredOrders) { o in
                            Text(o.label).tag(o.rawValue)
                        }
                    }
                    Divider()
                    // the layout in a menu of its own, named as it stands — the bookcase can be turned on from here
                    Menu {
                        ForEach(LibraryLayout.allCases) { choice in
                            Button { layoutRaw = choice.rawValue } label: {
                                if choice == layout {
                                    Label(choice.label, systemImage: "checkmark")
                                } else {
                                    Label(choice.label, systemImage: choice.symbol)
                                }
                            }
                        }
                    } label: {
                        Label("Layout: \(layout.label)", systemImage: layout.symbol)
                    }
                    Button {
                        groupSeries.toggle()
                    } label: {
                        if groupSeries {
                            Label("Group by Series", systemImage: "checkmark")
                        } else {
                            Text("Group by Series")
                        }
                    }
                    // a shelf of the reader's own can be put in the order they want it in
                    if arrangesShelf {
                        Divider()
                        Button {
                            // the shelf reads in that order from here: the arrangement just made is what is shown
                            sortOrder = LibraryStore.SortOrder.yours.rawValue
                            arranging = ShelfArrangeTarget(shelf: activeShelfKey)
                        } label: {
                            Label("Arrange Shelf…", systemImage: "hand.draw")
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort books")
            }
            if !library.books.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { selecting = true } label: {
                        Image(systemName: "checkmark.circle")
                    }
                    .accessibilityLabel("Select books")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { BookFilePicker.present { await addFiles($0) } } label: { Label("From Files…", systemImage: "folder") }
                    Button { showLink = true } label: { Label("From a Link…", systemImage: "link") }
                    Button { router.showDrive = true } label: { Label("From Google Drive…", systemImage: "externaldrive") }
                    Button { showCatalogs = true } label: { Label("From an Online Catalog…", systemImage: "network") }
                } label: {
                    if library.importing { ProgressView() } else { Image(systemName: "plus") }
                }
                .accessibilityLabel("Add books")
            }
            ToolbarItem(placement: .topBarTrailing) {
                // what the shelf itself holds, apart from the books on it
                Menu {
                    Button { showBookmarks = true } label: {
                        Label("Bookmarks", systemImage: "bookmark")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
            SettingsToolbarItem(router: router)
        }
    }

    // MARK: Select mode

    /// The bar's entries: Shelves, Status ▸, Download (for the books still in Google Drive), Find Details and
    /// Remove…, every one of them 84 pt wide as the bar has always made them, so Status joining them cannot squeeze
    /// or re-cut the four that were there.
    private var barEntries: some View {
        HStack(spacing: 4) {
            barButton("Shelves", "books.vertical") { router.openShelves(Array(selected)) }
            // one book's Status ▸, for the whole selection
            statusMenu
            // books waiting in Google Drive come down one after another, in the background
            if selected.contains(where: { library.inCloud.contains($0) }) {
                barButton("Download", "icloud.and.arrow.down") {
                    for book in library.books where selected.contains(book.id) && library.inCloud.contains(book.id) {
                        DriveDownloads.shared.start(book, library: library)
                    }
                    selecting = false
                    selected = []
                }
            }
            barButton("Find Details", "sparkle.magnifyingglass") { findDetails() }
            barButton("Remove", "trash") { removingSelected = true }
                .confirmationDialog(
                    selected.count == 1 ? "Remove 1 book?" : "Remove \(selected.count) books?",
                    isPresented: $removingSelected, titleVisibility: .visible
                ) {
                    // the files alone, the books kept — for those whose files are on this iPhone
                    let withFiles = library.books.filter {
                        selected.contains($0.id) && BookRemoval.canRemoveFile($0, inCloud: library.inCloud, missing: library.missing)
                    }
                    if !withFiles.isEmpty {
                        Button(withFiles.count == 1 ? "Remove the File, Keep the Book" : "Remove \(withFiles.count) Files, Keep the Books") {
                            router.removeFiles(withFiles, library: library)
                            selected = []
                            selecting = false
                        }
                    }
                    Button(selected.count == 1 ? "Remove from Library" : "Remove \(selected.count) Books", role: .destructive) {
                        router.remove(library.books.filter { selected.contains($0.id) }, library: library)
                        selected = []
                        selecting = false
                    }
                } message: {
                    Text(BookRemoval.message(library.books.filter { selected.contains($0.id) },
                                             inCloud: library.inCloud, missing: library.missing))
                }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    /// The bar itself: centred while its entries fit, which is how it has always looked, and a sideways scroll when they
    /// don't — `ViewThatFits` picks the plain row whenever there is room for it. Scrolling, the row fades into the glass at
    /// its trailing edge and a chevron marks the way, and both are there only while there really is more that way
    /// (`SelectBarScroller`).
    private var selectionBar: some View {
        ViewThatFits(in: .horizontal) {
            barEntries
            SelectBarScroller { barEntries }
        }
        // the bar is as tall as its entries, whatever the scroll view would like the height to be
        .fixedSize(horizontal: false, vertical: true)
        .ptGlassCapsule()
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        // the floating chat button would sit on the rightmost action while this is up
        .hidesChatButton()
        .disabled(selected.isEmpty || finding != nil)
    }

    private func barButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { barLabel(title, symbol) }
            .buttonStyle(.plain)
    }

    /// One entry of the select bar, 84 pt wide as it has always been. Status is a new entry, not a reason to re-cut the
    /// others: a bar too wide for the phone scrolls instead.
    private func barLabel(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium))
            Text(title).font(.caption2)
        }
        .frame(minWidth: 84, minHeight: 44)
        .contentShape(Rectangle())
    }

    /// Where the ticked books stand, as one book's hold menu puts it: BookMaster's shelf (Want to Read, Reading),
    /// finished here, and set aside — or picked up again. What every ticked book already is would change nothing, so it is
    /// not offered (`BulkStatus`).
    @ViewBuilder private var statusMenu: some View {
        let books = selectedBooks
        let offer = BulkStatus.offer(for: books, linked: BookMaster.shared.isLinked)
        if !offer.isEmpty {
            Menu {
                if offer.wantToRead {
                    Button { wantToReadSelected() } label: { Label("Want to Read", systemImage: "bookmark") }
                }
                if offer.reading {
                    Button { moveSelected(to: .reading) } label: { Label("Reading", systemImage: "book") }
                }
                if offer.finished {
                    Button { finishedSelected() } label: { Label("Finished", systemImage: "checkmark.circle") }
                }
                if offer.setAside {
                    Button { setAsideSelected() } label: { Label("Set Aside", systemImage: "book.closed") }
                }
                if offer.pickUp {
                    Button { pickUpSelected() } label: { Label("Pick It Up Again", systemImage: "book") }
                }
            } label: {
                barLabel("Status", "checkmark.circle")
            }
            .accessibilityLabel("Change status")
            .confirmationDialog(
                "Back to Want to Read?", isPresented: $confirmingWantToRead, titleVisibility: .visible
            ) {
                Button(selected.count == 1 ? "Move It to Want to Read" : "Move Them to Want to Read", role: .destructive) {
                    moveSelected(to: .wantToRead)
                }
            } message: {
                Text(selected.count == 1 ? "Your place in this book is forgotten." : "Your places in these books are forgotten.")
            }
        }
    }

    /// The ticked books, as they are now.
    private var selectedBooks: [Book] { library.books.filter { selected.contains($0.id) } }

    /// The batch is done: nothing is ticked and the bar goes.
    private func endSelecting() {
        selected = []
        selecting = false
    }

    /// Finished, the way one book's Mark as Finished does it: the place goes to the end and BookMaster is told. The file
    /// stays — clearing finished books is a Settings sweep, not a side effect of ticking five of them.
    private func finishedSelected() {
        // one call for the lot, so one Undo puts every one back (`LibraryStore.markFinished(_:)`)
        library.markFinished(selectedBooks.filter { ($0.progression ?? 0) < BulkStatus.finishedMargin }.map(\.id))
        endSelecting()
    }

    /// A BookMaster shelf move for each ticked book — the call one book's Status menu makes.
    private func moveSelected(to status: BMShelfStatus) {
        for book in selectedBooks {
            BookMaster.shared.moveToShelf(status, bookID: book.id, library: library)
        }
        endSelecting()
    }

    /// Set the ticked books aside, the way one book's Status menu does: a finished book is left alone, and no place
    /// moves (`SetAside`).
    private func setAsideSelected() {
        for book in selectedBooks where SetAside.canSet(book) {
            library.setAside(book.id)
        }
        endSelecting()
    }

    /// Pick the ticked books set aside up again: the mark goes and the places stay where the reader stopped.
    private func pickUpSelected() {
        for book in selectedBooks where book.setAside {
            library.pickUp(book.id)
        }
        endSelecting()
    }

    /// Want to Read restarts a book that has a place, so the batch asks once before it does.
    private func wantToReadSelected() {
        if BulkStatus.asksBeforeWantToRead(selectedBooks) {
            confirmingWantToRead = true
        } else {
            moveSelected(to: .wantToRead)
        }
    }

    /// Look each ticked book up online and fill in what it's missing. The ones
    /// no match agreed with are offered afterwards, one at a time ("Review").
    private func findDetails() {
        let ids = Array(selected)
        guard !ids.isEmpty else { return }
        finding = (0, ids.count)
        findTask = Task {
            var updated = 0
            var misses: [UUID] = []
            for (n, id) in ids.enumerated() {
                if Task.isCancelled { break }
                if await MetadataLookup.autoApply(to: id, library: library) {
                    updated += 1
                } else if stillMissing(id) {
                    misses.append(id)
                }
                finding = (n + 1, ids.count)
            }
            let stopped = Task.isCancelled
            finding = nil
            findTask = nil
            findMisses = stopped ? [] : misses
            findResult = stopped
                ? (updated == 0 ? nil : "Stopped. Updated \(updated) of \(ids.count) book\(ids.count == 1 ? "" : "s").")
                : misses.isEmpty
                ? (updated == 0
                    ? "No new details turned up for \(ids.count == 1 ? "that book" : "those books")."
                    : "Updated \(updated) of \(ids.count) book\(ids.count == 1 ? "" : "s").")
                : "Updated \(updated) of \(ids.count) — \(misses.count) got no match."
        }
    }

    /// Still short of what a lookup could have filled — an author, or a jacket
    /// on disk. The cheap check, for sorting a "no match" into worth reviewing.
    private func stillMissing(_ id: UUID) -> Bool {
        guard let book = library.books.first(where: { $0.id == id }) else { return false }
        return book.author.isEmpty
            || !FileManager.default.fileExists(atPath: library.coverURL(for: book).path)
    }

    /// Open the lookup sheet on the queue's first book, skipping any gone meanwhile.
    private func reviewNext() {
        while let id = reviewQueue.first {
            reviewQueue.removeFirst()
            if let book = library.books.first(where: { $0.id == id }) {
                reviewBook = book
                return
            }
        }
        reviewBook = nil
    }

    /// The lookup sheet closed: a pick steps to the next missed book, a cancel
    /// ends the review.
    private func reviewSheetClosed() {
        if reviewPicked {
            reviewPicked = false
            reviewNext()
        } else {
            reviewQueue = []
        }
    }

    /// The reviewer picked a match for a missed book: fill what it is still
    /// missing the way `MetadataLookup.autoApply` does — then its jacket, when
    /// there is none. `coverOnly` (the sheet's switch) takes the jacket alone.
    private func applyReview(_ candidate: MetadataCandidate, to id: UUID, coverOnly: Bool) {
        guard let book = library.books.first(where: { $0.id == id }) else { return }
        if !coverOnly {
            library.mutate(id) { MetadataLookup.fillMissing(&$0, from: candidate) }
            if let pin = candidate.bookmasterId, book.bookmasterId == nil {
                library.updateBookMaster(id) { $0.bookmasterId = pin }
            }
        }
        // the jacket is fetched off the pick — the callback itself stays synchronous
        if !candidate.coverURLs.isEmpty,
           !FileManager.default.fileExists(atPath: library.coverURL(for: book).path) {
            Task {
                // the reader chose this match, so its jacket is theirs — and goes on to BookMaster as theirs
                if await MetadataLookup.applyCover(from: candidate.coverURLs, to: book, library: library,
                                                   source: .pick, onlyIfMissing: true) {
                    BookMaster.shared.coverChosen(book.id, library: library)
                }
            }
        }
    }

    private func findingCard(_ progress: (done: Int, total: Int)) -> some View {
        VStack(spacing: 10) {
            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                .tint(.ptAccent)
            Text("Finding details… \(progress.done) of \(progress.total)")
                .font(.subheadline)
            Button("Cancel") { findTask?.cancel() }
                .font(.subheadline)
        }
        .padding(20)
        .frame(maxWidth: 280)
        .ptGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .transition(.opacity)
    }
}


// MARK: - The select bar's sideways scroll

/// The bar's row scrolling sideways when its entries are wider than the glass, its trailing edge faded under the glass and
/// a chevron at the end while there is more that way. Its own view so the frames it measures on every swipe frame re-render
/// this row and not the library behind it, and so the fade and the signpost can go the moment the last entry is in view
/// (`SelectBarEdge.more`).
private struct SelectBarScroller<Content: View>: View {
    @ViewBuilder var content: Content
    /// Where the row sits inside the glass (`minX` turns negative as it is scrolled along) and how wide the glass is.
    @State private var row: CGRect = .zero
    @State private var glass: CGFloat = 0

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    /// Whether the row still runs past the glass's trailing edge — the only time a fade and a signpost are honest.
    private var more: Bool {
        SelectBarEdge.more(contentMinX: row.minX, contentWidth: row.width, viewport: glass)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                content
                    .id(barRowID)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: BarRowFrameKey.self, value: geo.frame(in: .named(barRowSpace)))
                        }
                    )
            }
            .scrollIndicators(.hidden)
            .coordinateSpace(name: barRowSpace)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: BarGlassWidthKey.self, value: geo.size.width)
                }
            )
            .onPreferenceChange(BarRowFrameKey.self) { row = $0 }
            .onPreferenceChange(BarGlassWidthKey.self) { glass = $0 }
            .mask(fade)
            .overlay(alignment: .trailing) {
                if more {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.ptMuted)
                        .padding(.trailing, 6)
                        // a signpost, not a button: the row itself is what is swiped
                        .allowsHitTesting(false)
                }
            }
            .onAppear {
                // the simulator run's photograph of the bar at its trailing edge (`-PTDebugLibraryMode select-end`):
                // there is nothing more that way, so neither the fade nor the chevron may be there
                guard startsAtEnd else { return }
                Task { @MainActor in
                    // once the row has been laid out, so there is somewhere to scroll to
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    proxy.scrollTo(barRowID, anchor: .trailing)
                }
            }
        }
    }

    /// Debug only: the row starts at its trailing edge, for the photograph of a bar with nothing more to show.
    private var startsAtEnd: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "PTDebugLibraryMode") == "select-end"
        #else
        return false
        #endif
    }

    /// What the row is masked with: solid, then a short fade at the trailing edge while there is more that way, so the
    /// entry the glass cuts through slides away under it instead of stopping dead in half a letter.
    private var fade: some View {
        HStack(spacing: 0) {
            Rectangle().fill(.black)
            LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(width: more ? 24 : 0)
        }
    }
}

/// The row's coordinate space: its frame in here is `minX` = minus how far it has been scrolled.
private let barRowSpace = "ptSelectBarRow"

/// The row's id, so the debug photograph of the bar at its trailing edge has something to scroll to.
private let barRowID = "ptSelectBarRowContent"

private struct BarRowFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private struct BarGlassWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

