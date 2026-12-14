import ReadiumShared
import SwiftUI

/// Every bookmark in every book, newest first — the places marked while reading, from one screen. A row says which
/// book it is in, the chapter it marks, a line of the page it keeps and when it was made: tapping one opens the book
/// there, swiping one away forgets it. The bookmarks themselves are the ones each book already keeps
/// (`Book.bookmarks`), so the list is only a view of them.
struct BookmarksView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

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
            }
        }
        .ptSoftScrollEdges()
        .overlay {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("No Bookmarks Yet", systemImage: "bookmark")
                } description: {
                    Text("While reading, tap the bookmark button over the page — or open Contents → Bookmarks — to mark a place, and it shows up here.")
                }
            }
        }
        .navigationTitle("Bookmarks")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// One bookmark: the book, the chapter, a line of the page, and when it was made.
    private func row(_ item: Item) -> some View {
        Button { open(item) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "bookmark.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.ptAccent)
                    .frame(width: 22)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.book.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(item.bookmark.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let line = line(item.bookmark) {
                        Text(line)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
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
        .accessibilityHint("Opens the book at this bookmark")
    }

    /// The line the bookmark marks — the locator's own text, when the reader kept one.
    private func line(_ bookmark: Bookmark) -> String? {
        guard let locator = try? Locator(jsonString: bookmark.locatorJSON) else { return nil }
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

    /// Open the book at the bookmark — whatever shows this (the library's sheet, Settings) is put away first, so the
    /// reader is what comes up.
    private func open(_ item: Item) {
        OpenAt.request(item.bookmark.locatorJSON, for: item.book.id)
        // a book already open is closed first, so the reader that opens reads the request
        if router.reading?.id == item.book.id { router.reading = nil }
        router.showSettings = false
        // a pushed page is left behind as well as the sheet it may be in
        dismiss()
        DispatchQueue.main.async { router.openAfterDismissing(item.book, library: library) }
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
