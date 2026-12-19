import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct BookDetailSheet: View {
    let book: Book
    let cover: UIImage?
    /// Opens the book: the standing book's frame on the page, so the opening can start from it.
    let onOpen: (_ cover: CGRect?) -> Void
    let onFinish: () -> Void
    let onRestart: () -> Void
    /// Rating, when the book can be rated on BookMaster (it is linked).
    var onRate: ((Int) -> Void)? = nil
    /// A book from Google Drive that is not on the phone (nil for any other): waiting, coming down, or stuck — and
    /// how far it has got.
    var cloud: DriveDownloads.Badge? = nil
    var downloadState: DriveDownloads.State? = nil
    var onDownload: () -> Void = {}
    var onCancelDownload: () -> Void = {}
    /// Play an audiobook from the Drive without downloading it.
    var onStream: (() -> Void)? = nil
    /// A BookMaster shelf move (want to read, abandoned) for a linked book. Nil hides it.
    var onShelfMove: ((BMShelfStatus) -> Void)? = nil
    /// Looks the book up online (a Drive book has only a name until it is downloaded); true when something was found.
    var onLookup: (() async -> Void)? = nil
    /// A PDF's text version: made (once) and opened. Nil hides it.
    var onTextVersion: (() -> Void)? = nil
    /// A text version's PDF, opened at the page being read. Nil hides it.
    var onOriginalPDF: (() -> Void)? = nil
    @State private var lookingUp = false
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @State private var picked: Int?
    @State private var showNotes = false
    @State private var changeCover = false
    @State private var coverFetching = false
    @State private var coverFailed = false
    @State private var tint: Color = .ptAccent
    @State private var confirmRestart = false
    @State private var confirmWantToRead = false
    @State private var confirmRemove = false
    /// Edit Details and the shelves open over this page and come back to it — they used to close it, open after a
    /// guessed pause (a sheet asked for while another is still going away is dropped by iOS), and end on the shelf.
    @State private var editing = false
    @State private var choosingShelves = false
    /// Every sitting this book has had on this phone, newest first.
    @State private var showingHistory = false
    /// The book's own highlights, alone — the Highlights screen narrowed to it.
    @State private var showingHighlights = false
    /// The field for a page number (`GoToPageSheet`) — a book that gives its print pages, never another.
    @State private var showPage = false
    /// The date the reader means to finish the book by (`FinishBySheet`).
    @State private var showPlan = false
    /// The file is gone (deleted in the Files app): finding it again, or removing the book, from right here.
    @State private var findingFile = false
    @State private var confirmRemoveMissing = false

    private var fileMissing: Bool { cloud == nil && library.hasNoFile(book) }
    @State private var detent: PresentationDetent = .large
    /// Where the standing book sits on the page, in screen points: the opening starts from it.
    @State private var coverFrame: CGRect?
    /// Read was tapped: the standing book has been handed to the opening above this page (`BookOpeningLayer`) and is
    /// not drawn here again while it opens.
    @State private var opening = false

    /// Open the book from the standing book on this page: the opening draws the actual 3D book from where it stands,
    /// so this page's own book is not drawn under it too.
    private func open() {
        if coverFrame != nil { opening = true }
        onOpen(coverFrame)
    }

    private var isFinished: Bool { (book.progression ?? 0) >= 0.995 }

    /// Where each print page begins, kept with the chapter ticks when the book was last opened
    /// (`ChapterCache.pageTicks`) — empty for a book never opened here, and for one that gives no pages.
    private var pageSpots: [Double] { book.chapterCache?.pageTicks ?? [] }

    /// The page the book is on, in its own print pages — nil when it gives none.
    private var pageNow: Int? { PageNumbers.page(at: book.progression ?? 0, in: pageSpots) }

    /// "page 214 of 452" — under the percent, and a tap takes a number.
    private var pageLine: String? {
        guard let page = pageNow else { return nil }
        return PageNumbers.label(page, of: pageSpots.count)
    }

    /// "Finish by 20 March · about 32 pages a day" — the plan kept with the book, or nil without one. An audiobook's
    /// plan is in listening time at the speed it plays (`FinishPlan.listeningPlan`).
    private var planLine: String? {
        guard let plan = book.finishPlan(ReadingLog.shared.sessions, rate: AudioPlayer.startingRate(for: book))
        else { return nil }
        return "Finish by \(plan.due.formatted(.dateTime.month(.wide).day())) · \(FinishPlan.label(plan))"
    }

    /// "Dune by Frank Herbert" — what the share sheet carries.
    private var shareLine: String {
        "“\(book.title)”" + (book.author.isEmpty ? "" : " by \(book.author)")
    }

    private var openLabel: String {
        let p = book.progression ?? 0
        if isFinished { return book.isAudio ? "Listen Again" : "Read Again" }
        if p > 0.001 { return book.isAudio ? "Continue Listening" : "Continue Reading" }
        return book.isAudio ? "Listen" : "Read"
    }

    /// The place of the Read button for a book that is still in the Drive: Download, its progress, or why it stopped.
    @ViewBuilder
    private var cloudControl: some View {
        switch cloud {
        case .downloading:
            VStack(spacing: 8) {
                if let fraction = downloadState?.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                }
                Text(progressText)
                    .font(.footnote)
                    .foregroundStyle(Color.ptMuted)
                    .monospacedDigit()
                Button("Cancel Download", action: onCancelDownload)
                    .font(.footnote)
                    .buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity)
        case .waiting:
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "hourglass")
                    Text("Waiting to download")
                }
                .font(.footnote)
                .foregroundStyle(Color.ptMuted)
                Button("Cancel Download", action: onCancelDownload)
                    .font(.footnote)
                    .buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity)
        case .failed:
            VStack(spacing: 10) {
                Text(downloadState?.failure ?? "The download did not finish.")
                    .font(.footnote)
                    .foregroundStyle(Color.ptDanger)
                    .multilineTextAlignment(.center)
                Button(action: onDownload) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise")
                        Text("Try Again")
                    }
                    .frame(maxWidth: .infinity)
                }
                .ptButtonStyle(prominent: true)
                .controlSize(.large)
            }
        default:
            VStack(spacing: 6) {
                if book.isAudio, let onStream {
                    Button(action: onStream) {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                            Text("Listen Now")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .ptButtonStyle(prominent: true)
                    .controlSize(.large)
                }
                Button(action: onDownload) {
                    HStack(spacing: 8) {
                        Image(systemName: "icloud.and.arrow.down")
                        Text("Download")
                    }
                    .frame(maxWidth: .infinity)
                }
                .ptButtonStyle(prominent: true)
                .controlSize(.large)
                if let line = downloadSizeLine {
                    Text(line).font(.footnote).foregroundStyle(Color.ptMuted)
                }
            }
        }
    }

    /// In the place of the Read button when the book's file has gone: why, and the way to find it again or remove the book.
    private var missingControl: some View {
        let relinkable = library.canRelink(book)
        // removed on purpose (to free the space) or gone from under the app (the Files app)
        let removed = book.fileRemoved
        return VStack(spacing: 10) {
            Label(removed ? "Kept without its file" : "The file is no longer on this iPhone",
                  systemImage: removed ? "archivebox" : "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))
            Text(removed
                 ? (relinkable
                    ? "You removed the file to free the space. Your place, highlights and notes are kept: find the file to read it again."
                    : "You removed its files to free the space. Your place, highlights and notes are kept.")
                 : (relinkable
                    ? "It may have been deleted or moved in the Files app. Find it to read on: your place, highlights and notes are kept."
                    : "Its files may have been deleted or moved in the Files app. Add it again, or remove it."))
                .font(.footnote)
                .foregroundStyle(Color.ptMuted)
                .multilineTextAlignment(.center)
            if relinkable {
                Button { findingFile = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                        Text("Find the File…")
                    }
                    .frame(maxWidth: .infinity)
                }
                .ptButtonStyle(prominent: true)
                .controlSize(.large)
            }
            Button("Remove from Library", role: .destructive) { confirmRemoveMissing = true }
                .font(.footnote)
                .buttonStyle(.borderless)
                // asked over this button
                .modifier(RemoveBookDialog(book: book, isPresented: $confirmRemoveMissing))
        }
        .frame(maxWidth: .infinity)
    }

    /// "Make a Text Version" for a PDF — its words laid out to flow like a book's — or open the one made before;
    /// while it is being made, how far it has got.
    @ViewBuilder
    private func textVersionRow(_ action: @escaping () -> Void) -> some View {
        if let fraction = library.textVersionProgress[book.id] {
            VStack(alignment: .leading, spacing: 6) {
                Text("Making the text version…")
                ProgressView(value: fraction)
            }
        } else {
            let made = library.books.contains { $0.textVersionOf == book.id }
            Button(action: action) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(made ? "Open Text Version" : "Make a Text Version")
                    if !made {
                        Text("Words flow like a book’s; pictures and the page layout are left out.")
                            .font(.caption)
                            .foregroundStyle(Color.ptMuted)
                    }
                }
            }
        }
    }

    /// "412 MB · 12 files": what a download will cost.
    private var downloadSizeLine: String? {
        guard let source = book.drive else { return nil }
        var parts: [String] = []
        let size = GoogleDrive.sizeText(source.bytes)
        if !size.isEmpty { parts.append(size) }
        if source.parts.count > 1 { parts.append("\(source.parts.count) files") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "412 MB of 1.2 GB · file 3 of 12".
    private var progressText: String {
        guard let state = downloadState else { return "Starting…" }
        var parts: [String] = []
        if state.total > 0 {
            parts.append("\(GoogleDrive.sizeText(state.received)) of \(GoogleDrive.sizeText(state.total))")
        } else if state.received > 0 {
            parts.append(GoogleDrive.sizeText(state.received))
        }
        if state.parts > 1 { parts.append("\(min(state.partsDone + 1, state.parts)) of \(state.parts) files") }
        return parts.isEmpty ? "Starting…" : parts.joined(separator: " · ")
    }

    /// "EPUB  ·  1965  ·  Reading": what the book is, over its name.
    private var kindLine: String {
        var parts: [String] = [book.ext.uppercased()]
        if let year = book.year { parts.append(year) }
        if let status = book.bmStatus { parts.append(BMShelf.label(forStatus: status)) }
        return parts.joined(separator: "  ·  ")
    }

    /// The hero: the jacket centred on the page with its name under it, its progress a bar, the stars and the button —
    /// a book on display, with everything about it in the middle where the eye finds it.
    private var heroSection: some View {
        Section {
            VStack(spacing: 16) {
                heroCover
                VStack(spacing: 6) {
                    // what it is, as the eyebrow over its name: "EPUB · 1965 · Reading"
                    PTEyebrow(kindLine)
                        .multilineTextAlignment(.center)
                    Text(book.title)
                        .font(.ptDisplay(.title))
                        .multilineTextAlignment(.center)
                    if !book.author.isEmpty {
                        Button { router.librarySearch = book.author } label: {
                            Text(book.author)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.ptMuted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows this author’s books in the library")
                    }
                    // set aside: said under its name, the reader's own mark (`SetAside`)
                    if book.setAside {
                        Label("Set Aside", systemImage: "book.closed")
                            .font(.ptFolio(.caption))
                            .foregroundStyle(Color.ptMuted)
                    }
                }
                .frame(maxWidth: .infinity)
                if let p = book.progression, p > 0.001, !isFinished {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            PTRibbon(fraction: p)
                            Text("\(Int((p * 100).rounded()))%")
                                .font(.ptFolio(.caption))
                                .foregroundStyle(Color.ptMuted)
                        }
                        // the book's own print pages, under the percent — a tap takes a number and goes there
                        if let line = pageLine {
                            Button { showPage = true } label: {
                                Text(line)
                                    .font(.ptFolio(.caption))
                                    .foregroundStyle(Color.ptMuted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Takes a page number and goes there")
                        }
                    }
                }
                // the date the reader means to finish by, and what a day of it holds (`FinishPlan`)
                if !isFinished {
                    Button { showPlan = true } label: {
                        Text(planLine ?? "Finish By…")
                            .font(.ptFolio(.caption))
                            .foregroundStyle(planLine == nil ? Color.ptMuted : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(planLine == nil
                        ? "Sets a date to finish this book by"
                        : "Changes the date, or clears it")
                }
                ratingRow
                if cloud != nil {
                    cloudControl
                } else if fileMissing {
                    missingControl
                } else {
                    Button {
                        open()
                    } label: {
                        // not a Label: inside a List it tints its icon with the accent colour,
                        // which vanishes on the accent-filled button
                        HStack(spacing: 8) {
                            Image(systemName: book.isAudio ? "play.fill" : "book.fill")
                            Text(openLabel)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .ptButtonStyle(prominent: true)
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .listRowBackground(Color.clear)
        }
    }

    /// The big jacket in the middle of the page, tappable for a new one; a "Find a Cover" button stands under it when
    /// there is none.
    private var heroCover: some View {
        VStack(spacing: 12) {
            Button { changeCover = true } label: {
                // the book standing in the light, turning in on its spine as its page opens, and never quite still after
                BookSolidView(book: book, cover: cover, delay: 0.2)
                    .frame(width: 200)
                    // where it sits on the page: the opening starts from the standing book there
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { coverFrame = $0 }
                    .ptAnimation(.smooth(duration: 0.25), value: cover.map(ObjectIdentifier.init))
                    .overlay {
                        if coverFetching {
                            ProgressView()
                                .padding(12)
                                .ptGlass(in: Circle())
                        }
                    }
                    .ptFloat(lift: 3, tilt: 1.5, period: 7)
                    .overlay(alignment: .bottomTrailing) {
                        if cover != nil {
                            Image(systemName: "photo.badge.arrow.down")
                                .font(.caption.weight(.bold))
                                .padding(7)
                                .ptGlass(in: Circle())
                                .offset(x: 8, y: 8)
                        }
                    }
            }
            .buttonStyle(PressableStyle())
            .disabled(coverFetching)
            .accessibilityLabel("Change cover")
            .accessibilityHint("Finds jacket art online")
            if cover == nil {
                Button { changeCover = true } label: {
                    Label("Find a Cover", systemImage: "photo.badge.plus")
                }
                .ptButtonStyle(prominent: false)
                .controlSize(.small)
            }
            if !keptCovers.isEmpty {
                earlierCovers
            }
        }
        // the standing book is being opened above this page (`BookOpeningLayer`): it is not drawn here too
        .opacity(opening ? 0 : 1)
    }

    /// The jackets the book wore before this one, newest first — tap one to put it back. This device's own history
    /// (`CoverHistory`), so a pick made by mistake is never lost.
    private var keptCovers: [CoverHistory.Entry] {
        let history = library.books.first { $0.id == book.id }?.coverHistory ?? []
        // a kept file that has gone (an old restore, a cleanup) is no cover to go back to, so it is not offered
        return history.filter { FileManager.default.fileExists(atPath: library.keptCoverURL($0.key).path) }
    }

    private var earlierCovers: some View {
        VStack(spacing: 4) {
            Text("Earlier Covers")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.ptMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(keptCovers, id: \.key) { entry in
                        Button {
                            // putting one back is a pick too: it goes up to BookMaster
                            if library.undoCoverChange(book.id, key: entry.key) {
                                BookMaster.shared.coverChosen(book.id, library: library)
                            }
                        } label: {
                            KeptCover(key: entry.key)
                                .frame(width: 40, height: 60)
                                .ptBound(pages: false)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel("Put this cover back")
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 62)
        }
    }

    /// Where the book stands, in one row — finished, back to the start, set aside (or picked up again) and, with
    /// BookMaster, want to read or abandoned behind it.
    private var statusMenu: some View {
        Menu {
            if !isFinished {
                Button(book.isAudio ? "Mark as Listened" : "Mark as Finished", action: onFinish)
            }
            if (book.progression ?? 0) > 0 {
                Button(book.isAudio ? "Listen from the Beginning" : "Start from the Beginning") { confirmRestart = true }
            }
            if SetAside.canSet(book) {
                Button("Set Aside") { library.setAside(book.id) }
            }
            if book.setAside {
                Button("Pick It Up Again") { library.pickUp(book.id) }
            }
            if let onShelfMove, BookMaster.shared.isLinked {
                if book.bmStatus != BMShelfStatus.wantToRead.rawValue {
                    Button("Want to Read") {
                        // back to not started: a place worth keeping asks first
                        if (book.progression ?? 0) > 0.001 { confirmWantToRead = true } else { onShelfMove(.wantToRead) }
                    }
                }
                if book.bmStatus != BMShelfStatus.abandoned.rawValue {
                    Button("Abandoned") { onShelfMove(.abandoned) }
                }
            }
        } label: {
            HStack {
                Text("Status").foregroundStyle(.primary)
                Spacer()
                Text(statusText).foregroundStyle(Color.ptMuted)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .confirmationDialog("Start over?", isPresented: $confirmRestart, titleVisibility: .visible) {
            Button(book.isAudio ? "Listen from the Beginning" : "Start from the Beginning", role: .destructive, action: onRestart)
        } message: {
            Text("Your place in this book is forgotten.")
        }
        .confirmationDialog("Back to Want to Read?", isPresented: $confirmWantToRead, titleVisibility: .visible) {
            Button("Move to Want to Read", role: .destructive) { onShelfMove?(.wantToRead) }
        } message: {
            Text("Your place in this book is forgotten.")
        }
    }

    private var statusText: String {
        if book.setAside { return "Set Aside" }
        if let status = book.bmStatus,
           status == BMShelfStatus.wantToRead.rawValue || status == BMShelfStatus.abandoned.rawValue {
            return BMShelf.label(forStatus: status)
        }
        let p = book.progression ?? 0
        if isFinished { return book.isAudio ? "Listened" : "Finished" }
        if p > 0.001 { return "\(Int((p * 100).rounded()))% in" }
        return "Not started"
    }

    /// The Open Library page when the book has one, its name otherwise.
    @ViewBuilder
    private var shareButton: some View {
        if let olid = book.openLibraryId, let url = URL(string: "https://openlibrary.org/works/\(olid)") {
            ShareLink(item: url, message: Text(shareLine)) { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Share")
        } else {
            ShareLink(item: shareLine) { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Share")
        }
    }

    /// The stars live with the cover, where rating is a gesture — not a line in the facts.
    @ViewBuilder
    private var ratingRow: some View {
        if BookMaster.shared.isLinked, BookMaster.shared.syncEnabled, let onRate,
           (book.progression ?? 0) > 0.001 || book.bmStatus == "reading" || book.bmStatus == "read" {
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { n in
                    Button {
                        picked = n
                        onRate(n)
                    } label: {
                        Image(systemName: n <= (picked ?? book.bmRating ?? 0) ? "star.fill" : "star")
                            .foregroundStyle(Color.ptAccent)
                            .font(.title3)
                            .frame(minWidth: 36, minHeight: 44)
                            .contentShape(Rectangle())
                            .ptSymbolSwap(on: picked)
                            // the stars up to the one picked bounce as they fill
                            .ptSymbolBounce(on: (picked ?? 0) >= n ? (picked ?? 0) : -n)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(n == 1 ? "1 star" : "\(n) stars")
                    .accessibilityAddTraits(n == (picked ?? book.bmRating ?? 0) ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: picked)
            .onChange(of: book.bmRating) { _, _ in picked = nil }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                heroSection
                if let blurb = book.bookDescription, !blurb.isEmpty {
                    Section {
                        ExpandableText(text: blurb)
                    }
                }
                if lookingUp {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Looking up details…").foregroundStyle(Color.ptMuted)
                        }
                    }
                } else if book.author.isEmpty {
                    Section {
                        Label("The author is missing.", systemImage: "info.circle")
                            .foregroundStyle(Color.ptMuted)
                        Button("Find Details") { editing = true }
                    }
                }
                Section {
                    if let year = book.year { LabeledContent("Year", value: year) }
                    if let isbn = book.isbn { LabeledContent("ISBN", value: isbn) }
                    if let pages = book.pages { LabeledContent("Pages", value: "\(pages)") }
                    LabeledContent("Added", value: book.addedAt.formatted(date: .abbreviated, time: .omitted))
                    if let opened = book.lastOpenedAt {
                        LabeledContent("Last opened", value: opened.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let status = book.bmStatus {
                        LabeledContent("On BookMaster", value: BMShelf.label(forStatus: status)
                            + (book.bmUpNext == true ? " · up next" : ""))
                    }
                    if let remote = book.bmRemotePercent {
                        LabeledContent("BookMaster position", value: "\(Int(remote.rounded()))%")
                    }
                    // a book that cannot be rated (not started, not linked) still shows the rating it has
                    if let rating = book.bmRating,
                       !(BookMaster.shared.isLinked && BookMaster.shared.syncEnabled && onRate != nil
                         && ((book.progression ?? 0) > 0.001 || book.bmStatus == "reading" || book.bmStatus == "read")) {
                        LabeledContent("Rating", value: String(repeating: "★", count: max(0, min(5, rating))))
                    }
                    if book.isAudio, book.fileNames.count > 1 {
                        LabeledContent("Tracks", value: "\(book.fileNames.count)")
                    }
                    if let source = book.drive, source.bytes > 0 {
                        LabeledContent("Size", value: GoogleDrive.sizeText(source.bytes))
                    }
                    if book.drive != nil {
                        LabeledContent("Stored in", value: cloud == nil ? "This iPhone and Google Drive" : "Google Drive")
                    }
                    if !book.isAudio {
                        LabeledContent("Bookmarks", value: "\(book.bookmarks.count)")
                    }
                }
                // the same few things as the shelf's hold menu: where it stands, its shelves, what this kind of book
                // has besides, and removing it (its own dialog says what removing can mean for it). Edit is at the top.
                Section {
                    statusMenu
                    Button(book.collections.isEmpty ? "Add to a Shelf…" : "Shelves: \(book.collections.joined(separator: ", "))") {
                        choosingShelves = true
                    }
                    // what this book has taken out of this phone's own log, a sitting at a time
                    Button("Your History") { showingHistory = true }
                    // the highlights and notes kept on this book, alone — the Highlights screen narrowed to it
                    if !book.highlights.isEmpty {
                        Button { showingHighlights = true } label: {
                            LabeledContent("Highlights", value: "\(book.highlights.count)")
                        }
                    }
                    if let onTextVersion, book.ext == "pdf", cloud == nil {
                        textVersionRow(onTextVersion)
                    }
                    if let onOriginalPDF {
                        Button("Open the Original PDF", action: onOriginalPDF)
                    }
                    if BookMaster.shared.isLinked {
                        Button("Comments & Suggestions") { showNotes = true }
                    }
                }
                Section {
                    Button("Remove…", role: .destructive) { confirmRemove = true }
                        // asked over this row, not after the page has gone
                        .modifier(RemoveBookDialog(book: book, isPresented: $confirmRemove))
                }
            }
            .navigationTitle("Book Info")
            .navigationBarTitleDisplayMode(.inline)
            // inside the NavigationStack: a toolbar put on the stack from outside is never drawn — Edit and Share were
            // here all along, and nobody could see them
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Edit") { editing = true }
                }
                ToolbarItem(placement: .primaryAction) { shareButton }
            }
            .scrollContentBackground(.hidden)
            .ptSoftScrollEdges()
            .background(CoverTintBackdrop(tint: tint))
            // the page takes the book's colour: its cover's, or its jacket's when it has no art
            .task(id: "\(cover.map { ObjectIdentifier($0).hashValue } ?? 0)|\(book.title)") {
                tint = BookCoverView.tint(for: book, cover: cover)
            }
            // a book still in the Drive: ask the catalogues what they know of it, once, as the page opens
            .task(id: book.id) {
                guard cloud != nil, book.bookDescription == nil || book.author.isEmpty, let onLookup else { return }
                lookingUp = true
                await onLookup()
                lookingUp = false
            }
        }
        // sheets, the share button and the alerts: a chain of their own, so the
        // type checker never faces the whole page at once
        .sheet(isPresented: $showingHistory) { ReadingHistorySheet(book: book) }
        .sheet(isPresented: $showingHighlights) { HighlightsHubView(bookID: book.id) }
        .sheet(isPresented: $showPlan) { FinishBySheet(book: book) }
        .sheet(isPresented: $showPage) {
            GoToPageSheet(
                page: pageNow ?? 1, count: pageSpots.count,
                spot: { PageNumbers.spot(of: $0, in: pageSpots) },
                onGo: { number in
                    // the reader is opened at that page: the place is found in the book once it is open (`OpenAt`)
                    OpenAt.request(.page(number), for: book.id)
                    open()
                })
        }
        .task {
            // a date that has gone, and a finished book, clear the plan the book kept (`FinishPlan.isStale`) — and the
            // morning it had lined up goes with it
            if let due = book.planDue.map({ Date(timeIntervalSince1970: $0) }),
               FinishPlan.isStale(due: due, progress: book.progression ?? 0) {
                library.mutate(book.id) { $0.planDue = nil }
                NotificationCenter.default.post(name: LibraryStore.plansChanged, object: nil)
            }
        }
        .modifier(FindMissingFile(book: book, isPresented: $findingFile))
        .modifier(DetailPresented(book: book, changeCover: $changeCover, showNotes: $showNotes,
            editing: $editing, choosingShelves: $choosingShelves, detent: $detent, coverFailed: $coverFailed,
            onCover: { candidate in
                guard !candidate.coverURLs.isEmpty else { return }
                coverFetching = true
                Task {
                    let ok = await MetadataLookup.applyCover(from: candidate.coverURLs, to: book, library: library,
                                                             source: .pick)
                    coverFetching = false
                    coverFailed = !ok
                    // the jacket chosen here goes to BookMaster too
                    if ok { BookMaster.shared.coverChosen(book.id, library: library) }
                }
            },
            onCoverCropped: { image in
                // a drawn jacket is already the whole file — written, not fetched
                guard let jpeg = image.jpegData(compressionQuality: 0.85),
                      library.setCover(jpeg, on: book.id, source: .pick)
                else { coverFailed = true; return }
                BookMaster.shared.coverChosen(book.id, library: library)
            }))
    }
}

/// A jacket the book wore before, from its kept file — read small, once, as the strip appears.
private struct KeptCover: View {
    let key: String
    @EnvironmentObject private var library: LibraryStore
    @State private var image: UIImage?

    var body: some View {
        Color.ptRaised.opacity(image == nil ? 1 : 0)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .clipped()
            .task(id: key) {
                image = library.keptCoverThumbnail(key)
            }
            .accessibilityHidden(true)
    }
}

/// Picking a missing book's file in Files, and saying why one picked wouldn't do.
private struct FindMissingFile: ViewModifier {
    let book: Book
    @Binding var isPresented: Bool
    @EnvironmentObject private var library: LibraryStore
    @State private var failure: String?

    private var types: [UTType] {
        [UTType(filenameExtension: (book.fileName as NSString).pathExtension) ?? .item]
    }

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: types) { result in
                switch result {
                case let .success(url):
                    do { try library.relink(book.id, from: url) } catch { failure = error.localizedDescription }
                case let .failure(error):
                    failure = error.localizedDescription
                }
            }
            // here, not at the root: an alert from under this sheet would not be shown
            .alert("Couldn’t Use That File", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
    }
}

/// The detail page's presentations — share, notes, the cover picker, its alert —
/// as one modifier, keeping `body` under the type checker's limit.
private struct DetailPresented: ViewModifier {
    let book: Book
    @Binding var changeCover: Bool
    @Binding var showNotes: Bool
    @Binding var editing: Bool
    @Binding var choosingShelves: Bool
    @Binding var detent: PresentationDetent
    @Binding var coverFailed: Bool
    let onCover: (MetadataCandidate) -> Void
    let onCoverCropped: (UIImage) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showNotes) { BookNotesView(book: book) }
            .sheet(isPresented: $editing) { BookEditSheet(book: book) }
            .sheet(isPresented: $choosingShelves) { ShelvesSheet(target: ShelfTarget(bookIDs: [book.id])) }
            .sheet(isPresented: $changeCover) {
                BookLookupSheet(book: book, coverOnly: true,
                    onPick: { candidate, _ in onCover(candidate) },
                    onPickCropped: onCoverCropped)
            }
            .presentationDetents([.medium, .large], selection: $detent)
            .presentationDragIndicator(.visible)
            .alert("Couldn't get that cover", isPresented: $coverFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("No jacket could be downloaded for that match.")
            }
    }
}

/// "Finish by…" on Book Info: a date, and the plan it makes — about 32 pages a day, or 45 minutes at the reader's own
/// pace (`FinishPlan`) — with a date that would take more than they ever read in a day said plainly rather than as a
/// figure they cannot keep, and the way to clear a date that is set.
struct FinishBySheet: View {
    let book: Book
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    /// A date that is set starts where it is; one that is not, a week out from today.
    @State private var due: Date

    init(book: Book) {
        self.book = book
        let today = Calendar.current.startOfDay(for: Date())
        _due = State(initialValue: book.planDue.map { Date(timeIntervalSince1970: $0) }
            ?? today.addingTimeInterval(7 * 86_400))
    }

    /// The speed the audiobook plays at — its own, the last one used, or 1× before anything has been heard; a read
    /// book has no speed.
    private var rate: Double { book.isAudio ? AudioPlayer.startingRate(for: book) : 1 }

    private var plan: FinishPlan.Plan? {
        if book.isAudio {
            return FinishPlan.listeningPlan(
                due: due, position: book.audioPosition, progress: book.progression ?? 0, rate: rate,
                mostMinutesInDay: FinishPlan.mostListenedInDay(ReadingLog.shared.sessions))
        }
        return FinishPlan.plan(
            due: due, progress: book.progression ?? 0, pages: book.pages,
            minutesPerBook: ReadingPace.minutesPerBook(ReadingLog.shared.sessions, bookID: book.id),
            mostMinutesInDay: FinishPlan.mostMinutesInDay(ReadingLog.shared.sessions))
    }

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    DatePicker("Finish by", selection: $due, displayedComponents: .date)
                } header: {
                    PTRunningHead(title: "Date")
                } footer: {
                    Text(planFooter)
                }
                if book.planDue != nil {
                    Section {
                        Button("Clear the Date", role: .destructive) { clear() }
                    }
                }
            }
            .navigationTitle("Finish By")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") { set() }
                        .disabled(plan == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var planFooter: String {
        guard let plan else {
            if book.isAudio {
                return book.audioPosition == nil
                    ? "Listen to a little of this book first: a plan is made from the place you are at."
                    : "Pick a date from today on."
            }
            let noPace = ReadingPace.minutesPerBook(ReadingLog.shared.sessions, bookID: book.id) == nil
            return book.pages == nil && noPace
                ? "Read a little of this book first: a plan is made at your own pace."
                : "Pick a date from today on."
        }
        if plan.beyondThem {
            return book.isAudio
                ? "That is more than you listen to in a day — pick a later date."
                : "That is more than you read in a day — pick a later date."
        }
        return book.isAudio
            ? "About \(FinishPlan.amount(plan)) a day at \(Self.rateText(rate))."
            : "About \(FinishPlan.amount(plan)) a day, at your pace."
    }

    /// "1x", "1.25x", "1.5x" — the speed as the player says it (`NowPlayingView.speedLabel`'s own format).
    private static func rateText(_ rate: Double) -> String { String(format: "%.3gx", rate) }

    private func set() {
        library.mutate(book.id) { $0.planDue = due.timeIntervalSince1970 }
        // the morning two days out is made now, or taken back if the date is already in hand (`Reminders`)
        NotificationCenter.default.post(name: LibraryStore.plansChanged, object: nil)
        dismiss()
    }

    private func clear() {
        library.mutate(book.id) { $0.planDue = nil }
        NotificationCenter.default.post(name: LibraryStore.plansChanged, object: nil)
        dismiss()
    }
}

/// Book Info's Edit Details: the fields a book's own record can be tidied in — saved here, and sent to BookMaster
/// (`BMCatalogueEdit`) when the account is linked.
struct BookEditSheet: View {
    @State private var title: String
    @State private var author: String
    @State private var year: String
    @State private var isbn: String
    @State private var pages: String
    @State private var summary: String
    @State private var pin: String?
    @State private var openLibraryId: String?
    /// The series the picked match named — not a field of its own, so it is
    /// carried silently like the Open Library id and the shelf pin.
    @State private var series: String?
    @State private var seriesIndex: Double?
    /// The number as typed ("2.", on its way to "2.5"), read into `seriesIndex` on Save.
    @State private var seriesNumber: String
    /// Jacket guesses the picked match will bring (lookup) or the jacket
    /// picked online on its own — either way a chain `applyCover` walks.
    @State private var pickedCovers: [URL] = []
    /// A cover chosen from the photos: written on save.
    @State private var pickedImage: UIImage?
    @State private var removeCover = false
    @State private var photo: PhotosPickerItem?
    /// The lookup sheet — details or jacket only, switched inside it.
    @State private var showLookup = false
    private let original: Book
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore

    /// Saves and closes itself — over Book Info it goes back there, from a cover's hold menu back to the shelf.
    init(book: Book) {
        _title = State(initialValue: book.title)
        _author = State(initialValue: book.author)
        _year = State(initialValue: book.year ?? "")
        _isbn = State(initialValue: book.isbn ?? "")
        _pages = State(initialValue: book.pages.map(String.init) ?? "")
        _summary = State(initialValue: book.bookDescription ?? "")
        _pin = State(initialValue: book.bookmasterId)
        _openLibraryId = State(initialValue: book.openLibraryId)
        _series = State(initialValue: book.series)
        _seriesIndex = State(initialValue: book.seriesIndex)
        _seriesNumber = State(initialValue: Self.numberText(book.seriesIndex))
        original = book
    }

    var body: some View {
        NavigationStack {
            PTForm {
                coverSection
                Section {
                    TextField("Title", text: $title)
                    TextField("Author", text: $author)
                    TextField("Year", text: $year)
                        .keyboardType(.numberPad)
                    TextField("Pages", text: $pages)
                        .keyboardType(.numberPad)
                    TextField("ISBN", text: $isbn)
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                }
                // the Series shelf and "next in the series" go by these
                Section {
                    TextField("Series", text: Binding(
                        get: { series ?? "" },
                        set: { series = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }))
                    TextField("Number in the series", text: $seriesNumber)
                        .keyboardType(.decimalPad)
                } header: {
                    PTRunningHead(title: "Series")
                } footer: {
                    Text("A number like 2 or 2.5 puts it in order with the others.")
                }
                Section(head: "Description") {
                    TextField("A few lines about the book", text: $summary, axis: .vertical)
                        .lineLimit(3...10)
                }
            }
            .navigationTitle("Edit Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showLookup) {
            BookLookupSheet(
                book: original,
                seeded: (title: title, author: author, isbn: isbn),
                modeSwitchable: true,
                onPick: { candidate, coverOnly in
                    if coverOnly {
                        pickedCovers = candidate.coverURLs
                        pickedImage = nil
                        removeCover = false
                    } else {
                        apply(candidate)
                    }
                },
                onPickCropped: { image in
                    pickedImage = image
                    pickedCovers = []
                    removeCover = false
                })
        }
    }

    // MARK: Cover

    /// The cover on its own: from the photos, from another match's art, or none (the plain jacket) — whatever a
    /// wrong lookup put there.
    /// Whether a jacket file is on disk now — a path check, not a decode: the form redraws on every keystroke.
    private var hasStoredCover: Bool {
        FileManager.default.fileExists(atPath: library.coverURL(for: original).path)
    }

    private var coverSection: some View {
        Section {
            HStack {
                if !removeCover, pickedImage == nil, !pickedCovers.isEmpty {
                    RemoteCover(urls: pickedCovers)
                        .frame(width: 70, height: 105)
                        .ptBound()
                } else {
                    // the thumbnail is cached; cover(for:) would decode the full jacket per redraw
                    BookCoverView(
                        book: original,
                        cover: removeCover ? nil : (pickedImage ?? library.coverThumbnail(for: original, maxPixels: 300)),
                        showsRibbons: false)
                        .frame(width: 70)
                }
                if removeCover || pickedImage != nil || !pickedCovers.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(removeCover ? "Cover will be removed" : "New cover")
                            .font(.subheadline.weight(.medium))
                        Text("Saved with the book.")
                            .font(.caption)
                            .foregroundStyle(Color.ptMuted)
                        Button("Undo") {
                            pickedCovers = []
                            pickedImage = nil
                            removeCover = false
                            photo = nil
                        }
                        .font(.subheadline)
                    }
                }
                Spacer()
            }
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Choose from Photos…", systemImage: "photo")
            }
            Button {
                showLookup = true
            } label: {
                Label("Look Up Online…", systemImage: "magnifyingglass")
            }
            if (hasStoredCover && !removeCover) || pickedImage != nil || !pickedCovers.isEmpty {
                Button("Remove Cover", role: .destructive) {
                    removeCover = true
                    pickedImage = nil
                    pickedCovers = []
                }
            }
        } header: {
            PTRunningHead(title: "Cover")
        } footer: {
            Text("A match fills the fields and the cover at once.")
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    pickedImage = image
                    pickedCovers = []
                    removeCover = false
                }
            }
        }
    }

    /// Take everything the match knows; blanks in the match leave the field alone.
    private func apply(_ candidate: MetadataCandidate) {
        // a different book than the one linked: the old Open Library and shelf links are not its
        if !BookMatch.titlesMatch(title, candidate.title) {
            openLibraryId = nil
            pin = nil
        }
        title = candidate.title
        if !candidate.authors.isEmpty { author = candidate.authors }
        if !candidate.year.isEmpty { year = candidate.year }
        if !candidate.summary.isEmpty { summary = candidate.summary }
        if let isbn = candidate.isbn { self.isbn = isbn }
        if let count = candidate.pages { pages = String(count) }
        if let olid = candidate.openLibraryId { openLibraryId = olid }
        if let named = candidate.series {
            series = named
            seriesIndex = candidate.seriesIndex
            seriesNumber = Self.numberText(candidate.seriesIndex)
        }
        // a shelf row the match names is the one to push to — never a guess
        if let id = candidate.bookmasterId { pin = id }
        // the match's jacket comes with it, over a photo or a removal chosen
        // earlier; a match without one leaves the cover choice as it stood
        if !candidate.coverURLs.isEmpty {
            pickedCovers = candidate.coverURLs
            pickedImage = nil
            removeCover = false
        }
    }

    /// "2", "2.5", or nothing.
    private static func numberText(_ index: Double?) -> String {
        guard let index, index.isFinite else { return "" }
        return index == index.rounded() && abs(index) < 1_000_000 ? String(Int(index)) : String(index)
    }

    private func save() {
        // start from the book as stored now: the one this sheet opened with may have
        // lost reading progress, bookmarks or shelves since
        var book = library.books.first(where: { $0.id == original.id }) ?? original
        book.title = title.trimmingCharacters(in: .whitespaces)
        book.author = author.trimmingCharacters(in: .whitespaces)
        let trimmedYear = year.trimmingCharacters(in: .whitespaces)
        book.year = trimmedYear.isEmpty ? nil : trimmedYear
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        book.bookDescription = trimmedSummary.isEmpty ? nil : trimmedSummary
        // an ISBN that doesn't check out is kept out of BookMaster matching
        book.isbn = ISBN.normalize(isbn)
        // only a whole number counts as a page count; anything else leaves it unset
        book.pages = Int(pages.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
        book.openLibraryId = openLibraryId
        book.bookmasterId = pin
        let named = series?.trimmingCharacters(in: .whitespaces) ?? ""
        book.series = named.isEmpty ? nil : named
        // what was typed; nothing typed, or no series, is no number
        let typed = seriesNumber.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        book.seriesIndex = named.isEmpty ? nil : Double(typed).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        library.saveEdit(book, openedWith: original)
        if removeCover {
            library.removeCover(book.id)
        } else if let pickedImage, let jpeg = pickedImage.jpegData(compressionQuality: 0.85) {
            if library.setCover(jpeg, on: book.id, source: .pick) {
                BookMaster.shared.coverChosen(book.id, library: library)
            }
        } else if !pickedCovers.isEmpty {
            Task {
                if await MetadataLookup.applyCover(from: pickedCovers, to: book, library: library, source: .pick) {
                    BookMaster.shared.coverChosen(book.id, library: library)
                }
            }
        }
    }
}

/// Finding a book online. One grid of big covers and one action — tapping a
/// cover hands back the match; the caller decides whether that takes the
/// fields and jacket (the edit sheet) or the jacket alone ("Change Cover").
/// Same pick, same grid, either job — `modeSwitchable` puts the choice in
/// the sheet itself.
struct BookLookupSheet: View {
    let book: Book
    /// The edit sheet lets the reader swap between details and jacket-only.
    let modeSwitchable: Bool
    /// `coverOnly` tells the caller whether the pick is only the jacket.
    let onPick: (MetadataCandidate, _ coverOnly: Bool) -> Void
    /// A jacket drawn by hand in the preview (a crop) goes to the caller as an image.
    let onPickCropped: ((UIImage) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var author: String
    @State private var isbn: String
    /// Cover-only picking leaves the words alone — the caller takes just the
    /// jacket off the match.
    @State private var coverOnly: Bool
    @State private var refining = false
    @State private var scanning = false
    @State private var searching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var candidates: [MetadataCandidate]?
    /// The lookup's newest merged list. A card keeps what it showed when it first came; a pick takes what a later
    /// source added to the same book (`completed`).
    @State private var latest: [MetadataCandidate] = []
    @State private var sourceFilter: String?
    /// The edition set open full size — one match, or the editions of a work.
    @State private var previewing: PreviewSet?

    /// A card leads a group of matches that are the same book: editions of one
    /// work, or the same title named by two sources.
    private struct PreviewSet: Identifiable {
        /// What the card is — the work, or the title and author. A stable id, so a card keeps its place,
        /// its art and its state while the search goes on: a fresh id per render tore every card down
        /// under the reader's finger, and the tap landed on another book.
        let id: String
        var editions: [MetadataCandidate]
    }

    /// `seeded` lets the edit sheet start the search from its working fields
    /// rather than the stored book's. `initialResults` is the screenshot
    /// fixture: results already on hand — no search is run for them.
    init(book: Book, seeded: (title: String, author: String, isbn: String)? = nil,
         coverOnly: Bool = false, modeSwitchable: Bool = false,
         initialResults: [MetadataCandidate]? = nil,
         onPick: @escaping (MetadataCandidate, _ coverOnly: Bool) -> Void,
         onPickCropped: ((UIImage) -> Void)? = nil) {
        self.book = book
        self.modeSwitchable = modeSwitchable
        self.onPick = onPick
        self.onPickCropped = onPickCropped
        _coverOnly = State(initialValue: coverOnly)
        _title = State(initialValue: seeded?.title ?? book.title)
        _author = State(initialValue: seeded?.author ?? book.author)
        _isbn = State(initialValue: seeded?.isbn ?? book.isbn ?? "")
        _candidates = State(initialValue: initialResults)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if modeSwitchable { modePicker }
                    searchBar
                    refineRow
                    results
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .background(PTRoom().ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .ptSoftScrollEdges()
            .navigationTitle(coverOnly ? "Pick a Cover" : "Find Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { scanning = true } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .accessibilityLabel("Scan barcode")
                }
            }
            .sheet(isPresented: $scanning) {
                NavigationStack {
                    BMScanView { code in
                        isbn = code
                        refining = true
                        search()
                    }
                }
            }
            .sheet(item: $previewing) { set in
                CoverPreviewSheet(editions: set.editions, coverOnly: coverOnly,
                    onUse: { pick($0) },
                    onUseCropped: onPickCropped.map { use in { image in
                        previewing = nil
                        use(image)
                        dismiss()
                    } })
            }
            .task { if candidates == nil { search() } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    /// Details or the jacket alone — the sheet's own switch, at its head.
    private var modePicker: some View {
        Picker("", selection: $coverOnly) {
            Text("Details & Cover").tag(false)
            Text("Cover Only").tag(true)
        }
        .pickerStyle(.segmented)
    }

    /// The one place to type, with the search button beside it. (It was a navigation search field, above
    /// everything and apart from the grid it searched.)
    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.ptMuted)
                TextField("Title or ISBN", text: $title)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { search() }
                if !title.isEmpty {
                    Button { title = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.ptMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear the title")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .ptCard(cornerRadius: 16)

            Button { search() } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .ptGlass(in: Circle(), interactive: true)
            .accessibilityLabel("Search again")
        }
    }

    /// The author and ISBN that narrow a search, closed until they are wanted.
    private var refineRow: some View {
        DisclosureGroup(isExpanded: $refining) {
            VStack(spacing: 10) {
                TextField("Author", text: $author)
                    .textInputAutocapitalization(.words)
                Divider().overlay(Color.ptHairline)
                TextField("ISBN", text: $isbn)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
            }
            .padding(.top, 10)
        } label: {
            Label("Refine", systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .ptCard(cornerRadius: 18)
        .submitLabel(.search)
        .onSubmit { search() }
    }

    /// The search's state and its matches.
    @ViewBuilder
    private var results: some View {
        if searching {
            HStack(spacing: 10) {
                ProgressView()
                Text(searchingLine)
                    .font(.subheadline)
                    .foregroundStyle(Color.ptMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let candidates {
            if candidates.isEmpty {
                nothing("No matches found", "Check the title and author, and the connection.")
            } else {
                // a pick is only a jacket when it brings one
                let pickable = coverOnly ? candidates.filter { !$0.coverURLs.isEmpty } : candidates
                let keys = sources(in: pickable)
                // a chip set on a previous search can name a source this one lacks
                let active = keys.contains(sourceFilter ?? "") ? sourceFilter : nil
                if keys.count >= 2 {
                    sourceChips(keys, active: active)
                }
                if pickable.isEmpty {
                    nothing("No jackets turned up", "The matches have no cover art.")
                } else {
                    let shown = pickable.filter { active == nil || sourceKeys($0).contains(active!) }
                    grid(editionGroups(of: shown))
                }
            }
        }
    }

    /// The matches themselves, in a plain grid of their own — never in a `List` row, which takes every
    /// button inside it for one and runs the last one's action for a tap on the first.
    private func grid(_ groups: [PreviewSet]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100, maximum: 132), spacing: 14)], spacing: 18) {
                ForEach(groups) { set in card(set) }
            }
            .ptAnimation(.smooth(duration: 0.35), value: groups.map(\.id))
            Text(coverOnly
                ? "Tap a jacket to see it full size — the book's words stay as they are."
                : "Tap a cover to take its details — the jacket comes with it.")
                .font(.caption)
                .foregroundStyle(Color.ptMuted)
        }
    }

    /// A quiet card that says why there is nothing to show.
    private func nothing(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Text(detail).font(.footnote).foregroundStyle(Color.ptMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .ptCard(cornerRadius: 20)
    }

    /// One match — or one card for a work's editions: art, title, source — a
    /// ring and a capsule mark the book itself, a count names the editions.
    private func card(_ set: PreviewSet) -> some View {
        let c = set.editions[0]
        return Button {
            // jackets are picked at full size; so is a choice between editions
            if coverOnly || set.editions.count > 1 { previewing = set } else { pick(c) }
        } label: {
            VStack(spacing: 6) {
                RemoteCover(urls: c.coverURLs, jacket: (c.title, c.authors))
                    .frame(maxWidth: .infinity)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .ptBound()
                    .overlay {
                        if set.editions.contains(where: isCurrent) {
                            // inside the book's own edge (a stroke straddles it: twice as wide, the outer half cut off)
                            BookShape().stroke(Color.ptAccent, lineWidth: 6).clipShape(BookShape())
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if set.editions.contains(where: isCurrent) {
                            Text("Current")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.ptOnAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(LinearGradient.ptGem, in: Capsule())
                                .padding(6)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        // already on the reader's BookMaster shelf — a pin the pick lands on
                        if set.editions.contains(where: { $0.bookmasterId != nil })
                           && !set.editions.contains(where: isCurrent) {
                            Text("On shelf")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .ptGlassCapsule()
                                .padding(6)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if set.editions.count > 1 {
                            Text("\(set.editions.count) editions")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .ptGlassCapsule()
                                .padding(6)
                        }
                    }
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                Text(c.title).font(.caption.weight(.medium)).lineLimit(2)
                Text(c.authors).font(.caption2).foregroundStyle(Color.ptMuted).lineLimit(1)
                Text([c.year, c.pages.map { "\($0) pages" } ?? "", sourceKeys(c).joined(separator: " · ")].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(Color.ptMuted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.primary)
        .accessibilityHint(coverOnly || set.editions.count > 1
            ? "Shows this jacket full size" : "Takes this match's details and jacket")
        .contextMenu {
            Button { previewing = set } label: {
                Label("Preview Cover", systemImage: "eye")
            }
        }
    }

    /// One card per book: the same Open Library work, or the same title and
    /// author named by two sources, lands together — in the order first met.
    private func editionGroups(of shown: [MetadataCandidate]) -> [PreviewSet] {
        var groups: [PreviewSet] = []
        var index: [String: Int] = [:]
        for c in shown {
            let key = Self.cardKey(c)
            if let at = index[key] {
                groups[at].editions.append(c)
            } else {
                index[key] = groups.count
                groups.append(PreviewSet(id: key, editions: [c]))
            }
        }
        return groups
    }

    /// What makes two matches one card — and what a card is while the search answers: the same Open Library
    /// work, or the same title and author named by two sources.
    private static func cardKey(_ c: MetadataCandidate) -> String {
        if let olid = c.openLibraryId, !olid.isEmpty { return "ol:\(olid)" }
        return "ta:" + fold(c.title) + "|" + fold(c.authors)
    }

    /// Who is being asked, Hardcover first when it is on.
    private var searchingLine: String {
        var names = HardcoverClient.hasToken ? ["Hardcover"] : []
        names += ["Open Library", "Apple Books", "Google Books"]
        if book.isAudio { names.append("Audible") }
        return "Searching " + names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "") + "…"
    }

    /// Every key a match answers to: its work, and its title and author. A Hardcover card met before Open Library
    /// answered has no work id yet; the same book with one, later, is that card, not a second one.
    private static func cardKeys(_ c: MetadataCandidate) -> [String] {
        var keys = ["ta:" + fold(c.title) + "|" + fold(c.authors)]
        if let olid = c.openLibraryId, !olid.isEmpty { keys.append("ol:\(olid)") }
        return keys
    }

    /// The matches on screen, with `found`'s new ones added at the end. A card that is already there is never
    /// moved by a source that answers later: the list used to be rebuilt in source order, so a slower source
    /// pushed every card along under the reader's finger — and the tap took another book's details and jacket.
    private func keep(_ found: [MetadataCandidate]) {
        latest = found
        guard let candidates, !candidates.isEmpty else {
            self.candidates = found
            return
        }
        var have = Set(candidates.flatMap(Self.cardKeys))
        var merged = candidates
        for c in found {
            let keys = Self.cardKeys(c)
            guard !keys.contains(where: have.contains) else { continue }
            have.formUnion(keys)
            merged.append(c)
        }
        self.candidates = merged
    }

    /// A card's match with what the sources that answered after it added to the same book — Open Library's work
    /// id, an ISBN, a page count — the way `dedupe` merges them. What the card shows (its title, its jacket first)
    /// stays what was picked.
    private func completed(_ c: MetadataCandidate) -> MetadataCandidate {
        guard let key = MetadataLookup.dedupeKey(c),
              let later = latest.first(where: { MetadataLookup.dedupeKey($0) == key })
        else { return c }
        var c = c
        if c.openLibraryId == nil { c.openLibraryId = later.openLibraryId }
        if c.isbn == nil { c.isbn = later.isbn }
        if c.summary.isEmpty { c.summary = later.summary }
        if c.year.isEmpty { c.year = later.year }
        if c.pages == nil { c.pages = later.pages }
        if c.series == nil { c.series = later.series; c.seriesIndex = later.seriesIndex }
        if c.bookmasterId == nil { c.bookmasterId = later.bookmasterId }
        c.coverURLs.append(contentsOf: later.coverURLs.filter { !c.coverURLs.contains($0) })
        return c
    }

    private static func fold(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// The match that is this book already — same shelf pin, work id or ISBN.
    private func isCurrent(_ c: MetadataCandidate) -> Bool {
        (c.bookmasterId != nil && c.bookmasterId == book.bookmasterId)
            || (c.openLibraryId != nil && c.openLibraryId == book.openLibraryId)
            || (ISBN.normalize(c.isbn ?? "") != nil && ISBN.normalize(c.isbn ?? "") == book.isbn)
    }

    /// The names a match answers to in the sources bar — its own catalogue
    /// plus every other one folded in by dedupe. A shelf pin is a fact about
    /// the book, not a source, so a name carrying "BookMaster" never chips.
    private func sourceKeys(_ c: MetadataCandidate) -> [String] {
        ([c.source] + c.contributors).filter { !$0.contains("BookMaster") }
    }

    /// The chip names, in the order the matches first bring them.
    private func sources(in pickable: [MetadataCandidate]) -> [String] {
        pickable.reduce(into: [String]()) { keys, c in
            for key in sourceKeys(c) where !keys.contains(key) { keys.append(key) }
        }
    }

    /// "All" plus one chip per source, shown when the answers mix sources.
    private func sourceChips(_ keys: [String], active: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                sourceChip("All", active: active == nil) { sourceFilter = nil }
                ForEach(keys, id: \.self) { key in
                    sourceChip(key, active: active == key) { sourceFilter = key }
                }
            }
        }
        .listRowSeparator(.hidden)
    }

    private func sourceChip(_ name: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name)
                .font(.caption.weight(.medium))
                .foregroundStyle(active ? Color.ptOnAccent : Color.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? Color.ptAccent : Color.ptRaised, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ candidate: MetadataCandidate) {
        onPick(completed(candidate), coverOnly)
        dismiss()
    }

    private func search() {
        sourceFilter = nil
        let ask = title.trimmingCharacters(in: .whitespaces)
        guard !ask.isEmpty || !isbn.trimmingCharacters(in: .whitespaces).isEmpty else {
            candidates = []
            return
        }
        searching = true
        candidates = nil
        latest = []
        // digits in the search box name the book outright: the ISBN itself, not a title
        let asISBN = ISBN.normalize(ask) != nil
        let askTitle = asISBN ? "" : title
        let askISBN = asISBN ? title : isbn
        // one search at a time: a newer one stops the older, which must not write over it
        searchTask?.cancel()
        searchTask = Task {
            // the first source to answer shows at once; the rest add below it, so no card moves under the
            // reader's finger while the search goes on
            let results = await MetadataLookup.search(
                title: askTitle, author: author, isbn: askISBN, audio: book.isAudio,
                progress: { found in if !Task.isCancelled, !found.isEmpty { keep(found) } })
            guard !Task.isCancelled else { return }
            keep(results)
            searching = false
        }
    }
}

/// A jacket at full size before it is taken — reached by a tap in cover-only
/// mode, "Preview Cover" on a long press, or any card that holds a work's
/// editions. The strip picks which edition is shown; Crop reframes the art.
private struct CoverPreviewSheet: View {
    let editions: [MetadataCandidate]
    let coverOnly: Bool
    let onUse: (MetadataCandidate) -> Void
    /// When the caller takes a drawn jacket (a crop): called with the image.
    var onUseCropped: ((UIImage) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var shown: MetadataCandidate
    /// The art RemoteCover fetched — the crop's source.
    @State private var art: UIImage?
    @State private var cropping = false
    @State private var zoom: CGFloat = 1
    @State private var lastZoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @State private var lastPan = CGSize.zero

    init(editions: [MetadataCandidate], coverOnly: Bool,
         onUse: @escaping (MetadataCandidate) -> Void, onUseCropped: ((UIImage) -> Void)? = nil) {
        self.editions = editions
        self.coverOnly = coverOnly
        self.onUse = onUse
        self.onUseCropped = onUseCropped
        _shown = State(initialValue: editions[0])
    }

    /// The crop frame's size — 2:3 like every cover box.
    private var frame: CGSize { CGSize(width: 240, height: 360) }

    /// How big the art is in the crop frame before the pinch: aspect-fit.
    private func fitSize(_ image: UIImage) -> CGSize {
        let s = min(frame.width / image.size.width, frame.height / image.size.height)
        return CGSize(width: image.size.width * s, height: image.size.height * s)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack {
                    if cropping, let art {
                        cropView(art)
                    } else {
                        RemoteCover(urls: shown.coverURLs, contentMode: .fit,
                                    jacket: (shown.title, shown.authors), onLoad: { art = $0 })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 24)

                if editions.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(editions) { edition in
                                Button {
                                    shown = edition
                                    art = nil
                                } label: {
                                    RemoteCover(urls: edition.coverURLs, jacket: (edition.title, edition.authors))
                                        .frame(width: 44, height: 66)
                                        .ptBound(pages: false)
                                        .overlay {
                                            if edition.id == shown.id {
                                                BookShape().stroke(Color.ptAccent, lineWidth: 4).clipShape(BookShape())
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(edition.year.isEmpty ? edition.source : "\(edition.source), \(edition.year)")
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .frame(height: 70)
                }

                Text(shown.title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                if !shown.authors.isEmpty {
                    Text(shown.authors)
                        .foregroundStyle(Color.ptMuted)
                }
                Text([shown.year,
                      ([shown.source] + shown.contributors).filter { !$0.contains("BookMaster") }.joined(separator: " · ")]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)

                if cropping {
                    HStack(spacing: 16) {
                        Button("Cancel") { cropping = false }
                            .frame(maxWidth: .infinity)
                            .ptButtonStyle(prominent: false)
                        Button("Use Crop") { useCrop() }
                            .frame(maxWidth: .infinity)
                            .ptButtonStyle(prominent: true)
                            .disabled(art == nil)
                    }
                } else {
                    Button {
                        // the pick dismisses the lookup sheet, which takes this one with it
                        onUse(shown)
                        dismiss()
                    } label: {
                        Text(coverOnly ? "Use This Cover" : "Take Details & Cover")
                            .frame(maxWidth: .infinity)
                    }
                    .ptButtonStyle(prominent: true)
                    .controlSize(.large)
                    if onUseCropped != nil, art != nil {
                        Button { withAnimation { cropping = true } } label: {
                            Label("Crop…", systemImage: "crop")
                                .frame(maxWidth: .infinity)
                        }
                        .ptButtonStyle(prominent: false)
                        .controlSize(.large)
                    }
                }
            }
            .padding()
            .navigationTitle("Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onChange(of: editions) { _, new in
                // another card's match handed to this sheet: what it shows — and what "Use This Cover"
                // takes — must be that card's, not the one it opened with
                if let first = new.first {
                    shown = first
                    art = nil
                }
            }
        }
        .presentationDetents([.large])
    }

    /// The art inside a fixed 2:3 frame, pinched and dragged to frame it.
    private func cropView(_ image: UIImage) -> some View {
        let fitted = fitSize(image)
        let shown = CGSize(width: fitted.width * zoom, height: fitted.height * zoom)
        // the frame must stay covered: the art cannot be dragged past its own edge
        let maxX = max(0, (shown.width - frame.width) / 2)
        let maxY = max(0, (shown.height - frame.height) / 2)
        return Color.clear
            .frame(width: frame.width, height: frame.height)
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: shown.width, height: shown.height)
                    .offset(pan)
            }
            .clipped()
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5)
            }
            .contentShape(Rectangle())
            .gesture(
                MagnifyGesture()
                    .onChanged { zoom = min(max(lastZoom * $0.magnification, 1), 6) }
                    .onEnded { _ in
                        lastZoom = zoom
                        // a shrink can leave an edge uncovered
                        let fitted = fitSize(image)
                        let maxX = max(0, (fitted.width * zoom - frame.width) / 2)
                        let maxY = max(0, (fitted.height * zoom - frame.height) / 2)
                        pan.width = min(max(pan.width, -maxX), maxX)
                        pan.height = min(max(pan.height, -maxY), maxY)
                        lastPan = pan
                    })
            .simultaneousGesture(
                DragGesture()
                    .onChanged {
                        pan.width = min(max(lastPan.width + $0.translation.width, -maxX), maxX)
                        pan.height = min(max(lastPan.height + $0.translation.height, -maxY), maxY)
                    }
                    .onEnded { _ in lastPan = pan })
    }

    /// The framed part of the art, cut out in the image's own pixels.
    private func useCrop() {
        guard let image = art, let full = image.cgImage, let use = onUseCropped else { return }
        let fitted = fitSize(image)
        // back to image points: how much of the art fits under the frame
        let visibleW = frame.width / (fitted.width * zoom) * image.size.width
        let visibleH = frame.height / (fitted.height * zoom) * image.size.height
        let centerX = image.size.width / 2 - pan.width / (fitted.width * zoom) * image.size.width
        let centerY = image.size.height / 2 - pan.height / (fitted.height * zoom) * image.size.height
        var rect = CGRect(
            x: centerX - visibleW / 2, y: centerY - visibleH / 2,
            width: visibleW, height: visibleH)
        let pixels = CGRect(x: 0, y: 0, width: CGFloat(full.width), height: CGFloat(full.height))
        rect = rect.applying(CGAffineTransform(scaleX: image.scale, y: image.scale))
            .intersection(pixels)
        guard let cg = full.cropping(to: rect) else { return }
        use(UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation))
        dismiss()
    }
}
