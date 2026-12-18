import SwiftUI

/// The books coming down: from Google Drive, and the file coming down from a link — how far each has got, the ones
/// waiting their turn, and the ones that stopped — each with a way to call it off, or to try it again.
struct DownloadsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore
    private let downloads = DriveDownloads.shared
    private let links = LinkDownload.shared

    var body: some View {
        NavigationStack {
            PTList {
                if links.state == nil, rows.isEmpty {
                    PTEmpty(
                        "Nothing Is Downloading", systemImage: "icloud.and.arrow.down",
                        description: Text("Books coming down — from Google Drive, or from a link — show here."))
                        .listRowBackground(Color.clear)
                } else {
                    if let state = links.state {
                        Section {
                            linkRow(state)
                        } header: {
                            PTRunningHead(title: "From a Link")
                        } footer: {
                            Text("The file goes to your library when it has all come down.")
                        }
                    }
                    if !rows.isEmpty {
                        Section {
                            ForEach(rows, id: \.book.id) { row in
                                self.row(row.book, row.state)
                            }
                        } footer: {
                            Text("Two books come down at a time; the rest wait their turn.")
                        }
                    }
                }
            }
            .ptSoftScrollEdges()
            .navigationTitle("Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if downloads.busyCount > 0 || links.busy {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Cancel All", role: .destructive) {
                            downloads.cancelAll()
                            links.stop()
                        }
                    }
                }
            }
            // a book that is in, or a row that starts, eases rather than appearing under the finger
            .ptAnimation(.smooth(duration: 0.35), value: rows.map(\.book.id))
        }
        .presentationDetents([.medium, .large])
    }

    /// The books with a download on them: the ones coming down first, then the ones waiting their turn, then the
    /// ones that stopped — each in the library's own order.
    private var rows: [(book: Book, state: DriveDownloads.State)] {
        let states = downloads.states
        let live = library.books.compactMap { book in states[book.id].map { (book: book, state: $0) } }
        return live.filter { $0.state.failure == nil && !$0.state.waiting }
            + live.filter { $0.state.failure == nil && $0.state.waiting }
            + live.filter { $0.state.failure != nil }
    }

    private func row(_ book: Book, _ state: DriveDownloads.State) -> some View {
        HStack(spacing: 12) {
            BookCoverView(
                book: book, cover: library.coverThumbnail(for: book, maxPixels: 128), showsRibbons: false)
                .frame(width: 38, height: 57)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.title).font(.subheadline.weight(.medium)).lineLimit(2)
                if let failure = state.failure {
                    Text(failure)
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(3)
                } else if state.waiting {
                    Text("Waiting its turn")
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                } else {
                    if let fraction = state.fraction {
                        PTRibbon(fraction: fraction)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(progressLine(state))
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if state.failure == nil {
                Button { downloads.cancel(book.id) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(Color.ptMuted)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Cancel the download of “\(book.title)”")
            } else {
                Button("Try Again") { downloads.start(book, library: library) }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Try downloading “\(book.title)” again")
            }
        }
        .padding(.vertical, 2)
    }

    /// The file coming down from a link: its name, how far it has got, and the way to stop it.
    private func linkRow(_ state: LinkDownload.State) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.ptAccent)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 6) {
                Text(links.name ?? "A book from a link").font(.subheadline.weight(.medium)).lineLimit(2)
                if let fraction = state.fraction {
                    PTRibbon(fraction: fraction)
                } else {
                    ProgressView().controlSize(.small)
                }
                Text(linkLine(state))
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { links.stop() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(Color.ptMuted)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Cancel the download of “\(links.name ?? "the book")”")
        }
        .padding(.vertical, 2)
    }

    /// "412 MB of 1.2 GB", or "Downloading" when the server said nothing about the file's size.
    private func linkLine(_ state: LinkDownload.State) -> String {
        let got = GoogleDrive.sizeText(state.received)
        guard let total = state.total, total > 0 else { return "Downloading" }
        let all = GoogleDrive.sizeText(total)
        return got.isEmpty ? all : "\(got) of \(all)"
    }

    /// "412 MB of 1.2 GB · 4 of 12 files": what has come of what is on its way.
    private func progressLine(_ state: DriveDownloads.State) -> String {
        var parts: [String] = []
        let got = GoogleDrive.sizeText(state.received)
        let all = GoogleDrive.sizeText(state.total)
        if !got.isEmpty, !all.isEmpty { parts.append("\(got) of \(all)") }
        else if !all.isEmpty { parts.append(all) }
        if state.parts > 1 { parts.append("\(state.partsDone) of \(state.parts) files") }
        return parts.isEmpty ? "Downloading" : parts.joined(separator: " · ")
    }
}
