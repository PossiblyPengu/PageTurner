import Foundation

/// One sitting with a book, kept on this device whether or not BookMaster is linked.
struct ReadingSession: Codable, Identifiable, Hashable {
    var id = UUID()
    var bookID: UUID
    var title: String
    /// When the sitting ended.
    var end: Date
    var minutes: Double
    /// 0…1 through the book at either end.
    var progressStart: Double
    var progressEnd: Double
    var audio: Bool
    /// Of a book's sitting, the part the read-aloud voice read (`VoiceTally`): the minutes it spoke, those minutes as
    /// they would have run at 1×, and the share of the book it covered. Nil without read-aloud, and in sittings kept
    /// before these were (they decode as nil, and a backup from here reads on an older app that ignores them).
    var voiceMinutes: Double? = nil
    var voiceMinutesAt1x: Double? = nil
    var voiceSpan: Double? = nil

    /// Read aloud more than read: the voice spoke for at least half of it.
    var mostlyListened: Bool { !audio && (voiceMinutes ?? 0) * 2 >= minutes && (voiceMinutes ?? 0) > 0 }
}

/// Totals, streaks and a daily chart worked out from the sittings. Pure logic —
/// a `Calendar` and "now" are passed in so the day boundaries can be checked.
struct ReadingStats: Equatable {
    struct Day: Equatable, Identifiable {
        /// Start of the day.
        var date: Date
        var minutes: Double
        var id: Date { date }
    }

    struct BookTotal: Equatable, Identifiable {
        var bookID: UUID
        var title: String
        var minutes: Double
        var audio: Bool
        var id: UUID { bookID }
    }

    var minutesToday = 0.0
    var minutesLast7Days = 0.0
    var minutesTotal = 0.0
    var sessionCount = 0
    /// Days in a row up to today — or up to yesterday, while today hasn't started yet.
    var currentStreak = 0
    var longestStreak = 0
    /// The last `days` days, oldest first, today last.
    var daily: [Day] = []
    /// Most time first.
    var perBook: [BookTotal] = []

    /// A day counts towards a streak with at least this many minutes.
    static let streakMinutes = 1.0

    static func compute(
        _ sessions: [ReadingSession], now: Date = Date(), calendar: Calendar = .current, days: Int = 14
    ) -> ReadingStats {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int, from date: Date) -> Date { calendar.date(byAdding: .day, value: offset, to: date) ?? date }

        var perDay: [Date: Double] = [:]
        var books: [UUID: BookTotal] = [:]
        var stats = ReadingStats()
        for session in sessions where session.minutes > 0 && session.minutes.isFinite {
            perDay[calendar.startOfDay(for: session.end), default: 0] += session.minutes
            stats.minutesTotal += session.minutes
            stats.sessionCount += 1
            var total = books[session.bookID] ?? BookTotal(bookID: session.bookID, title: session.title, minutes: 0, audio: session.audio)
            total.minutes += session.minutes
            total.title = session.title   // the most recent name wins
            books[session.bookID] = total
        }

        stats.minutesToday = perDay[today] ?? 0
        stats.minutesLast7Days = (0..<7).reduce(0) { $0 + (perDay[day(-$1, from: today)] ?? 0) }
        stats.daily = (0..<max(days, 0)).reversed().map { back in
            let date = day(-back, from: today)
            return Day(date: date, minutes: perDay[date] ?? 0)
        }
        stats.perBook = books.values.sorted {
            $0.minutes != $1.minutes ? $0.minutes > $1.minutes : $0.title < $1.title
        }

        // streaks run over the days that count
        let active = Set(perDay.filter { $0.value >= streakMinutes }.keys)
        var cursor = active.contains(today) ? today : day(-1, from: today)
        while active.contains(cursor) {
            stats.currentStreak += 1
            cursor = day(-1, from: cursor)
        }
        var run = 0
        var previous: Date?
        for date in active.sorted() {
            if let previous, day(1, from: previous) == date { run += 1 } else { run = 1 }
            stats.longestStreak = max(stats.longestStreak, run)
            previous = date
        }
        return stats
    }

    /// "1h 05m", "42m", "0m". A wild number — a corrupt log, a hand-edited one, a backup from elsewhere —
    /// reads as "0m" or at its ceiling rather than trapping: `Int(_:)` on a NaN, an infinity or anything past
    /// `Int.max` is a crash, and `duration` is on every stats row.
    static func duration(minutes: Double) -> String {
        guard minutes.isFinite, minutes > 0 else { return "0m" }
        let total = Int(min(minutes.rounded(), 999_999))
        return total >= 60 ? String(format: "%dh %02dm", total / 60, total % 60) : "\(total)m"
    }
}

