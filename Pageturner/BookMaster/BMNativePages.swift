import SwiftUI

/// BookMaster's shelf, drawn here: the copy the app keeps (`BookMaster.shelfRows`), filtered, searched and ordered as
/// BookMaster's library page is (`BMShelfView`). Every row opens its own page (`BMBookScreen`); its hold menu reads it
/// here when this iPhone has it, moves it to another shelf, puts it on Up next, or takes it off.
struct BMShelfPage: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var filter: BMShelfView.Filter = .all
    @State private var order: BMShelfView.Order = .recent
    @State private var query = ""
    /// The library book behind each row, worked out when the shelf or the library changes (`BMShelfMatchKey`), not on
    /// every redraw: matching each row against every book was a thousand-book shelf squared at each keystroke.
    @State private var onPhone: [String: Book] = [:]
    @State private var removing: String?
    @Namespace private var chips
    private let bookMaster = BookMaster.shared

    var body: some View {
        let rows = bookMaster.shelfRows
        let shown = BMShelfView.rows(rows, filter: filter, query: query, order: order)
        BMPageScroll(refresh: { _ = await bookMaster.pullShelf(into: library) }) {
            controls(BMShelfView.counts(rows))
            if rows.isEmpty {
                ContentUnavailableView {
                    Label("Nothing on the Shelf", systemImage: "books.vertical")
                } description: {
                    Text("Books you add here, in BookMaster or with Find a Book show up on your shelf.")
                }
                .padding(.top, 30)
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
                    .padding(.top, 30)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(shown) { row in
                        rowView(row)
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Title or author")
        .task(id: BMShelfMatchKey(rows: rows, books: library.books)) {
            onPhone = BMShelfView.books(for: rows, in: library.books)
        }
    }

    /// The shelves as chips, each with its count, and the order.
    private func controls(_ counts: [BMShelfView.Filter: Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Order", selection: $order) {
                        ForEach(BMShelfView.Order.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.footnote.weight(.semibold))
                        .ptChip(false)
                }
                .accessibilityLabel("Order")
                .accessibilityValue(order.title)
                ForEach(BMShelfView.Filter.allCases) { f in
                    let count = counts[f] ?? 0
                    if f == .all || count > 0 {
                        Button {
                            filter = f
                        } label: {
                            Text("\(f.title) \(count)")
                                .font(.footnote.weight(.semibold))
                                .ptChip(filter == f, in: chips)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(filter == f ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .ptAnimation(.spring(duration: 0.35), value: filter)
    }

    private func rowView(_ row: BMShelfRow) -> some View {
        let book = onPhone[row.userBookId]
        return NavigationLink(value: BMDestination.book(.pin(row.userBookId))) {
            BMRowCard(row: row, onPhone: book != nil)
        }
        .buttonStyle(PressableStyle())
        .contextMenu { BMRowMenu(row: row, book: book) { removing = row.userBookId } }
        .modifier(BMRemoveDialog(row: row, book: book, removing: $removing))
    }
}

/// Together: the other reader — what they are reading and their year — the suggestions waiting on you, each answered
/// here (Add to Want to Read puts it on your shelf), the ones you sent, their shelf, and the latest from the suite.
struct BMTogetherPage: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @State private var together: BMTogether?
    @State private var theirs: BMTheirShelf?
    @State private var failure: String?
    @State private var answering: Set<String> = []
    private let bookMaster = BookMaster.shared
    private let inbox = BMInboxStore.shared

    var body: some View {
        BMPageScroll(refresh: load) {
            if let together {
                partner(together.partner)
                suggestions(together.nudges)
                sent(together.sent)
                if let theirs, theirs.hasPartner { theirShelf(theirs) }
                latest
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            let fresh = try await bookMaster.fetchTogether()
            together = fresh
            failure = nil
            if fresh.partner != nil { theirs = try? await bookMaster.fetchTheirShelf() }
        } catch {
            if together == nil { failure = error.localizedDescription }
        }
    }

    /// The other reader on the poured surface: who, whether they are here now, and what they are reading.
    @ViewBuilder
    private func partner(_ partner: BMPartner?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PTEyebrow(partner == nil ? "Together" : "Reading with", colour: .white.opacity(0.92))
            if let partner {
                HStack(spacing: 8) {
                    Text(partner.name).font(.ptDisplay(.largeTitle))
                    Circle()
                        .fill(partner.online ? Color.green : Color.white.opacity(0.4))
                        .frame(width: 10, height: 10)
                        .accessibilityLabel(partner.online ? "Online" : "Away")
                }
                if let reading = partner.reading {
                    let percent = BMPercent.label(BMPercent.through(currentPage: nil, totalPages: nil,
                                                                  percent: reading.percent, audio: reading.format == "audio"))
                    Text("\(reading.format == "audio" ? "Listening to" : "Reading") \(reading.title)\(percent.map { " · \($0)" } ?? "")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let theirs {
                    Text("\(theirs.booksThisYear) books · \(BMNumber.grouped(theirs.pagesThisYear)) pages this year")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.85))
                }
            } else {
                Text("No reading partner yet").font(.ptDisplay(.title))
                Text("When someone joins you on BookMaster, their reading and suggestions show up here.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .ptHero(cornerRadius: 26)
    }

    @ViewBuilder
    private func suggestions(_ nudges: [BMNudge]) -> some View {
        if !nudges.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PTRunningHead(title: "Suggested for you", folio: "\(nudges.count)")
                ForEach(nudges) { nudge in
                    suggestion(nudge)
                }
            }
        }
    }

    /// A suggestion and its two answers.
    private func suggestion(_ nudge: BMNudge) -> some View {
        let busy = answering.contains(nudge.id)
        let urls = (nudge.coverUrl.flatMap { URL(string: $0) }.map { [$0] } ?? [])
            + CoverLinks.isbn(nudge.isbn) + CoverLinks.openLibraryWork(nudge.openLibraryId)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                BMCover(urls: urls, title: nudge.title, author: nudge.author, width: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(nudge.title).font(.headline).lineLimit(2)
                    if let author = nudge.author { Text(author).font(.subheadline).foregroundStyle(.secondary) }
                    Text("From \(nudge.fromName)").font(.caption).foregroundStyle(Color.ptMuted)
                    if let note = nudge.note, !note.isEmpty {
                        Text("“\(note)”")
                            .font(.callout.italic())
                            .padding(.top, 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { answer(nudge, accept: true) } label: {
                    Label("Add to Want to Read", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .ptButtonStyle(prominent: true)
                Button { answer(nudge, accept: false) } label: {
                    Text("Not for Me").frame(maxWidth: .infinity)
                }
                .ptButtonStyle()
            }
            .disabled(busy)
            .opacity(busy ? 0.6 : 1)
        }
        .padding(14)
        .ptCard(cornerRadius: 20)
    }

    /// Accepting shelves the book on Want to read (BookMaster does it) and pulls the shelf so it is there at once;
    /// either way the suggestion is gone, and its notification is read.
    private func answer(_ nudge: BMNudge, accept: Bool) {
        answering.insert(nudge.id)
        bookMaster.attempt {
            defer { answering.remove(nudge.id) }
            try await bookMaster.answerSuggestion(nudge.id, accept: accept)
            together?.nudges.removeAll { $0.id == nudge.id }
            inbox.markRead(ids: ["nudge:\(nudge.id)"])
            if accept {
                _ = await bookMaster.pullShelf(into: library)
                bookMaster.notice = "“\(nudge.title)” is on your Want to Read shelf."
            }
        }
    }

    @ViewBuilder
    private func sent(_ sent: [BMSentNudge]) -> some View {
        if !sent.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PTRunningHead(title: "You suggested", folio: "\(sent.count)")
                ForEach(sent) { nudge in
                    HStack(spacing: 10) {
                        Image(systemName: "paperplane").foregroundStyle(Color.ptAccent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nudge.title).font(.subheadline.weight(.semibold))
                            Text("Waiting on \(nudge.toName)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .ptCard(cornerRadius: 14)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Their shelf: what they are reading, then what they finished most recently — each opens its page.
    @ViewBuilder
    private func theirShelf(_ shelf: BMTheirShelf) -> some View {
        let reading = shelf.books.filter { $0.status == "reading" }
        let finished = shelf.books.filter { $0.status == "read" }
            .sorted { ($0.finishDate ?? "") > ($1.finishDate ?? "") }
        if !reading.isEmpty { strip("\(shelf.name ?? "Their") reading", reading) }
        if !finished.isEmpty { strip("\(shelf.name ?? "Their") finished", Array(finished.prefix(12))) }
    }

    private func strip(_ title: String, _ books: [BMTheirBook]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PTRunningHead(title: title, folio: "\(books.count)")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(books) { book in
                        NavigationLink(value: BMDestination.book(.book(book.bookId))) {
                            VStack(alignment: .leading, spacing: 6) {
                                BMCover(urls: book.coverURLs, title: book.title, author: book.author, width: 84)
                                Text(book.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                if let rating = book.rating, book.status == "read" {
                                    BMStars(rating: rating, size: 9)
                                }
                            }
                            .frame(width: 84, alignment: .leading)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(book.title)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    /// The latest from the suite — the same list as the bell, the first few here.
    @ViewBuilder
    private var latest: some View {
        let items = Array(inbox.items.prefix(4))
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    PTRunningHead(title: "Latest", folio: nil)
                    Spacer()
                    NavigationLink(value: BMDestination.inbox) { Text("See All").font(.footnote.weight(.semibold)) }
                }
                ForEach(items) { item in
                    Button { router.open(item) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            BMDot(tone: BMSuite.dotTone(forApp: item.app), size: 8)
                                .opacity(item.read ? 0 : 1)
                                .padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.subheadline.weight(item.read ? .regular : .semibold))
                                Text(item.body).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .ptCard(cornerRadius: 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// The phone's own reading figures — the ones the Reading tab shows, which never leave it (`ReadingLog`) — below the
/// Progress page, beside BookMaster's.
struct BMPhoneStatsPage: View {
    @ObservedObject private var log = ReadingLog.shared

    private var stats: ReadingStats { log.stats }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                figures
                chart
                books
            }
            .padding(18)
            .ptReadableWidth()
        }
        .ptPage()
        .ptSoftScrollEdges()
    }

    /// This week, on the poured surface — the one loud thing on the page.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            PTEyebrow("This week", colour: .white.opacity(0.92))
            Text(ReadingStats.duration(minutes: stats.minutesLast7Days))
                .font(.ptDisplay(.largeTitle))
                .foregroundStyle(.white)
            Text(stats.currentStreak == 1 ? "1 day in a row" : "\(stats.currentStreak) days in a row")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .ptHero(cornerRadius: 26)
    }

    /// Today, all time and the longest run.
    private var figures: some View {
        HStack(spacing: 12) {
            figure("Today", ReadingStats.duration(minutes: stats.minutesToday))
            figure("All time", ReadingStats.duration(minutes: stats.minutesTotal))
            figure("Best", stats.longestStreak == 1 ? "1 day" : "\(stats.longestStreak) days")
        }
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.ptFolio(.headline))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .ptCard(cornerRadius: 16)
        .accessibilityElement(children: .combine)
    }

    /// The fortnight, oldest first, today last — or a word where there is nothing to chart yet.
    @ViewBuilder
    private var chart: some View {
        let days = stats.daily
        let most = days.map(\.minutes).max() ?? 0
        // the figure the fortnight holds, and the days it was read on: the header counts the days the chart
        // draws, not every sitting ever, and says the time it charts, not the last seven days of it
        let total = days.reduce(0) { $0 + $1.minutes }
        let read = days.filter { $0.minutes >= ReadingStats.streakMinutes }.count
        if total <= 0 || days.isEmpty {
            VStack(spacing: 6) {
                Text("Nothing Charted Yet").font(.headline)
                Text("Read a little, and the last 14 days fill in here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .ptCard(cornerRadius: 20)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                PTRunningHead(title: "Last 14 days", folio: read == 1 ? "1 day" : "\(read) days")
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(days) { day in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(day.minutes > 0 ? Color.ptAccent : Color.ptRaised)
                                .frame(height: most > 0 ? max(4, 84 * day.minutes / most) : 4)
                            Text(day.date.formatted(.dateTime.day()))
                                .font(.system(size: 9))
                                .foregroundStyle(Color.ptMuted)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .bottom)
                .padding(12)
                .ptCard(cornerRadius: 18)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Last 14 days: \(ReadingStats.duration(minutes: total))")
            }
        }
    }

    /// The books the time went into, most first.
    @ViewBuilder
    private var books: some View {
        if !stats.perBook.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PTRunningHead(title: "Your books", folio: "\(stats.perBook.count)")
                ForEach(stats.perBook.prefix(8)) { total in
                    HStack(spacing: 10) {
                        Image(systemName: total.audio ? "headphones" : "book")
                            .font(.caption)
                            .foregroundStyle(Color.ptMuted)
                        Text(total.title).font(.subheadline).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(ReadingStats.duration(minutes: total.minutes))
                            .font(.ptFolio(.caption))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .ptCard(cornerRadius: 14)
                }
            }
        }
    }
}
