import ReadiumShared
import SwiftUI

/// Every bookmark in every book, newest first — the places marked while reading and the moments marked while
/// listening, from one screen. A row says which book it is in, the chapter it marks and when it was made: a page's
/// keeps a line of it, an audiobook's wears a headphones mark with its chapter and time. Tapping a bookmark opens
/// the book there — the player, for an audiobook's, playing from that moment — and swiping one away forgets it.
/// The bookmarks themselves are the ones each book already keeps (`Book.bookmarks`), so the list is only a view of
/// them.
struct BookmarksView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    /// The bookmark whose note and colour are being named (`BookmarkNoteSheet`).
    @State private var naming: Item?

    /// A bookmark and the book it is in.
    struct Item: Identifiable {
        let book: Book
        let bookmark: Bookmark
        var id: UUID { bookmark.id }
    }

    /// Every bookmark in the library, newest first.
    private var all: [Item] {
        library.books
            .flatMap { book in book.bookmarks.map { Item(book: book, bookmark: $0) } }
            .sorted { $0.bookmark.createdAt > $1.bookmark.createdAt }
    }

    var body: some View {
        let items = all
        PTList {
            ForEach(items) { item in
                row(item)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { remove(item) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    // the note and colour, without opening the book
                    .swipeActions(edge: .leading) {
                        Button { naming = item } label: {
                            Label(BookmarkNote.label(item.bookmark.note), systemImage: "text.bubble")
                        }
                        .tint(.ptDenim)
                    }
                    .contextMenu {
                        Button { naming = item } label: {
                            Label(BookmarkNote.label(item.bookmark.note), systemImage: "text.bubble")
                        }
                        colourMenu(item)
                    }
            }
        }
        .ptSoftScrollEdges()
        .overlay {
            if items.isEmpty {
                PTEmpty {
                    Label("No Bookmarks Yet", systemImage: "bookmark")
                } description: {
                    Text("While reading, tap the bookmark button over the page — or hold it to add a note and a colour — and it shows up here.")
                }
            }
        }
        .navigationTitle("Bookmarks")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $naming) { item in
            // the list is read from the library, so the row takes the note and colour just kept as the sheet closes
            BookmarkNoteSheet(bookmark: item.bookmark, bookTitle: item.book.title, place: item.bookmark.title) { color, note in
                setNote(note, color: color, for: item)
            }
        }
    }

    /// Done on the sheet: the note and colour onto the bookmark as the book is stored now — a note emptied removes
    /// it, and the standard yellow is kept as no colour (`BookmarkNote`) — and the catalogue written.
    private func setNote(_ note: String, color: HighlightColor, for item: Item) {
        guard let book = library.books.first(where: { $0.id == item.book.id }),
              let bm = book.bookmarks.first(where: { $0.id == item.bookmark.id })
        else { return }
        let saved = BookmarkNote.saving(note, color: color, on: bm)
        library.setBookmark(saved, in: book.id)
        // the list is read from the library, so the row takes the note and colour as the sheet closes
    }

    /// Recolour from the row itself: the standard yellow kept as no colour, as the sheet writes it.
    private func colourMenu(_ item: Item) -> some View {
        Menu {
            let current = BookmarkNote.colour(item.bookmark)
            ForEach(HighlightColor.allCases) { choice in
                Button {
                    setNote(item.bookmark.note ?? "", color: choice, for: item)
                } label: {
                    Label(choice.label, systemImage: current == choice ? "checkmark.circle.fill" : "circle.fill")
                }
            }
        } label: {
            Label("Change Colour", systemImage: "paintpalette")
        }
    }

    /// One bookmark: its colour, the book, the chapter, a line of the page, its note, and when it was made.
    private func row(_ item: Item) -> some View {
        Button { open(item) } label: {
            HStack(alignment: .top, spacing: 12) {
                // the colour the bookmark is marked in, down its leading edge
                BookmarkColourStripe(bookmark: item.bookmark)
                    .frame(minHeight: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.book.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        // an audiobook's moment wears the headphones mark its book does
                        if item.bookmark.audioPosition != nil {
                            Image(systemName: "headphones")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.ptMuted)
                                .accessibilityLabel("Audiobook")
                        }
                        Text(item.bookmark.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.ptMuted)
                            .lineLimit(1)
                    }
                    if let line = line(item.bookmark) {
                        Text(line)
                            .font(.callout)
                            .foregroundStyle(Color.ptMuted)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    if let note = item.bookmark.note, !note.isEmpty {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    Text(detail(item))
                        .font(.caption2)
                        .foregroundStyle(Color.ptMuted)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(item.bookmark.audioPosition != nil
                           ? "Opens the player at this bookmark" : "Opens the book at this bookmark")
    }

    /// The line the bookmark marks — the locator's own text, when the reader kept one.
    private func line(_ bookmark: Bookmark) -> String? {
        guard !bookmark.locatorJSON.isEmpty,
              let locator = try? Locator(jsonString: bookmark.locatorJSON) else { return nil }
        let text = [locator.text.before, locator.text.highlight, locator.text.after]
            .compactMap { $0 }
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    /// "12 Mar 2026 · 34% through", or just the date when the place was never measured.
    private func detail(_ item: Item) -> String {
        let date = item.bookmark.createdAt.formatted(date: .abbreviated, time: .omitted)
        guard let progression = item.bookmark.progression, progression > 0 else { return date }
        let percent = Int((min(max(progression, 0), 1) * 100).rounded())
        return "\(date) · \(percent)% through"
    }

    /// Open the bookmark — whatever shows this (the library's sheet, Settings) is put away first, so the reader or
    /// the player is what comes up. An audiobook's bookmark opens the player at its moment and plays from there,
    /// never the reader; a Drive audiobook streams from that moment.
    private func open(_ item: Item) {
        let book = library.books.first { $0.id == item.book.id } ?? item.book
        if book.isAudio {
            if let moment = item.bookmark.audioPosition, !library.hasNoFile(book) {
                AudioStartAt.request(moment: moment, for: book.id)
            }
        } else {
            OpenAt.request(item.bookmark.locatorJSON, for: book.id)
        }
        // a book already open is closed first, so the reader or player that opens takes the request
        if router.reading?.id == book.id { router.reading = nil }
        router.showSettings = false
        // a pushed page is left behind as well as the sheet it may be in
        dismiss()
        DispatchQueue.main.async {
            if book.isAudio, library.inCloud.contains(book.id), !library.hasNoFile(book) {
                router.stream(book, library: library)
            } else {
                router.openAfterDismissing(book, library: library)
            }
        }
    }

    /// Forget one bookmark: it goes from the book that kept it, and from this list with it.
    private func remove(_ item: Item) {
        library.mutate(item.book.id) { $0.bookmarks.removeAll { $0.id == item.bookmark.id } }
    }
}

/// The Bookmarks list as a sheet over the library, with the way out.
struct BookmarksSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BookmarksView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}
