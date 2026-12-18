import SwiftUI

/// A bookmark's note and its colour, named from a small sheet: held from the reader's bookmark button, or opened from
/// a bookmark's row in the Bookmarks list. The page's place is said at the top in its colour, the five colours under
/// it (the standard yellow for a bookmark never coloured), and the note under those. Cancel leaves both as they were.
struct BookmarkNoteSheet: View {
    let bookmark: Bookmark
    /// The book it is in: said under the place in the library's list, left out in the reader, where the book is the page.
    var bookTitle: String?
    /// The book's chapter or page, said in the sheet's title.
    var place: String?
    let onDone: (HighlightColor, String) -> Void
    @State private var color: HighlightColor
    @State private var note: String
    @Environment(\.dismiss) private var dismiss

    init(bookmark: Bookmark, bookTitle: String? = nil, place: String? = nil,
         onDone: @escaping (HighlightColor, String) -> Void) {
        self.bookmark = bookmark
        self.bookTitle = bookTitle
        self.place = place
        self.onDone = onDone
        _color = State(initialValue: BookmarkNote.colour(bookmark))
        _note = State(initialValue: bookmark.note ?? "")
    }

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(place ?? bookmark.title)
                            .font(.callout)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                        if let bookTitle {
                            Text(bookTitle)
                                .font(.caption)
                                .foregroundStyle(Color.ptMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color.color).frame(width: 4)
                    }
                }
                Section(head: "Colour") {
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
                Section(head: "Note") {
                    TextField("Add a note", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle(BookmarkNote.label(bookmark.note))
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

/// The colour a bookmark's row leads with (`BookmarkNote.colour`), as a stripe beside it.
struct BookmarkColourStripe: View {
    let bookmark: Bookmark

    var body: some View {
        Capsule()
            .fill(BookmarkNote.colour(bookmark).color)
            .frame(width: 3)
            .accessibilityHidden(true)
    }
}
