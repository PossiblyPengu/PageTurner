import SwiftUI

/// A year of reading, a year at a time: what was read and listened to, the books it reached the end of, the longest
/// streak, the month it went into most, its books and authors, and how it compares with the year before — worked out from
/// the sittings this phone kept (`ReadingYear`). Opened from Reading Stats; Share draws the year as one tall picture.
struct YearInBooksView: View {
    @ObservedObject private var log = ReadingLog.shared
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    /// The year shown: this one until the picker reaches back.
    @State private var year = Calendar.current.component(.year, from: Date())
    /// The year drawn to share.
    @State private var shared: SharedImage?

    /// The years the log reaches back through, oldest first — the picker's own list.
    private var years: [Int] { ReadingYear.years(log.sessions) }

    private var report: ReadingYear {
        var authors: [UUID: String] = [:]
        for book in library.books where !book.author.isEmpty { authors[book.id] = book.author }
        return ReadingYear.compute(log.sessions, year: year, authors: authors)
    }

    var body: some View {
        let report = self.report
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hero(report)
                    goal(report)
                    figures(report)
                    books(report)
                    authors(report)
                    comparison(report)
                }
                .padding(18)
                .ptReadableWidth()
            }
            .ptSoftScrollEdges()
            .ptPage()
            .navigationTitle("Year in Books")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { yearPicker }
                ToolbarItem(placement: .topBarLeading) {
                    Button { share(report) } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share your year in books")
                        .disabled(report.sessionCount == 0)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheet(item: $shared) { ShareSheet(items: [$0.image]) }
    }

    /// The year, over the page — every year the log reaches back through.
    private var yearPicker: some View {
        Menu {
            ForEach(years.reversed(), id: \.self) { option in
                Button { year = option } label: {
                    if option == year {
                        Label("\(option)", systemImage: "checkmark")
                    } else {
                        Text("\(option)")
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("\(year)").font(.headline)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel("Year")
        .accessibilityValue("\(year)")
    }

    // MARK: The numbers

    /// The year on the poured surface: everything read, and the part of it listened to.
    private func hero(_ report: ReadingYear) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            PTEyebrow("\(report.year)", colour: .white.opacity(0.92))
            Text(ReadingStats.duration(minutes: report.minutes))
                .font(.ptDisplay(.largeTitle))
                .foregroundStyle(.white)
            Text("\(ReadingStats.duration(minutes: report.listenMinutes)) of it listened to")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .ptHero(cornerRadius: 26)
        .accessibilityElement(children: .combine)
    }

    /// The year's goal, when the reader set one: a bar toward it and "12 of 20 books" under it — the same goal the
    /// Reading tab's card counts. Only this year's: a year gone by is not measured against it.
    @ViewBuilder
    private func goal(_ report: ReadingYear) -> some View {
        if let aim = ReadingYear.Goal.current(for: report.year) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    PTIconTile(systemImage: aim.done(report) ? "checkmark.seal.fill" : "target", size: 28)
                    PTEyebrow(aim.done(report) ? "Goal reached" : "Your goal")
                    Spacer(minLength: 0)
                    Text(aim.aim)
                        .font(.ptFolio(.caption))
                        .foregroundStyle(Color.ptMuted)
                }
                PTRibbon(fraction: aim.progress(report))
                Text(aim.label(report))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.ptMuted)
            }
            .padding(14)
            .ptCard(cornerRadius: 22)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Your goal, \(aim.label(report))")
            .accessibilityValue("\(Int((aim.progress(report) * 100).rounded())) percent")
        }
    }

    private func figures(_ report: ReadingYear) -> some View {
        HStack(spacing: 12) {
            figure("Books finished", "\(report.booksFinished)", "\(report.sessionCount) sittings")
            figure("Longest streak", Self.days(report.longestStreak), "\(report.daysRead) days read")
            figure(
                "Read most",
                report.bestMonth.map { YearInBooksCard.month($0.month) } ?? "—",
                report.bestMonth.map { ReadingStats.duration(minutes: $0.minutes) } ?? "Nothing yet")
        }
    }

    private func figure(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(Color.ptMuted).lineLimit(1)
            Text(value).font(.ptFolio(.headline)).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.caption2).foregroundStyle(Color.ptMuted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .ptCard(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(value), \(detail)")
    }

    @ViewBuilder
    private func books(_ report: ReadingYear) -> some View {
        if !report.books.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PTRunningHead(title: "Books", folio: "\(report.books.count)")
                ForEach(report.books.prefix(5)) { book in
                    row(book.title, ReadingStats.duration(minutes: book.minutes), audio: book.audio)
                }
            }
            .padding(14)
            .ptCard(cornerRadius: 22)
        }
    }

    @ViewBuilder
    private func authors(_ report: ReadingYear) -> some View {
        if !report.authors.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PTRunningHead(title: "Authors", folio: "\(report.authors.count)")
                ForEach(report.authors.prefix(5)) { author in
                    row(author.name, ReadingStats.duration(minutes: author.minutes), audio: false)
                }
            }
            .padding(14)
            .ptCard(cornerRadius: 22)
        }
    }

    private func row(_ title: String, _ detail: String, audio: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: audio ? "headphones" : "book.closed.fill")
                .font(.footnote)
                .foregroundStyle(Color.ptAccent)
                .frame(width: 22)
            Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 8)
            Text(detail).font(.subheadline).foregroundStyle(Color.ptMuted).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(audio ? "listened to" : "read"), \(detail)")
    }

    /// The year against the one before it: more, less, about the same, or nothing measured then.
    private func comparison(_ report: ReadingYear) -> some View {
        HStack(spacing: 12) {
            PTIconTile(systemImage: Self.direction(report), size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("Against \(report.year - 1)").font(.subheadline.weight(.semibold))
                Text(YearInBooksCard.comparison(report)).font(.caption).foregroundStyle(Color.ptMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .ptCard(cornerRadius: 20)
        .accessibilityElement(children: .combine)
    }

    private static func direction(_ report: ReadingYear) -> String {
        guard report.previousMinutes > 0 else { return "minus" }
        return report.minutes >= report.previousMinutes ? "arrow.up.right" : "arrow.down.right"
    }

    private static func days(_ count: Int) -> String { "\(count) \(count == 1 ? "day" : "days")" }

    // MARK: Sharing

    /// The year drawn as one tall picture — the app's paper and leaf green, in the light room's colours — for the share
    /// sheet to hand on.
    private func share(_ report: ReadingYear) {
        let renderer = ImageRenderer(content: YearInBooksCard(report: report).environment(\.colorScheme, .light))
        renderer.scale = 3
        guard let image = renderer.uiImage else { return }
        shared = SharedImage(image: image)
    }
}

/// A year of reading as one tall picture to share: the year and its figures on the poured surface, then the month it went
/// into most, its books and authors, and how it compares with the year before — on the app's paper. Rendered at 360 × 640,
/// three times its size for the sharing.
struct YearInBooksCard: View {
    let report: ReadingYear

    /// The page's ink: the paper theme's text at its lightest, so the picture reads the same everywhere.
    private var ink: Color { Color(rgb: 0x1D1A14) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            hero
            HStack(spacing: 10) {
                figure("Books finished", "\(report.booksFinished)")
                figure("Longest streak", Self.days(report.longestStreak))
            }
            if let month = report.bestMonth {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Read most").font(.system(size: 12)).foregroundStyle(Color(rgb: 0x6B6258))
                    Spacer(minLength: 0)
                    Text("\(Self.month(month.month)) · \(ReadingStats.duration(minutes: month.minutes))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ink)
                }
            }
            if let aim = ReadingYear.Goal.current(for: report.year) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(aim.done(report) ? "Goal reached" : "Your goal")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(rgb: 0x6B6258))
                        Spacer(minLength: 0)
                        Text(aim.label(report))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ink)
                    }
                    // the place toward the goal, as a bar on the card's own paper
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(rgb: 0xE6DCCC))
                            Capsule().fill(Color(rgb: 0x3F7A3A))
                                .frame(width: max(proxy.size.width * aim.progress(report), 3))
                        }
                    }
                    .frame(height: 6)
                }
            }
            if !report.books.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    PTRunningHead(title: "Books")
                    ForEach(report.books.prefix(5)) { book in
                        line(book.title, ReadingStats.duration(minutes: book.minutes))
                    }
                }
            }
            if !report.authors.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    PTRunningHead(title: "Authors")
                    ForEach(report.authors.prefix(5)) { author in
                        line(author.name, ReadingStats.duration(minutes: author.minutes))
                    }
                }
            }
            Spacer(minLength: 0)
            Text(Self.comparison(report))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(rgb: 0x6B6258))
                .fixedSize(horizontal: false, vertical: true)
            Text("ReadiLeaf")
                .font(.system(size: 10, weight: .medium))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(rgb: 0x6B6258))
        }
        .padding(24)
        .frame(width: 360, height: 640, alignment: .topLeading)
        .background(Color(rgb: 0xF8F4ED))
        .environment(\.colorScheme, .light)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 5) {
            PTEyebrow("Year in Books", colour: .white.opacity(0.92))
            Text("\(report.year)")
                .font(.system(size: 52, weight: .bold, design: .serif))
                .foregroundStyle(.white)
            Text("\(ReadingStats.duration(minutes: report.minutes)) read · \(ReadingStats.duration(minutes: report.listenMinutes)) listened to")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .ptHero(cornerRadius: 26)
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11)).foregroundStyle(Color(rgb: 0x6B6258))
            Text(value).font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(rgb: 0xFFFDFA), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func line(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(ink).lineLimit(1)
            Spacer(minLength: 6)
            Text(detail).font(.system(size: 12)).foregroundStyle(Color(rgb: 0x6B6258)).monospacedDigit()
        }
    }

    /// "3h 20m more than 2025", "1h less than 2025", "About the same as 2025", or nothing measured then.
    static func comparison(_ report: ReadingYear) -> String {
        guard report.previousMinutes > 0 else {
            return "Nothing read in \(report.year - 1) to compare."
        }
        let change = report.minutes - report.previousMinutes
        guard abs(change) >= 1 else { return "About the same as \(report.year - 1)." }
        let amount = ReadingStats.duration(minutes: abs(change))
        return change > 0 ? "\(amount) more than \(report.year - 1)." : "\(amount) less than \(report.year - 1)."
    }

    static func days(_ count: Int) -> String { "\(count) \(count == 1 ? "day" : "days")" }

    /// "March" — a month's name in the calendar's own words.
    static func month(_ month: Int) -> String {
        let symbols = Calendar.current.monthSymbols
        return symbols.indices.contains(month - 1) ? symbols[month - 1] : "\(month)"
    }
}

