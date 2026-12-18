import SwiftUI

/// A book's page — BookMaster's `/library/<id>`, drawn as a page of the almanac: the catalogue's facts, where it stands
/// on the shelf (moved, rated, put on Up next here), the way into it when this iPhone has it, where the other reader
/// has it, the sittings and quotes logged against it (each can be taken back), and the shared thread, with notes
/// further on than this reader has got sealed until asked. A book that is not on the shelf (one on the other reader's, a
/// series member) goes on a shelf from here.
struct BMBookScreen: View {
    let key: BMBookKey
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @State private var page: BMBookPage?
    @State private var failure: String?
    @State private var reveal = false
    @State private var draft = ""
    @State private var posting = false
    @State private var suggesting = false
    @State private var confirmRemove = false
    @State private var offShelf = false
    @State private var removingEntry: String?
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(above: "Shelf", title: page?.title ?? "Book", deck: page?.author, refresh: load) {
            if let page {
                content(page)
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .navigationTitle(page?.title ?? "Book")
        .task { await load() }
        .sheet(isPresented: $suggesting) {
            if let page { BMSuggestSheet(ref: bookRef(page)) }
        }
    }

    private func load() async {
        do {
            page = try await bookMaster.fetchBook(key, reveal: reveal)
            failure = nil
        } catch {
            if page == nil { failure = error.localizedDescription }
        }
    }

    /// The reader's own row, as the kept shelf has it now (so a change made here shows at once), else as the page came.
    private func shelfRow(_ page: BMBookPage) -> BMShelfRow? {
        guard !offShelf, let stored = page.book else { return nil }
        return bookMaster.shelfRows.first { $0.userBookId == stored.userBookId } ?? stored
    }

    private func bookRef(_ page: BMBookPage) -> BMBookRef {
        let row = shelfRow(page)
        let catalogue = page.catalogue
        return BMBookRef(title: page.title, author: page.author ?? "", isbn: row?.isbn ?? catalogue?.isbn,
                         openLibraryId: row?.openLibraryId ?? catalogue?.openLibraryId, userBookId: row?.userBookId,
                         publishedYear: catalogue?.publishedYear, totalPages: catalogue?.totalPages)
    }

    @ViewBuilder
    private func content(_ page: BMBookPage) -> some View {
        let row = shelfRow(page)
        let book = row.flatMap { r in BMShelfView.books(for: [r], in: library.books)[r.userBookId] }
        header(page, row: row)
        actions(page, row: row, book: book)
        if let theirs = page.theirs { theirsCard(theirs) }
        if let blurb = page.catalogue?.description ?? row?.description, !blurb.isEmpty {
            BMSection(title: "About") {
                Text(blurb)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if let genres = page.catalogue?.genres, !genres.isEmpty {
            BMChips(words: Array(genres.prefix(8)))
        }
        sittings(page.sittings)
        kept(page.kept)
        thread(page)
    }

    /// The book on the page: its jacket, where the other reader has it, and the facts the catalogue keeps beside it.
    private func header(_ page: BMBookPage, row: BMShelfRow?) -> some View {
        let catalogue = page.catalogue
        var guesses: [URL] = catalogue?.coverUrl.flatMap { URL(string: $0) }.map { [$0] } ?? []
        guesses += CoverLinks.isbn(catalogue?.isbn)
        guesses += CoverLinks.openLibraryWork(catalogue?.openLibraryId)
        let urls = row?.coverURLs ?? guesses
        var factList: [String] = []
        if let year = catalogue?.publishedYear { factList.append(String(year)) }
        if let pages = catalogue?.totalPages ?? row?.totalPages { factList.append("\(BMNumber.grouped(pages)) pages") }
        let facts = factList.joined(separator: " · ")
        return HStack(alignment: .top, spacing: 16) {
            BMCover(urls: urls, title: page.title, author: page.author, width: 108)
            VStack(alignment: .leading, spacing: 6) {
                if let author = page.author, !author.isEmpty {
                    Text(author).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ptMuted)
                }
                if !facts.isEmpty {
                    Text(facts).font(.ptFolio(.caption)).foregroundStyle(Color.ptMuted)
                }
                if let row {
                    BMStatusBadge(status: row.status).padding(.top, 2)
                    if row.status == "reading",
                       let percent = BMPercent.through(currentPage: nil, totalPages: nil, percent: row.percent, audio: row.isAudio) {
                        PTRibbon(fraction: percent / 100).padding(.top, 4)
                        Text(BMPercent.label(percent) ?? "Just started")
                            .font(.ptFolio(.caption))
                            .foregroundStyle(Color.ptMuted)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// What can be done with it: read it here, its shelf, stars, Up next, suggesting it — or putting it on a shelf.
    @ViewBuilder
    private func actions(_ page: BMBookPage, row: BMShelfRow?, book: Book?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let book {
                Button { router.open(book, library: library) } label: {
                    Label(book.isAudio ? "Listen on iPhone" : "Read on iPhone", systemImage: book.isAudio ? "headphones" : "book.fill")
                        .frame(maxWidth: .infinity)
                }
                .ptButtonStyle(prominent: true)
            }
            if let row {
                shelfControls(row, book: book)
            } else {
                addMenu(page)
            }
            Button { suggesting = true } label: {
                Label("Suggest to the Other Reader", systemImage: "paperplane").frame(maxWidth: .infinity)
            }
            .ptButtonStyle()
        }
    }

    private func shelfControls(_ row: BMShelfRow, book: Book?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // wrapped, not scrolled: a sideways row was cut through a word at the card's edge ("Abando…")
            BMFlow(spacing: 8) {
                ForEach(BMShelfStatus.allCases) { status in
                    Button {
                        bookMaster.setStatus(status, pin: row.userBookId, book: book, library: library)
                    } label: {
                        Text(status.label).font(.footnote.weight(.semibold)).ptChip(row.status == status.rawValue)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(row.status == status.rawValue ? .isSelected : [])
                }
            }
            HStack {
                BMStars(rating: row.rating, size: 22) { stars in
                    bookMaster.rate(stars, pin: row.userBookId, book: book, library: library)
                }
                Spacer()
                if row.status != "reading" {
                    Button {
                        bookMaster.toggleUpNext(pin: row.userBookId, book: book, library: library)
                    } label: {
                        Label(row.upNext == nil ? "Up Next" : "Up Next \(row.upNext ?? 0)",
                              systemImage: row.upNext == nil ? "text.badge.plus" : "text.badge.checkmark")
                            .font(.footnote.weight(.semibold))
                    }
                    .ptButtonStyle()
                }
            }
            Button(role: .destructive) { confirmRemove = true } label: {
                Label("Remove from Shelf…", systemImage: "trash").font(.footnote)
            }
            .confirmationDialog("Remove “\(row.title)” from your BookMaster shelf?", isPresented: $confirmRemove,
                                titleVisibility: .visible) {
                Button("Remove from Shelf", role: .destructive) {
                    bookMaster.unshelve(pin: row.userBookId, book: book, library: library)
                    offShelf = true
                }
            }
        }
    }

    private func addMenu(_ page: BMBookPage) -> some View {
        Menu {
            ForEach(BMShelfStatus.allCases.filter { $0 != .abandoned }) { status in
                Button(status.label) { add(page, as: status) }
            }
        } label: {
            Label("Add to Your Shelf", systemImage: "plus").frame(maxWidth: .infinity)
        }
        .menuStyle(.button)
        .ptButtonStyle(prominent: true)
    }

    private func add(_ page: BMBookPage, as status: BMShelfStatus) {
        var made = bookRef(page)
        made.userBookId = nil
        made.bookDescription = page.catalogue?.description
        var extra: [String: Any] = [:]
        if let cover = page.catalogue?.coverUrl { extra["cover_url"] = cover }
        bookMaster.attempt {
            let answer = try await bookMaster.shelve(ref: made, status: status, extra: extra)
            offShelf = false
            if let row = answer.userBook { self.page?.book = row }
            bookMaster.notice = "“\(page.title)” is on your \(status.label) shelf."
        }
    }

    private func theirsCard(_ theirs: BMTheirs) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                PTIconTile(systemImage: "person.2.fill", size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(theirs.name) · \(BMShelf.label(forStatus: theirs.status))")
                        .font(.ptSerif(.subheadline))
                    if theirs.status == "read", let rating = theirs.rating {
                        BMStars(rating: rating, size: 11)
                    } else if let percent = BMPercent.label(BMPercent.through(currentPage: nil, totalPages: nil,
                                                                            percent: theirs.percent, audio: false)) {
                        Text(percent).font(.ptFolio(.caption)).foregroundStyle(Color.ptMuted)
                    }
                    if let day = BMNumber.day(theirs.finishDate) {
                        Text("Finished \(day)").font(.caption).foregroundStyle(Color.ptMuted)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            BMRule()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func sittings(_ sittings: [BMSitting]) -> some View {
        if !sittings.isEmpty {
            BMSection(title: "Sittings", folio: "\(sittings.count)") {
                ForEach(sittings.prefix(20)) { sitting in
                    VStack(spacing: 0) {
                        HStack {
                            Text(BMNumber.day(sitting.date) ?? sitting.date).font(.ptSerif(.subheadline))
                            Spacer()
                            Text(sitting.summary).font(.ptFolio(.caption)).foregroundStyle(Color.ptMuted)
                        }
                        .padding(.vertical, 10)
                        BMRule()
                    }
                    .contextMenu { removeButton("Remove Sitting", kind: "session", id: sitting.id) }
                    .modifier(BMEntryDialog(id: "session:\(sitting.id)", title: "Remove this sitting?",
                                            removing: $removingEntry) { remove(kind: "session", id: sitting.id) })
                }
            }
        }
    }

    @ViewBuilder
    private func kept(_ kept: [BMKept]) -> some View {
        if !kept.isEmpty {
            BMSection(title: "Quotes & notes", folio: "\(kept.count)") {
                ForEach(kept) { entry in
                    BMKeptCard(entry: entry)
                        .contextMenu {
                            Button { UIPasteboard.general.string = entry.content } label: { Label("Copy", systemImage: "doc.on.doc") }
                            removeButton(entry.isNote ? "Remove Note" : "Remove Quote", kind: "quote", id: entry.id)
                        }
                        .modifier(BMEntryDialog(id: "quote:\(entry.id)", title: entry.isNote ? "Remove this note?" : "Remove this quote?",
                                                removing: $removingEntry) { remove(kind: "quote", id: entry.id) })
                }
            }
        }
    }

    private func removeButton(_ title: String, kind: String, id: String) -> some View {
        Button(role: .destructive) { removingEntry = "\(kind):\(id)" } label: { Label(title, systemImage: "trash") }
    }

    private func remove(kind: String, id: String) {
        removingEntry = nil
        bookMaster.attempt {
            try await bookMaster.removeEntry(kind: kind, id: id)
            switch kind {
            case "session": page?.sittings.removeAll { $0.id == id }
            case "quote": page?.kept.removeAll { $0.id == id }
            default: page?.comments.removeAll { $0.id == id }
            }
        }
    }

    private func thread(_ page: BMBookPage) -> some View {
        let sealed = page.comments.filter { $0.content == nil }.count
        return BMSection(title: "Thread", folio: page.comments.isEmpty ? nil : "\(page.comments.count)") {
            ForEach(page.comments.filter { $0.content != nil }) { comment in
                let mine = comment.userId == page.you
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(mine ? "You" : comment.displayName)
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(mine ? Color.ptAccent : Color.ptMuted)
                        Spacer()
                        if let at = BMPercent.label(comment.atPercent) {
                            Text("at \(at)").font(.ptFolio(.caption2)).foregroundStyle(Color.ptMuted)
                        }
                    }
                    Text(comment.content ?? "").font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { BMRule() }
                .contextMenu {
                    if mine { removeButton("Remove Note", kind: "comment", id: comment.id) }
                }
                .modifier(BMEntryDialog(id: "comment:\(comment.id)", title: "Remove your note?",
                                        removing: $removingEntry) { remove(kind: "comment", id: comment.id) })
            }
            if sealed > 0 {
                Button {
                    reveal = true
                    Task { await load() }
                } label: {
                    Label(sealed == 1 ? "1 note further on — show it" : "\(sealed) notes further on — show them",
                          systemImage: "eye")
                        .font(.footnote.weight(.semibold))
                }
                .ptButtonStyle()
                .padding(.top, 10)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Leave a note for the other reader", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(10)
                    .ptCard(cornerRadius: 14)
                Button { post(page) } label: {
                    Image(systemName: "arrow.up").font(.headline).frame(width: 36, height: 36)
                }
                .ptButtonStyle(prominent: true)
                .disabled(posting || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send")
            }
            .padding(.top, 10)
        }
    }

    private func post(_ page: BMBookPage) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        posting = true
        let about = bookRef(page)
        bookMaster.attempt {
            defer { posting = false }
            try await bookMaster.postComment(ref: about, content: text)
            draft = ""
            await load()
        }
    }
}

/// A quote or a note, as the book page and the quotes page show it — set on the page, ruled under.
struct BMKeptCard: View {
    let entry: BMKept
    var showsBook = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.isNote ? entry.content : "“\(entry.content)”")
                .font(entry.isNote ? .callout : .ptSerif(.callout, weight: .regular))
                .fixedSize(horizontal: false, vertical: true)
            let place = [showsBook ? entry.title : nil, entry.page.map { "p. \($0)" }, BMNumber.day(entry.createdAt)]
                .compactMap { $0 }.joined(separator: " · ")
            if !place.isEmpty {
                Text(place).font(.caption).foregroundStyle(Color.ptMuted)
            }
            BMRule()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10)
    }
}

/// Asks before one of the reader's own entries (a sitting, a quote, a note) is taken back. On the entry's own view.
struct BMEntryDialog: ViewModifier {
    let id: String
    let title: String
    @Binding var removing: String?
    let action: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            title,
            isPresented: Binding(get: { removing == id }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive, action: action)
        }
    }
}

/// "Read this next": the book offered to the other reader, with a note.
struct BMSuggestSheet: View {
    let ref: BMBookRef
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var sending = false
    private let bookMaster = BookMaster.shared

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    LabeledContent("Book", value: ref.title)
                    TextField("A note (optional)", text: $note, axis: .vertical)
                        .lineLimit(2...6)
                } footer: {
                    Text("It shows on their Together page, in BookMaster and the other apps.")
                }
            }
            .navigationTitle("Suggest")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { send() }.disabled(sending)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func send() {
        sending = true
        Task {
            do {
                let to = try await bookMaster.suggest(ref: ref, note: note.trimmingCharacters(in: .whitespacesAndNewlines))
                bookMaster.notice = "Suggested “\(ref.title)”\(to.map { " to \($0)" } ?? "")."
                dismiss()
            } catch {
                bookMaster.notice = error.localizedDescription
                sending = false
            }
        }
    }
}
