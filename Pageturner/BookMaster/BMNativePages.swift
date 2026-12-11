import SwiftUI

/// BookMaster's shelf, drawn here instead of in its own web page: the copy the app keeps (`BookMaster.shelfRows`),
/// grouped as BookMaster groups it — Up next first, then Reading, Want to read and Finished. A row whose book is on
/// this iPhone opens it; the rest stay BookMaster's own, on the web.
struct BMShelfPage: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    private let bookMaster = BookMaster.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if bookMaster.shelfRows.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing on the Shelf", systemImage: "books.vertical")
                    } description: {
                        Text("Books you add on BookMaster show here.")
                    }
                    .padding(.top, 40)
                } else {
                    ForEach(BMShelf.groups(bookMaster.shelfRows)) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            PTRunningHead(title: group.title, folio: "\(group.rows.count)")
                            ForEach(group.rows) { row in
                                self.row(row)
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

    /// One row of the shelf: its jacket, title, author and where it stands — tapping opens the book, when the
    /// library has it.
    @ViewBuilder
    private func row(_ row: BMShelfRow) -> some View {
        let book = library.books.first { candidate in
            candidate.bookmasterId == row.userBookId || BMShelf.match(candidate, in: [row]) != nil
        }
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
/// the same list the bell shows (`BMInboxView`), drawn natively rather than in BookMaster's own page.
struct BMTogetherPage: View {
    var body: some View { BMInboxView() }
}

/// Reading stats, drawn here rather than in BookMaster's own page: the figures the Reading tab shows, which never
/// leave the phone (`ReadingLog`).
struct BMStatsPage: View {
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

    /// The fortnight, oldest first, today last.
    private var chart: some View {
        let days = stats.daily
        let most = days.map(\.minutes).max() ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            PTRunningHead(title: "Last 14 days", folio: "\(stats.sessionCount) sittings")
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
            .accessibilityLabel("Last 14 days: \(ReadingStats.duration(minutes: stats.minutesLast7Days))")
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