/// A finish-date forecast from the same sittings. Pure, like `ReadingStats`: a `Calendar` and "now" come in so the day
/// boundaries can be checked.
enum ReadingTrends {
    struct Forecast: Equatable {
        var daysLeft: Int
        var finish: Date
    }

    /// When a book will be done at the pace of the last three weeks: how much of it was read, spread over the days
    /// since the first of those sittings (a few days off count against the pace, the way they would for the reader).
    /// Nil with fewer than two sittings, no progress, or a finish further than a year away.
    static func forecast(
        _ sessions: [ReadingSession], bookID: UUID, progress: Double, now: Date = Date(), calendar: Calendar = .current
    ) -> Forecast? {
        guard progress.isFinite, progress >= 0, progress < 0.995 else { return nil }
        let today = calendar.startOfDay(for: now)
        guard let since = calendar.date(byAdding: .day, value: -21, to: today) else { return nil }
        let recent = sessions.filter {
            $0.bookID == bookID && $0.end >= since && $0.end <= now.addingTimeInterval(86_400)
        }
        guard recent.count >= 2 else { return nil }

        // going back to re-read something is not progress
        let gained = recent.reduce(0.0) { $0 + max(0, $1.progressEnd - $1.progressStart) }
        guard gained >= 0.005 else { return nil }
        guard let first = recent.map({ calendar.startOfDay(for: $0.end) }).min() else { return nil }
        let span = max(1, (calendar.dateComponents([.day], from: first, to: today).day ?? 0) + 1)

        let perDay = gained / Double(span)
        let days = Int(((1 - progress) / perDay).rounded(.up))
        guard days >= 1, days <= 365, let finish = calendar.date(byAdding: .day, value: days, to: today) else { return nil }
        return Forecast(daysLeft: days, finish: finish)
    }

    /// "Done around Oct 22 at this pace", or "Done by tomorrow…", "Done in about 3 days…".
    static func label(_ forecast: Forecast) -> String {
        switch forecast.daysLeft {
        case 1: return "Done by tomorrow at this pace"
        case 2 ... 6: return "Done in about \(forecast.daysLeft) days at this pace"
        default: return "Done around \(forecast.finish.formatted(.dateTime.month(.abbreviated).day())) at this pace"
        }
    }
}


/// The last year of reading, a month at a time: every day of every month with what was read on it and the sittings
/// that made it, so the Reading Stats calendar can shade a day and say what it holds. A month nothing was read in is
/// kept, empty. Pure, like `ReadingStats`: a `Calendar` and "now" come in, so the day and month boundaries can be
/// checked off-device.
struct ReadingCalendar: Equatable {
    struct Day: Equatable, Identifiable {
        /// Start of the day.
        var date: Date
        var minutes: Double
        /// The sittings on it, oldest first.
        var sessions: [ReadingSession]
        var id: Date { date }
    }

    struct Month: Equatable, Identifiable {
        /// The first of the month.
        var date: Date
        /// The month's every day, with the empty days either side of it that finish its first and last weeks, so the
        /// grid lines up under the weekday names. A blank is not a day.
        var days: [Day?]
        /// Every minute read in it.
        var minutes: Double
        var id: Date { date }
    }

