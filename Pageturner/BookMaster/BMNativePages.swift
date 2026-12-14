import SwiftUI

/// BookMaster's shelf, drawn here instead of in its own web page: the copy the app keeps (`BookMaster.shelfRows`),
/// grouped as BookMaster groups it — Up next first, then Reading, Want to read and Finished. A row whose book is on
/// this iPhone opens it; the rest stay BookMaster's own, on the web.
struct BMShelfPage: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    private let bookMaster = BookMaster.shared

    var body: some View {
        let rows = bookMaster.shelfRows
        let mine = Self.books(for: rows, in: library.books)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if rows.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing on the Shelf", systemImage: "books.vertical")
                    } description: {
                        Text("Books you add on BookMaster show here.")
                    }
                    .padding(.top, 40)
                } else {
                    next(rows, mine)
                    ForEach(BMShelf.groups(rows)) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            PTRunningHead(title: group.title, folio: "\(group.rows.count)")
                            ForEach(group.rows) { row in
                                self.row(row, mine[row.userBookId])
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .ptPage()
        .ptSoftScrollEdges()
        .refreshable { _ = await bookMaster.pullShelf(into: library) }
    }

    /// The library book behind each shelf row, worked out once for the page: a row's book is pinned to it, or is
    /// the book whose title and author agree with it. Asking each row against every book on every redraw was a
    /// shelf of a thousand books squared.
    static func books(for rows: [BMShelfRow], in books: [Book]) -> [String: Book] {
        var pinned: [String: Book] = [:]
        var loose: [Book] = []
        for book in books {
            if let pin = book.bookmasterId { pinned[pin] = book } else { loose.append(book) }
        }
        var out: [String: Book] = [:]
        for row in rows {
            if let book = pinned[row.userBookId] {
                out[row.userBookId] = book
            } else if let book = loose.first(where: { BMShelf.match($0, in: [row]) != nil }) {
                out[row.userBookId] = book
            }
        }
        return out
    }

    /// The book the shelf is pointing at — what BookMaster has queued, or the one being read — with its jacket and how
    /// far in it is: the one thing at the top of the page, and the way straight back into a book.
    @ViewBuilder
    private func next(_ rows: [BMShelfRow], _ mine: [String: Book]) -> some View {
        if let row = rows.first(where: { $0.upNext != nil }) ?? rows.first(where: { $0.status == "reading" }) {
            let book = mine[row.userBookId]
            Button {
                if let book { router.open(book, library: library) }
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    RemoteCover(urls: row.coverURLs, jacket: (row.title, row.author ?? ""))
                        .frame(width: 66, height: 99)
                        .ptBound(pages: false)
                    VStack(alignment: .leading, spacing: 5) {
                        PTEyebrow(row.upNext != nil ? "Up next" : "Reading now", colour: Color.ptAccent)
                        Text(row.title)
                            .font(.ptDisplay(.headline))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        if let author = row.author, !author.isEmpty {
                            Text(author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        PTRibbon(fraction: share(row))
                            .padding(.top, 2)
                        HStack(spacing: 6) {
                            Text(shareLine(row)).font(.caption2.weight(.semibold)).foregroundStyle(Color.ptMuted)
                            if book != nil {
                                Spacer(minLength: 0)
                                Label("Read", systemImage: "book")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.ptAccent)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .ptCard(cornerRadius: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .disabled(book == nil)
            .accessibilityElement(children: .combine)
            .accessibilityHint(book == nil ? "" : "Opens the book")
        }
    }

    /// How far into a row the reader is, 0…1: BookMaster sends a percentage or a fraction.
    private func share(_ row: BMShelfRow) -> Double {
        guard let percent = row.percent, percent > 0 else { return 0 }
        return min(max(percent <= 1 ? percent : percent / 100, 0), 1)
    }

    /// "62% read", or where the row stands when it has not been started.
    private func shareLine(_ row: BMShelfRow) -> String {
        let percent = share(row)
        return percent > 0 ? "\(Int((percent * 100).rounded()))% read" : BMShelf.label(forStatus: row.status)
    }

    /// One row of the shelf: its jacket, title, author and where it stands — tapping opens the book, when the
    /// library has it.
    @ViewBuilder
    private func row(_ row: BMShelfRow, _ book: Book?) -> some View {
        Button {
            if let book { router.open(book, library: library) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                RemoteCover(urls: row.coverURLs, jacket: (row.title, row.author ?? ""))
                    .frame(width: 46, height: 69)
                    .ptBound(pages: false)
                VStack(alignment: .leading, spacing: 5) {
                    Text(row.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let author = row.author, !author.isEmpty {
                        Text(author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Text(BMShelf.label(forStatus: row.status))
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.ptRaised, in: Capsule())
                        if let upNext = row.upNext {
                            Text("Up next \(upNext)").font(.caption2).foregroundStyle(Color.ptMuted)
                        } else if let percent = row.percent, percent > 0 {
                            Text("\(Int((percent <= 1 ? percent * 100 : percent).rounded()))%")
                                .font(.ptFolio(.caption2))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
                if book != nil {
                    Image(systemName: "book")
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                }
            }
            .padding(12)
            .ptCard(cornerRadius: 16)
        }
        .buttonStyle(PressableStyle())
        .disabled(book == nil)
        .accessibilityHint(book == nil ? "" : "Opens the book")
    }
}

/// Together: everything the suite told the reader — a suggestion, a chat message, news from Kindred or Quest Log —
/// the same list the bell shows (`BMInboxView`), drawn natively rather than in BookMaster's own page. Without the
/// inbox's own bar: the tab's title, page menu and bell are already above it.
struct BMTogetherPage: View {
    var body: some View { BMInboxView(chrome: false) }
}

/// Reading stats, drawn here rather than in BookMaster's own page: the figures the Reading tab shows, which never
/// leave the phone (`ReadingLog`).
struct BMStatsPage: View {
    @ObservedObject private var log = ReadingLog.shared

    private var stats: ReadingStats { log.stats }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // the day against its goal, the streak and the week — the card the Reading tab shows, with the goals
                // it sets and the fuller sheet behind it
                ReadingGoalCard()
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

    /// The week, all time and the best run.
    private var figures: some View {
        HStack(spacing: 12) {
            figure("This week", ReadingStats.duration(minutes: stats.minutesLast7Days))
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
