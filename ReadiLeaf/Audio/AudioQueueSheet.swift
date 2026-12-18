import SwiftUI

/// The audiobooks waiting to play, next first: tap to jump to one, take it off the line, or clear the lot. The queue
/// itself is `AudioQueue`, kept between launches; this is only a view of it.
struct AudioQueueSheet: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var queue = AudioQueue.shared
    @Environment(\.dismiss) private var dismiss

    /// The queued books in order, a book gone from the library left out.
    private var items: [Book] {
        let byID = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0) })
        return queue.items.compactMap { byID[$0] }
    }

    var body: some View {
        NavigationStack {
            PTList {
                ForEach(items) { book in
                    row(book)
                }
                .onMove { offsets, destination in
                    queue.move(from: offsets, to: destination)
                }
                .onDelete { offsets in
                    for index in offsets { queue.drop(items[index].id) }
                }
            }
            .environment(\.editMode, .constant(.active))
            .ptSoftScrollEdges()
            .overlay {
                if items.isEmpty {
                    PTEmpty {
                        Label("Nothing Queued", systemImage: "square.stack")
                    } description: {
                        Text("Play Next or Add to Queue on an audiobook's hold menu to line it up.")
                    }
                }
            }
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !items.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear") { queue.clear() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                // a book removed elsewhere while the sheet was away has nothing left to play
                queue.prune(available: Set(library.books.map(\.id)))
            }
        }
    }

    private func row(_ book: Book) -> some View {
        Button {
            // books already obey their file being gone from another route; a queued book that has no file is just skipped
            PlaybackCoordinator.shared.start(book, library: library)
            queue.drop(book.id)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                BookCoverView(book: book, cover: library.coverThumbnail(for: book, maxPixels: 128), showsRibbons: false)
                    .frame(width: 34, height: 51)
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title)
                        .font(.ptSerif(.subheadline))
                        .lineLimit(2)
                    Text(book.author.isEmpty ? (book.series ?? "") : book.author)
                        .font(.caption2)
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let p = book.progression, p > 0 {
                    Text("\(Int((p * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.ptMuted)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays it and takes it off the queue")
    }
}