    /// The last `count` months, oldest first, ending with the month `ending` is in. A month nothing was read in is kept,
    /// empty — the calendar shows a quiet month rather than skipping it, and a sitting with no minutes is not reading.
    static func months(
        _ sessions: [ReadingSession], ending: Date = Date(), count: Int = 12, calendar: Calendar = .current
    ) -> [Month] {
        let first = calendar.dateInterval(of: .month, for: ending)?.start ?? calendar.startOfDay(for: ending)
        var perDay: [Date: [ReadingSession]] = [:]
        for session in sessions where session.minutes > 0 && session.minutes.isFinite {
            perDay[calendar.startOfDay(for: session.end), default: []].append(session)
        }

        var months: [Month] = []
        for back in (0 ..< max(count, 0)).reversed() {
            guard let start = calendar.date(byAdding: .month, value: -back, to: first),
                  let range = calendar.range(of: .day, in: .month, for: start)
            else { continue }
            // the empty days before the first: the weekday it starts on, counted from the calendar's own first
            let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
            var days = [Day?](repeating: nil, count: lead)
            var minutes = 0.0
            for day in range {
                guard let date = calendar.date(byAdding: .day, value: day - 1, to: start) else { continue }
                let taken = (perDay[date] ?? []).sorted { $0.end < $1.end }
                let read = taken.reduce(0.0) { $0 + $1.minutes }
                minutes += read
                days.append(Day(date: date, minutes: read, sessions: taken))
            }
            // …and after the last, so the last week is a whole one
            while days.count % 7 != 0 { days.append(nil) }
            months.append(Month(date: start, days: days, minutes: minutes))
        }
        return months
    }
}


/// A year of reading, worked out from its sittings: what was read and listened to, the books it reached the end of, the
/// longest streak, the month it went into most, the books and authors it went into, and how it compares with the year
/// before. Pure, like `ReadingStats`: a `Calendar` and the authors by book come in, so it can be checked off-device.
struct ReadingYear: Equatable {
    struct MonthTotal: Equatable, Identifiable {
        /// 1…12.
        var month: Int
        var minutes: Double
        var id: Int { month }
    }

    struct AuthorTotal: Equatable, Identifiable {
        var name: String
        var minutes: Double
        var id: String { name }
    }

    var year: Int
    /// Everything read and listened to.
    var minutes = 0.0
    /// The part of it that was listened to.
    var listenMinutes = 0.0
    var sessionCount = 0
    /// The days something was read on.
    var daysRead = 0
    /// The books a sitting in it reached the end of.
    var booksFinished = 0
    var longestStreak = 0
    /// The month read most, nil for a year nothing was read in.
    var bestMonth: MonthTotal?
    /// Most time first.
    var books: [ReadingStats.BookTotal] = []
    /// Most time first.
    var authors: [AuthorTotal] = []
    /// Everything read the year before, for the comparison.
    var previousMinutes = 0.0

    /// The sittings of `year` — and of the year before it, for the comparison. `authors` names each book's author;
    /// a book from before the log kept authors for still gathers under nothing.
    static func compute(
        _ sessions: [ReadingSession], year: Int, authors: [UUID: String] = [:], calendar: Calendar = .current
    ) -> ReadingYear {
        var report = ReadingYear(year: year)
        var perDay: [Date: Double] = [:]
        var perMonth: [Int: Double] = [:]
        var books: [UUID: ReadingStats.BookTotal] = [:]
        var byAuthor: [String: Double] = [:]
        var finished: Set<UUID> = []

        for session in sessions where session.minutes > 0 && session.minutes.isFinite {
            let sittingYear = calendar.component(.year, from: session.end)
            if sittingYear == year - 1 {
                report.previousMinutes += session.minutes
                continue
            }
            guard sittingYear == year else { continue }

            report.minutes += session.minutes
            report.sessionCount += 1
            if session.audio { report.listenMinutes += session.minutes }
            perDay[calendar.startOfDay(for: session.end), default: 0] += session.minutes
            perMonth[calendar.component(.month, from: session.end), default: 0] += session.minutes

            var total = books[session.bookID]
                ?? ReadingStats.BookTotal(bookID: session.bookID, title: session.title, minutes: 0, audio: session.audio)
            total.minutes += session.minutes
            total.title = session.title   // the most recent name wins
            books[session.bookID] = total

            if let author = authors[session.bookID]?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
                byAuthor[author, default: 0] += session.minutes
            }
            // a sitting that reached the end of the book finished it
            if session.progressEnd >= 0.995 { finished.insert(session.bookID) }
        }

