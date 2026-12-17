import SwiftUI

/// Where a book should open when it is next opened, if something asked for a particular place — a highlight
/// picked from the hub. Read once, by the reader as it opens.
@MainActor
enum OpenAt {
    /// A saved place; a PDF page (1-based, as Readium counts positions); or a chapter in reading order and how far
    /// into it — the last two worked out by the reader from the book once it is open.
    enum Place: Equatable {
        case locator(String)
        case position(Int)
        case chapter(Int, progression: Double)
        /// Where the audiobook of this book was (`Companion`): the chapter of the same name, or the same share.
        case companion(Companion.Place)
        /// A page of the book's own print pages (`PageNumbers`): Book Info's page number, found by the reader from
        /// the page list once the book is open — never turned to the nearest page.
        case page(Int)
    }

    private static var pending: [UUID: Place] = [:]
    static func request(_ locatorJSON: String, for book: UUID) { pending[book] = .locator(locatorJSON) }
    static func request(_ place: Place, for book: UUID) { pending[book] = place }
    static func take(for book: UUID) -> Place? { pending.removeValue(forKey: book) }
    /// A place is waiting for the book: opening it goes there, so "continue from BookMaster?" is not asked.
    static func isPending(for book: UUID) -> Bool { pending[book] != nil }
    /// The book couldn't open (still in the Drive, its file gone): the place is not kept for some later open.
    static func cancel(for book: UUID) { pending[book] = nil }
}