/// A month of reading as one picture to share: the month's name and its minutes on the poured surface, then the days
/// read, the books finished, the longest streak and the day read most — on the app's paper, in the year in books'
/// card's look. Rendered at 360 × 640, three times its size for the sharing.
struct MonthInBooksCard: View {
    let report: ReadingMonth

    /// The page's ink: the paper theme's text at its lightest, so the picture reads the same everywhere.
    private var ink: Color { Color(rgb: 0x1D1A14) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            hero
            HStack(spacing: 10) {
                figure("Days read", YearInBooksCard.days(report.daysRead))
                figure("Books finished", "\(report.booksFinished)")
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Longest streak").font(.system(size: 12)).foregroundStyle(Color(rgb: 0x6B6258))
                Spacer(minLength: 0)
                Text(YearInBooksCard.days(report.longestStreak))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ink)
            }
            if let day = report.busiest {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Busiest day").font(.system(size: 12)).foregroundStyle(Color(rgb: 0x6B6258))
                    Spacer(minLength: 0)
                    Text("\(Self.day(day.date)) · \(ReadingStats.duration(minutes: day.minutes))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ink)
                }
            }
            Spacer(minLength: 0)
            Text("ReadiLeaf")
                .font(.system(size: 10, weight: .medium))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(rgb: 0x6B6258))
        }
        .padding(24)
        .frame(width: 360, height: 640, alignment: .topLeading)
        .background(Color(rgb: 0xF8F4ED))
        .environment(\.colorScheme, .light)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 5) {
            PTEyebrow("This Month", colour: .white.opacity(0.92))
            Text(report.name)
                .font(.system(size: 52, weight: .bold, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(ReadingStats.duration(minutes: report.minutes)) read · \(ReadingStats.duration(minutes: report.listenMinutes)) listened to")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .ptHero(cornerRadius: 26)
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11)).foregroundStyle(Color(rgb: 0x6B6258))
            Text(value).font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(rgb: 0xFFFDFA), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// "17 March" — the day's own name in the calendar's words.
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).day())
    }
}