        report.daysRead = perDay.count
        report.booksFinished = finished.count
        report.books = books.values.sorted {
            $0.minutes != $1.minutes ? $0.minutes > $1.minutes : $0.title < $1.title
        }
        report.authors = byAuthor.map { AuthorTotal(name: $0.key, minutes: $0.value) }
            .sorted { $0.minutes != $1.minutes ? $0.minutes > $1.minutes : $0.name < $1.name }
        report.bestMonth = perMonth.max { $0.value < $1.value }.map {
            MonthTotal(month: $0.key, minutes: $0.value)
        }

        // the longest run of days that count for a streak, run as `ReadingStats` runs them
        var run = 0
        var previous: Date?
        for date in perDay.filter({ $0.value >= ReadingStats.streakMinutes }).keys.sorted() {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == date { run += 1 } else { run = 1 }
            report.longestStreak = max(report.longestStreak, run)
            previous = date
        }
        return report
    }

    /// The years the log reaches back through, oldest first, ending with the year `now` is in — the picker's own list.
    static func years(
        _ sessions: [ReadingSession], now: Date = Date(), calendar: Calendar = .current
    ) -> [Int] {
        let this = calendar.component(.year, from: now)
        let earliest = sessions.map { calendar.component(.year, from: $0.end) }.min() ?? this
        return Array(min(earliest, this) ... this)
    }
}


extension ReadingYear {
    /// The year's goal — a number of books finished, or of hours read and listened to. Off unless the reader sets one
    /// (`AppPrefs.annualGoalAmount` 0), so nothing is drawn for a goal nobody asked for.
    struct Goal: Equatable {
        enum Kind: String, CaseIterable, Identifiable {
            case books, hours
            var id: String { rawValue }
            var label: String { self == .books ? "Books" : "Hours" }
            /// What the amount is counted in — "20 books", "100h".
            var unit: String { self == .books ? "books" : "h" }
            /// The amounts the picker offers; none is "off".
            var amounts: [Int] { self == .books ? Goal.bookAmounts : Goal.hourAmounts }
        }

        var kind: Kind
        /// Books, or hours — never less than one, so a goal can't divide by nothing.
        var amount: Int

        static let bookAmounts = [5, 10, 12, 20, 24, 30, 50, 100]
        static let hourAmounts = [12, 24, 50, 100, 150, 200, 300, 500]

        /// The goal the reader set, nil while it is off.
        static var current: Goal? {
            guard AppPrefs.annualGoalAmount > 0 else { return nil }
            return Goal(kind: Kind(rawValue: AppPrefs.annualGoalKind) ?? .books, amount: AppPrefs.annualGoalAmount)
        }

        static func set(kind: Kind, amount: Int) {
            AppPrefs.annualGoalKind = kind.rawValue
            AppPrefs.annualGoalAmount = max(amount, 0)
        }

        /// How much of it `report` reaches, 0…1.
        func progress(_ report: ReadingYear) -> Double {
            let aim = Double(max(amount, 1))
            let done = kind == .books ? Double(report.booksFinished) : report.minutes / 60
            let share = done / aim
            return share.isFinite ? min(max(share, 0), 1) : 0
        }

        /// Whether the year has reached it.
        func done(_ report: ReadingYear) -> Bool { progress(report) >= 1 }

        /// "12 of 20 books", or "8h 30m of 100h".
        func label(_ report: ReadingYear) -> String {
            let aim = "\(max(amount, 1))\(kind == .books ? " books" : "h")"
            return kind == .books
                ? "\(report.booksFinished) of \(aim)"
                : "\(ReadingStats.duration(minutes: report.minutes)) of \(aim)"
        }

        /// How the goal itself reads: "20 books", "100h".
        var aim: String { "\(max(amount, 1))\(kind == .books ? " books" : "h")" }
    }
}

extension ReadingYear {
    /// The minutes read in the calendar year `now` is in, at this reader's own day boundaries.
    static func minutesThisYear(
        _ sessions: [ReadingSession], now: Date = Date(), calendar: Calendar = .current
    ) -> Double {
        let year = calendar.component(.year, from: now)
        return sessions
            .filter { $0.minutes > 0 && $0.minutes.isFinite && calendar.component(.year, from: $0.end) == year }
            .reduce(0) { $0 + $1.minutes }
    }
}
