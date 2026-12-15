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

/// Every highlight in every book, searchable by colour and text — and a random one to come back to.
struct HighlightsHubView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var color: HighlightColor?
    @State private var revisitID: UUID?
    /// The Markdown file handed to the share sheet (`share`).
    @State private var exportFile: ShareItem?
    /// A highlight's quote card, drawn for the share sheet (`shareImage`).
    @State private var sharing: SharedImage?

    struct Item: Identifiable {
        let book: Book
        let highlight: Highlight
        var id: UUID { highlight.id }
    }

    private var all: [Item] {
        library.books.flatMap { book in book.highlights.map { Item(book: book, highlight: $0) } }
            .sorted { $0.highlight.createdAt > $1.highlight.createdAt }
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
                if query.isEmpty, color == nil, library.books.contains(where: { !$0.words.isEmpty }) {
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
                Section(shown.count == 1 ? "1 highlight" : "\(shown.count) highlights") {
                    ForEach(shown) { item in
                        row(item, large: false)
                            // a highlight with words to draw can be swiped for its picture, as it is held for one
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                if hasText(item) {
                                    Button { shareImage(item) } label: {
                                        Label("Share as Image", systemImage: "square.and.arrow.up")
                                    }
                                    .tint(.ptAccent)
                                }
                            }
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
            .navigationTitle("Highlights")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .searchable(text: $query, prompt: "Text, notes and books")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Colour", selection: $color) {
                            Text("All colours").tag(HighlightColor?.none)
                            ForEach(HighlightColor.allCases) { c in
                                Label(c.label, systemImage: "circle.fill").tint(c.color).tag(HighlightColor?.some(c))
                            }
                        }
                    } label: {
                        Image(systemName: color == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter by colour")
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
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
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
            return HighlightExport.Part(title: group.title, author: group.author, highlights: group.highlights)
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
        // a picture of just this passage, when it has words to draw
        if hasText(item) {
            content.contextMenu {
                Button { shareImage(item) } label: {
                    Label("Share as Image", systemImage: "square.and.arrow.up")
                }
            }
        } else {
            content
        }
    }

    private func open(_ item: Item) {
        OpenAt.request(item.highlight.locatorJSON, for: item.book.id)
        dismiss()
        // a book already open is closed first, so the reader that opens reads the request
        if router.reading?.id == item.book.id { router.reading = nil }
        DispatchQueue.main.async { router.openAfterDismissing(item.book, library: library) }
    }
}
