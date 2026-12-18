import SwiftUI

/// Series — every series either reader is part-way through, drawn as a page of the almanac, with how far this reader has
/// got; a new one is made here.
struct BMSeriesPage: View {
    @Environment(AppRouter.self) private var router
    @State private var series: [BMSeries]?
    @State private var failure: String?
    @State private var making = false
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(chapter: .series, title: "Series", deck: "The series you are part-way through, in order.",
                     refresh: load) {
            Button { making = true } label: {
                Label("New Series", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .ptButtonStyle()
            if let series {
                if series.isEmpty {
                    PTEmpty {
                        Label("No Series Yet", systemImage: "square.stack")
                    } description: {
                        Text("Make one, then file the books of it from your shelf in order.")
                    }
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(series) { card($0) }
                    }
                }
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .task { await load() }
        .sheet(isPresented: $making) {
            BMNewSeriesSheet { id in
                Task {
                    await load()
                    if let id { router.bmPath.append(.series(id)) }
                }
            }
        }
    }

    private func load() async {
        do {
            series = try await bookMaster.fetchSeries()
            failure = nil
        } catch {
            if series == nil { failure = error.localizedDescription }
        }
    }

    private func card(_ series: BMSeries) -> some View {
        NavigationLink(value: BMDestination.series(series.id)) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    PTIconTile(systemImage: "square.stack.fill", size: 40)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(series.name).font(.ptSerif(.headline)).multilineTextAlignment(.leading)
                        if let author = series.author, !author.isEmpty {
                            Text(author).font(.caption).foregroundStyle(Color.ptMuted).lineLimit(1)
                        }
                        PTRibbon(fraction: series.length > 0 ? Double(series.read) / Double(series.length) : 0)
                        Text(series.progressLabel).font(.ptFolio(.caption)).foregroundStyle(Color.ptMuted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.ptMuted.opacity(0.7))
                }
                .padding(.vertical, 12)
                BMRule()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// One series, in order, drawn as a page of the almanac: what is next, then every book with where this reader has it.
/// Books from the shelf are filed into it here, and taken out again.
struct BMSeriesScreen: View {
    let id: String
    @State private var detail: BMSeriesDetail?
    @State private var failure: String?
    @State private var filing = false
    @State private var unfiling: String?
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(above: "Series", title: detail?.series.name ?? "Series",
                     deck: detail.flatMap { $0.series.author.flatMap { $0.isEmpty ? nil : $0 } },
                     folio: detail?.progressLabel, refresh: load) {
            if let detail {
                PTRibbon(fraction: detail.fraction)
                if let next = detail.next { nextUp(next) }
                books(detail)
                Button { filing = true } label: {
                    Label("Add a Book from Your Shelf", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .ptButtonStyle()
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .navigationTitle(detail?.series.name ?? "Series")
        .task { await load() }
        .sheet(isPresented: $filing) {
            if let detail {
                BMFileIntoSeriesSheet(detail: detail) { Task { await load() } }
            }
        }
    }

    private func load() async {
        do {
            detail = try await bookMaster.fetchSeriesDetail(id)
            failure = nil
        } catch {
            if detail == nil { failure = error.localizedDescription }
        }
    }

    private func nextUp(_ entry: BMSeriesDetail.Entry) -> some View {
        BMSection(title: "Next up", folio: entry.position.map { "No. \($0)" }) {
            NavigationLink(value: BMDestination.book(entry.key)) {
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        BMCover(urls: entry.coverURLs, title: entry.title, author: entry.author, width: 60)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).font(.ptSerif(.headline)).multilineTextAlignment(.leading)
                            if let author = entry.author { Text(author).font(.caption).foregroundStyle(Color.ptMuted) }
                            if let status = entry.status { BMStatusBadge(status: status) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    BMRule()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func books(_ detail: BMSeriesDetail) -> some View {
        BMSection(title: "In order", folio: "\(detail.books.count)") {
            ForEach(detail.books) { entry in
                NavigationLink(value: BMDestination.book(entry.key)) {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Text(entry.position.map { String($0) } ?? "–")
                                .font(.ptFolio(.headline))
                                .foregroundStyle(Color.ptAccent)
                                .frame(width: 28)
                            BMCover(urls: entry.coverURLs, title: entry.title, author: entry.author, width: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.title)
                                    .font(.ptSerif(.subheadline))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: 6) {
                                    if let status = entry.status {
                                        BMStatusBadge(status: status)
                                    } else {
                                        Text("Not on your shelf").font(.caption2).foregroundStyle(Color.ptMuted)
                                    }
                                    if let rating = entry.rating, entry.status == "read" { BMStars(rating: rating, size: 9) }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)
                        BMRule()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .contextMenu {
                    Button(role: .destructive) { unfiling = entry.bookId } label: {
                        Label("Take Out of Series", systemImage: "minus.circle")
                    }
                }
                .confirmationDialog(
                    "Take “\(entry.title)” out of \(detail.series.name)?",
                    isPresented: Binding(get: { unfiling == entry.bookId }, set: { if !$0 { unfiling = nil } }),
                    titleVisibility: .visible
                ) {
                    Button("Take Out", role: .destructive) { unfile(entry) }
                }
            }
        }
    }

    private func unfile(_ entry: BMSeriesDetail.Entry) {
        unfiling = nil
        bookMaster.attempt {
            try await bookMaster.file(bookId: entry.bookId, inSeries: id, remove: true)
            await load()
        }
    }
}

/// A new series: its name, author and how many books it runs to.
struct BMNewSeriesSheet: View {
    let onMade: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var author = ""
    @State private var total = ""
    @State private var saving = false
    private let bookMaster = BookMaster.shared

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    TextField("Name", text: $name)
                    TextField("Author (optional)", text: $author)
                    TextField("Number of books (optional)", text: $total)
                        .keyboardType(.numberPad)
                }
            }
            .navigationTitle("New Series")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Make") { save() }
                        .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        saving = true
        Task {
            do {
                let id = try await bookMaster.addSeries(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                        author: author.trimmingCharacters(in: .whitespacesAndNewlines),
                                                        totalBooks: Int(total.trimmingCharacters(in: .whitespaces)))
                dismiss()
                onMade(id)
            } catch {
                bookMaster.notice = error.localizedDescription
                saving = false
            }
        }
    }
}

/// A book from the shelf filed into a series, at the end of it — the books by the series' author first.
struct BMFileIntoSeriesSheet: View {
    let detail: BMSeriesDetail
    let onFiled: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    private let bookMaster = BookMaster.shared

    var body: some View {
        let filed = Set(detail.books.map(\.bookId))
        let rows = BMShelfView.rows(bookMaster.shelfRows.filter { !filed.contains($0.bookId) },
                                    filter: .all, query: query, order: .title)
        let author = detail.series.author?.lowercased() ?? ""
        let ordered = author.isEmpty ? rows
            : rows.filter { ($0.author ?? "").lowercased() == author } + rows.filter { ($0.author ?? "").lowercased() != author }
        NavigationStack {
            PTList {
                ForEach(ordered) { row in
                    Button { file(row) } label: {
                        HStack(spacing: 12) {
                            BMCover(urls: row.coverURLs, title: row.title, author: row.author, width: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title).font(.subheadline.weight(.semibold))
                                if let a = row.author { Text(a).font(.caption).foregroundStyle(Color.ptMuted) }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .searchable(text: $query, prompt: "Title or author")
            .navigationTitle("Add to \(detail.series.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func file(_ row: BMShelfRow) {
        let position = (detail.books.compactMap(\.position).max() ?? detail.books.count) + 1
        let seriesId = detail.series.id
        bookMaster.attempt {
            try await bookMaster.file(bookId: row.bookId, inSeries: seriesId, position: position)
            onFiled()
        }
        dismiss()
    }
}
