import SwiftUI

/// Profile — the reader on BookMaster, drawn here: the name the other reader sees (changed here), the counts, every
/// quote and note kept, the library exported as a spreadsheet or BookMaster's archive, the chat and the other apps,
/// and BookMaster's own site for whatever it has that is not drawn here.
struct BMProfilePage: View {
    @Environment(AppRouter.self) private var router
    @State private var overview: BMOverview?
    @State private var renaming = false
    @State private var newName = ""
    @State private var exporting: Bool?
    @State private var shareItem: ShareItem?
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(refresh: load) {
            hero
            if let stats = overview?.stats { figures(stats) }
            section("Your words") {
                NavigationLink(value: BMDestination.kept) {
                    row("Quotes & notes", symbol: "quote.opening")
                }
                .buttonStyle(PressableStyle())
            }
            section("Export your library") {
                Button { export(csv: true) } label: {
                    row(exporting == true ? "Exporting…" : "Spreadsheet (CSV)", symbol: "tablecells")
                }
                .buttonStyle(PressableStyle())
                Button { export(csv: false) } label: {
                    row(exporting == false ? "Exporting…" : "BookMaster archive (JSON)", symbol: "archivebox")
                }
                .buttonStyle(PressableStyle())
            }
            .disabled(exporting != nil)
            section("The suite") {
                Button { router.showChat = true; Notifier.shared.noteChatOpened() } label: {
                    row("Chat", symbol: "bubble.left.and.bubble.right.fill")
                }
                .buttonStyle(PressableStyle())
                ForEach(BMWebApp.allCases.filter { $0 != .bookmaster }) { app in
                    Button { router.browser = BMWebLaunch(app: app, url: nil) } label: {
                        row(app.name, symbol: app.symbol)
                    }
                    .buttonStyle(PressableStyle())
                }
                Button { router.browser = BMWebLaunch(app: .bookmaster, url: nil) } label: {
                    row("BookMaster on the web", symbol: "safari")
                }
                .buttonStyle(PressableStyle())
                Button { router.showSettings = true } label: {
                    row("Account, sync & notifications", symbol: "gearshape.fill")
                }
                .buttonStyle(PressableStyle())
            }
        }
        .task { await load() }
        .alert("Your Name", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { rename() }
        } message: {
            Text("What the other reader sees, in every app.")
        }
        .sheet(item: $shareItem) { ShareSheet(items: [$0.url]) }
    }

    private func load() async {
        if let fresh = try? await bookMaster.fetchOverview() { overview = fresh }
    }

    private var name: String { bookMaster.user?.displayName ?? bookMaster.user?.username ?? "Reader" }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            PTEyebrow("BookMaster", colour: .white.opacity(0.92))
            Text(name).font(.ptDisplay(.largeTitle)).fixedSize(horizontal: false, vertical: true)
            if let username = bookMaster.user?.username, username != name {
                Text("@\(username)").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
            }
            Button {
                newName = name
                renaming = true
            } label: {
                Label("Change Name", systemImage: "pencil")
            }
            .buttonStyle(PTHeroButtonStyle())
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .ptHero(cornerRadius: 26)
    }

    private func figures(_ h: BMHeadline) -> some View {
        HStack(spacing: 10) {
            BMFigure(title: "Finished", value: BMNumber.grouped(h.booksFinished))
            BMFigure(title: "Streak", value: h.currentStreak == 1 ? "1 day" : "\(h.currentStreak) days")
            BMFigure(title: "Quotes", value: BMNumber.grouped(h.quotesSaved))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PTRunningHead(title: title, folio: nil)
            content()
        }
    }

    private func row(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            PTIconTile(systemImage: symbol, size: 32)
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(Color.ptMuted)
        }
        .padding(12)
        .ptCard(cornerRadius: 16)
        .contentShape(Rectangle())
    }

    private func rename() {
        let wanted = newName
        bookMaster.attempt { try await bookMaster.rename(wanted) }
    }

    /// The library as BookMaster exports it, into a file for the share sheet (Files, Numbers, AirDrop).
    private func export(csv: Bool) {
        exporting = csv
        Task {
            defer { exporting = nil }
            do {
                let data = try await bookMaster.export(csv: csv)
                let day = BMNumber.day(ISO8601DateFormatter().string(from: Date()))?.replacingOccurrences(of: " ", with: "-") ?? "export"
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("BookMaster-\(day).\(csv ? "csv" : "json")")
                try data.write(to: url, options: .atomic)
                shareItem = ShareItem(url: url)
            } catch {
                bookMaster.notice = error.localizedDescription
            }
        }
    }
}

/// Every quote and note kept, newest first, searchable — each can be copied, shared or taken back.
struct BMKeptPage: View {
    @State private var kept: [BMKept]?
    @State private var failure: String?
    @State private var query = ""
    @State private var removing: String?
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(refresh: load) {
            if let kept {
                let words = query.lowercased().split(separator: " ").map(String.init)
                let shown = kept.filter { entry in
                    let hay = "\(entry.content) \(entry.title ?? "") \(entry.author ?? "")".lowercased()
                    return words.allSatisfy { hay.contains($0) }
                }
                if kept.isEmpty {
                    ContentUnavailableView {
                        Label("No Quotes Yet", systemImage: "quote.opening")
                    } description: {
                        Text("Quotes you keep from your books — here, in the reader, or in BookMaster — gather here.")
                    }
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(shown) { entry in
                            card(entry)
                        }
                    }
                }
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .navigationTitle("Quotes & Notes")
        .searchable(text: $query, prompt: "Words, book or author")
        .task { await load() }
    }

    private func load() async {
        do {
            kept = try await bookMaster.fetchKept()
            failure = nil
        } catch {
            if kept == nil { failure = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func card(_ entry: BMKept) -> some View {
        let shared = entry.isNote ? entry.content
            : "“\(entry.content)”" + (entry.title.map { " — \($0)\(entry.author.map { ", \($0)" } ?? "")" } ?? "")
        let card = BMKeptCard(entry: entry, showsBook: true)
            .contextMenu {
                Button { UIPasteboard.general.string = entry.content } label: { Label("Copy", systemImage: "doc.on.doc") }
                ShareLink(item: shared) { Label("Share", systemImage: "square.and.arrow.up") }
                Button(role: .destructive) { removing = entry.id } label: {
                    Label(entry.isNote ? "Remove Note" : "Remove Quote", systemImage: "trash")
                }
            }
            .modifier(BMEntryDialog(id: entry.id, title: entry.isNote ? "Remove this note?" : "Remove this quote?",
                                    removing: $removing) { remove(entry) })
        if let pin = entry.userBookId {
            NavigationLink(value: BMDestination.book(.pin(pin))) { card }
                .buttonStyle(PressableStyle())
        } else {
            card
        }
    }

    private func remove(_ entry: BMKept) {
        removing = nil
        bookMaster.attempt {
            try await bookMaster.removeEntry(kind: "quote", id: entry.id)
            kept?.removeAll { $0.id == entry.id }
        }
    }
}