/// Every highlight in every book, searchable by colour and text — and a random one to come back to. Book Info's
/// Highlights row opens it narrowed to that book: its title reads the book's name and only its highlights are listed,
/// with the search, colour filter, grouping, Markdown share and Share as Image working within them — Done or ✕ goes
/// back to every book's highlights.
struct HighlightsHubView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var color: HighlightColor?
    /// The book whose highlights alone are listed (Book Info's row): nil for every book's.
    @State private var narrowed: UUID?
    /// Group by Book: each book's highlights under a heading of its own, rather than one flat list.
    @State private var groupedByBook = false
    @State private var revisitID: UUID?
    /// The Markdown file handed to the share sheet (`share`).
    @State private var exportFile: ShareItem?
    /// A highlight's quote card, drawn for the share sheet (`shareImage`).
    @State private var sharing: SharedImage?
    /// The highlight whose note is being changed, without opening its book (`HighlightNoteSheet`).
    @State private var editingNote: Item?

    /// `bookID`: the book alone (Book Info's row), nil for every book's highlights.
    init(bookID: UUID? = nil) {
        _narrowed = State(initialValue: bookID)
    }

    struct Item: Identifiable {
        let book: Book
        let highlight: Highlight
        var id: UUID { highlight.id }
    }

    private var all: [Item] {
        library.books
            .filter { narrowed == nil || $0.id == narrowed }
            .flatMap { book in book.highlights.map { Item(book: book, highlight: $0) } }
            .sorted { $0.highlight.createdAt > $1.highlight.createdAt }
    }

    /// The bar's title: the book's name while narrowed to one, else "Highlights".
    private var title: String {
        narrowed.flatMap { id in library.books.first { $0.id == id }?.title } ?? "Highlights"
    }

    private var shown: [Item] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return all.filter { item in
            if let color, HighlightColor(saved: item.highlight.color) != color { return false }
            return tokens.allSatisfy { token in
                item.highlight.text.localizedStandardContains(token)
                    || (item.highlight.note ?? "").localizedStandardContains(token)
                    || item.book.title.localizedStandardContains(token)
            }
        }
    }

    private var revisit: Item? {
        let items = all
        return items.first { $0.id == revisitID } ?? items.first
    }

    var body: some View {
        NavigationStack {
            PTList {
                // the library's words, not this book's: not while it is narrowed to one (Book Info's row)
                if narrowed == nil, query.isEmpty, color == nil, library.books.contains(where: { !$0.words.isEmpty }) {
                    Section {
                        NavigationLink {
                            SavedWordsView()
                        } label: {
                            Label("Saved Words", systemImage: "character.book.closed")
                        }
                    }
                }
                if query.isEmpty, color == nil, let item = revisit {
                    Section {
                        row(item, large: true)
                        Button {
                            revisitID = all.randomElement()?.id
                        } label: {
                            Label("Another", systemImage: "shuffle")
                        }
                    } header: {
                        Text("Revisit")
                    }
                }
                if groupedByBook {
                    ForEach(HighlightExport.grouped(shownParts)) { part in
                        Section {
                            ForEach(part.highlights) { highlight in
                                if let book = booksByID[part.id] {
                                    highlightRow(Item(book: book, highlight: highlight))
                                }
                            }
                        } header: {
                            Text(groupHeading(part))
                        }
                    }
                } else {
                    Section(shown.count == 1 ? "1 highlight" : "\(shown.count) highlights") {
                        ForEach(shown) { item in highlightRow(item) }
                    }
                }
            }
            .overlay {
                if all.isEmpty {
                    ContentUnavailableView(
                        "No Highlights Yet", systemImage: "highlighter",
                        description: Text("Select text in a book and choose Highlight."))
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .ptSoftScrollEdges()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .searchable(text: $query, prompt: "Text, notes and books")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // narrowed to a book (Book Info's row): the ✕ goes back to every book's highlights
                    if narrowed != nil {
                        Button { narrowed = nil } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("Show every book’s highlights")
                    }
                    Menu {
                        Picker("Colour", selection: $color) {
                            Text("All colours").tag(HighlightColor?.none)
                            ForEach(HighlightColor.allCases) { c in
                                Label(c.label, systemImage: "circle.fill").tint(c.color).tag(HighlightColor?.some(c))
                            }
                        }
                        Toggle("Group by Book", isOn: $groupedByBook)
                    } label: {
                        Image(systemName: color == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter highlights")
                }
                // what is shown, as Markdown — not offered when nothing is
                if !shareText.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { share() } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share highlights")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        // narrowed to a book (Book Info's row): back to every book's highlights — Done again closes
                        if narrowed != nil { narrowed = nil } else { dismiss() }
                    }
                }
            }
            .sheet(item: $exportFile) { item in
                ShareSheet(items: [item.url])
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $sharing) { shared in
                ShareSheet(items: [shared.image])
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingNote) { item in
                HighlightNoteSheet(highlight: item.highlight) { color, note in
                    setNote(note, color: color, for: item)
                }
            }
            .onAppear { revisitID = all.randomElement()?.id }
        }
    }

    /// The books behind the highlights shown, each with the highlights of its that are shown — in the order the screen
    /// lists them, newest first.
    private var shownParts: [HighlightExport.Part] {
        var order: [UUID] = []
        var groups: [UUID: (title: String, author: String, highlights: [Highlight])] = [:]
        for item in shown {
            if groups[item.book.id] == nil {
                order.append(item.book.id)
                groups[item.book.id] = (item.book.title, item.book.author, [])
            }
            groups[item.book.id]?.highlights.append(item.highlight)
        }
        return order.compactMap { id in
            guard let group = groups[id] else { return nil }
            return HighlightExport.Part(id: id, title: group.title, author: group.author, highlights: group.highlights)
        }
    }

    /// The books behind the highlights shown, by id — what a group's rows open and draw their picture from.
    private var booksByID: [UUID: Book] {
        Dictionary(shown.map { ($0.book.id, $0.book) }, uniquingKeysWith: { first, _ in first })
    }

    /// The heading over a book's highlights: its title and author, and how many of its highlights are shown —
    /// "Dune · Frank Herbert · 2 highlights".
    private func groupHeading(_ part: HighlightExport.Part) -> String {
        var parts = [part.title]
        if !part.author.isEmpty { parts.append(part.author) }
        let count = part.highlights.count
        parts.append("\(count) \(count == 1 ? "highlight" : "highlights")")
        return parts.joined(separator: " · ")
    }

    /// One highlight on the screen: tapping opens the book there; a swipe from the leading edge — as a hold is —
    /// copies it (`HighlightCopy`), changes its note (`HighlightNote.label`), and offers its picture when it has
    /// words to draw.
    private func highlightRow(_ item: Item) -> some View {
        row(item, large: false)
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                if HighlightCopy.offers(item.highlight) {
                    Button { copy(item) } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .tint(.ptAccent)
                }
                Button { editingNote = item } label: {
                    Label(HighlightNote.label(item.highlight.note), systemImage: "square.and.pencil")
                }
                .tint(.ptAccent)
                if hasText(item) {
                    Button { shareImage(item) } label: {
                        Label("Share as Image", systemImage: "square.and.arrow.up")
                    }
                    .tint(.ptAccent)
                }
            }
    }

    /// What the share sheet is handed: exactly the highlights shown — the search words and the colour filter
    /// respected — as Markdown (`HighlightExport`).
    private var shareText: String {
        HighlightExport.shown(shownParts)
    }

    /// Write the highlights shown to a file named for the book (or the app) and hand it to the share sheet. Nothing
    /// leaves the phone until the reader shares it.
    private func share() {
        let parts = shownParts
        let text = HighlightExport.shown(parts)
        guard !text.isEmpty else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(HighlightExport.fileName(showing: parts))
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportFile = ShareItem(url: url)
        } catch {
            Log.error("highlights", "could not write the highlights export: \(error.localizedDescription)")
        }
    }

    /// Whether the highlight has words to draw: a quote card needs a passage (`QuoteCard.image`).
    private func hasText(_ item: Item) -> Bool {
        !item.highlight.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Draw the highlight with the reader's quote card — its words, the book's title and author, in the page colours
    /// the book is read in — and hand the picture to the share sheet. Nothing leaves the phone until the reader shares
    /// it.
    private func shareImage(_ item: Item) {
        let theme = (BookLooks.look(for: item.book.id) ?? ReaderSettings.load()).theme
        guard let image = QuoteCard.image(text: item.highlight.text, title: item.book.title,
                                          author: item.book.author, theme: theme) else { return }
        sharing = SharedImage(image: image)
    }

    /// Put the highlight on the pasteboard — its passage, with its note under it when it has one, or its note alone
    /// for one with no text (`HighlightCopy.words`) — ready to paste into another app. Its row opens the book at the
    /// highlight as it always did.
    private func copy(_ item: Item) {
        guard let words = HighlightCopy.words(item.highlight) else { return }
        UIPasteboard.general.string = words
    }

    /// Done on the note sheet: the note and colour onto the highlight as the book is stored now — a note emptied
    /// removes it and the standard yellow is kept as no colour (`HighlightNote.saving`) — and the catalogue written, the
    /// reader painting it when the book is next opened. The highlight's row takes the new colour when the sheet closes.
    private func setNote(_ note: String, color: HighlightColor, for item: Item) {
        library.mutate(item.book.id) { book in
            guard let i = book.highlights.firstIndex(where: { $0.id == item.highlight.id }) else { return }
            book.highlights[i] = HighlightNote.saving(note, color: color, on: book.highlights[i])
        }
    }

    @ViewBuilder
    private func row(_ item: Item, large: Bool) -> some View {
        let content = Button { open(item) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.highlight.text.isEmpty ? "Highlight" : item.highlight.text)
                    .font(large ? .body : .callout)
                    .lineLimit(large ? 8 : 4)
                    .multilineTextAlignment(.leading)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        Capsule().fill(HighlightColor(saved: item.highlight.color).color).frame(width: 4)
                    }
                if let note = item.highlight.note, !note.isEmpty {
                    Text(note).font(.footnote.italic()).foregroundStyle(.secondary).lineLimit(3)
                }
                Text([item.book.title, item.highlight.chapter].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the book at this highlight")
        // held: its words copied here, its note changed here, and a picture of just this passage when it has words to draw
        content.contextMenu {
            if HighlightCopy.offers(item.highlight) {
                Button { copy(item) } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
            }
            Button { editingNote = item } label: {
                Label(HighlightNote.label(item.highlight.note), systemImage: "square.and.pencil")
            }
            if hasText(item) {
                Button { shareImage(item) } label: {
                    Label("Share as Image", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private func open(_ item: Item) {
        OpenAt.request(item.highlight.locatorJSON, for: item.book.id)
        dismiss()
        // reached from Book Info (its Highlights row), the page under this goes too, the way its own Open does: the
        // reader used to open behind Book Info, which stayed up over it
        if router.detail != nil { router.detail = nil }
        // a book already open is closed first, so the reader that opens reads the request
        if router.reading?.id == item.book.id { router.reading = nil }
        DispatchQueue.main.async { router.openAfterDismissing(item.book, library: library) }
    }
}

/// A highlight's note and colour changed from the Highlights screen without opening its book: the passage in a quote
/// block at the top — its colour down the leading edge — the reader's five colour swatches under it, the note field
/// under those, and Cancel and Done in its bar. Tapping a swatch paints the leading edge at once; Done keeps the new
/// colour and the note on the book in the catalogue — emptied, the note is removed, the standard yellow is kept as no
/// colour (`HighlightNote`) — and Cancel leaves both as they were.
private struct HighlightNoteSheet: View {
    let highlight: Highlight
    let onDone: (HighlightColor, String) -> Void
    @State private var color: HighlightColor
    @State private var note: String
    @Environment(\.dismiss) private var dismiss

    init(highlight: Highlight, onDone: @escaping (HighlightColor, String) -> Void) {
        self.highlight = highlight
        self.onDone = onDone
        _color = State(initialValue: HighlightColor(saved: highlight.color))
        _note = State(initialValue: highlight.note ?? "")
    }

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    Text(highlight.text.isEmpty ? "Highlight" : highlight.text)
                        .font(.callout)
                        .lineLimit(8)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            Capsule().fill(color.color).frame(width: 4)
                        }
                }
                Section("Colour") {
                    HStack(spacing: 14) {
                        ForEach(HighlightColor.allCases) { choice in
                            Button { color = choice } label: {
                                Circle()
                                    .fill(choice.color)
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if color == choice {
                                            Image(systemName: "checkmark")
                                                .font(.footnote.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.label)
                            .accessibilityAddTraits(color == choice ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 2)
                }
                Section("Note") {
                    TextField("Add a note", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle(HighlightNote.label(highlight.note))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDone(color, note)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
