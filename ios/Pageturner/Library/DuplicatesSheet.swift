import SwiftUI

/// Copies of one book, with a button to fold them into the one worth keeping.
struct DuplicatesSheet: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @State private var groups: [[Book]] = []
    @State private var confirming: [Book]?

    var body: some View {
        NavigationStack {
            PTList {
                if groups.isEmpty {
                    ContentUnavailableView(
                        "No Duplicates", systemImage: "checkmark.circle",
                        description: Text("Every book in the library is a different one."))
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(groups, id: \.first?.id) { group in
                        Section {
                            ForEach(Array(group.enumerated()), id: \.element.id) { index, book in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(book.title).font(.body.weight(index == 0 ? .semibold : .regular)).lineLimit(2)
                                        Text(detail(book, keep: index == 0))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if index == 0 {
                                        Text("Keep").font(.caption.weight(.semibold)).foregroundStyle(Color.ptAccent)
                                    }
                                }
                            }
                            Button("Merge into one") { confirming = group }
                                // asked over this group's button (iOS 26 draws a dialog over the view it belongs to)
                                .confirmationDialog(
                                    "Merge these copies?",
                                    isPresented: Binding(get: { confirming?.first?.id == group.first?.id },
                                                         set: { if !$0 { confirming = nil } }),
                                    titleVisibility: .visible
                                ) {
                                    Button("Merge, keep the first", role: .destructive) { merge(group) }
                                } message: {
                                    Text("\(group.count - 1) extra \(group.count == 2 ? "copy is" : "copies are") removed from this device.")
                                }
                        } footer: {
                            Text("Highlights, bookmarks and shelves are kept; the extra files are deleted.")
                        }
                    }
                }
            }
            .ptSoftScrollEdges()
            .navigationTitle("Duplicates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { groups = library.duplicateGroups() }
        }
        .presentationDetents([.medium, .large])
    }

    private func merge(_ group: [Book]) {
        // the copies merged away are put away like any removed book (a voice, the player, an open reader)
        for other in group.dropFirst() { router.putAway(other.id) }
        library.merge(keep: group[0].id, removing: group.dropFirst().map(\.id))
        groups = library.duplicateGroups()
    }

    private func detail(_ book: Book, keep: Bool) -> String {
        var parts = [book.ext.uppercased()]
        // why a less-advanced copy is the one kept: the other one's file has gone
        if library.hasNoFile(book) { parts.append("no file") }
        if let p = book.progression, p > 0 { parts.append("\(Int((p * 100).rounded()))%") }
        let marks = book.highlights.count + book.bookmarks.count
        if marks > 0 { parts.append("\(marks) marked") }
        parts.append("added " + book.addedAt.formatted(date: .abbreviated, time: .omitted))
        return parts.joined(separator: " · ")
    }
}

/// The nudge to save a copy of the library somewhere else.
struct BackupReminder: View {
    let onBackUp: () -> Void
    let onLater: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // a side column of buttons leaves the text a sliver at accessibility sizes — stack instead
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.checkmark").foregroundStyle(Color.ptAccent)
                    Text("Back up your library").font(.subheadline.weight(.semibold))
                }
                Text("A sideloaded app can be wiped when its signing lapses. A backup keeps your books, places and highlights.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    Button("Back Up", action: onBackUp).font(.subheadline.weight(.semibold))
                    Button("Later", action: onLater).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .ptCard(cornerRadius: 18, tint: .ptAccent)
        } else {
            HStack(spacing: 12) {
                Image(systemName: "externaldrive.badge.checkmark").foregroundStyle(Color.ptAccent).font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Back up your library").font(.subheadline.weight(.semibold))
                    Text("A sideloaded app can be wiped when its signing lapses. A backup keeps your books, places and highlights.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    Button("Back Up", action: onBackUp).font(.subheadline.weight(.semibold))
                    Button("Later", action: onLater).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .ptCard(cornerRadius: 18, tint: .ptAccent)
        }
    }
}
