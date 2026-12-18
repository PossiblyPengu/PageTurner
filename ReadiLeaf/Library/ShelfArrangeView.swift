import SwiftUI

/// A shelf being arranged, carried to the sheet that arranges it.
struct ShelfArrangeTarget: Identifiable {
    let id = UUID()
    let shelf: String
}

/// A shelf in the reader's own order: the books are dragged where they belong, and every move is kept as it is made
/// (`LibraryStore.setShelfOrder`), so the shelf reads that way from then on — in the grid, the bookcase and the list.
struct ShelfArrangeView: View {
    let shelf: String
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    /// The order being arranged: every id of the shelf, first to last.
    @State private var order: [UUID] = []

    /// The shelf's books in the order on screen — a book added since, not in the order yet, stands at the end.
    private var books: [Book] {
        BookSort.inOrder(library.books.filter { $0.collections.contains(shelf) }, order: order)
    }

    /// The shelf as it is now: the order already arranged for it, when it has one, and the library's otherwise.
    private var currentOrder: [UUID] {
        let on = library.books.filter { $0.collections.contains(shelf) }
        let arranged = library.shelfOrder(shelf) ?? on.map(\.id)
        return BookSort.inOrder(on, order: arranged).map(\.id)
    }

    var body: some View {
        NavigationStack {
            PTList {
                Section {
                    ForEach(books) { book in
                        row(book)
                    }
                    .onMove { from, to in
                        order = books.map(\.id)
                        order.move(fromOffsets: from, toOffset: to)
                        library.setShelfOrder(order, for: shelf)
                    }
                } footer: {
                    Text(books.count > 1 ? "Drag a book by its handle to move it. The shelf keeps this order."
                                         : "A shelf takes its order once there are a few books on it.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(shelf)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        library.setShelfOrder(order, for: shelf)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .onAppear {
            guard order.isEmpty else { return }
            order = currentOrder
            // a shelf never arranged is laid out as it stands, so the first drag moves it from what the reader saw
            library.setShelfOrder(order, for: shelf)
        }
    }

    private func row(_ book: Book) -> some View {
        HStack(spacing: 12) {
            BookCoverView(book: book, cover: library.coverThumbnail(for: book, maxPixels: 128), showsRibbons: false)
                .frame(width: 34, height: 51)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.ptSerif(.subheadline))
                    .lineLimit(2)
                let byline = book.author.isEmpty ? (book.series ?? "") : book.author
                if !byline.isEmpty {
                    Text(byline)
                        .font(.caption2)
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(book.author.isEmpty ? book.title : "\(book.title), \(book.author)")
    }
}
