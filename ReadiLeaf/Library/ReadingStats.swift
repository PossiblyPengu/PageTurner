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

    /// Whether this sitting finished its book: it began short of the end (0.995) and reached it. A sitting with a book
    /// already finished — opened again to look a passage up — is not another finish.
    var finishedBook: Bool { progressStart < 0.995 && progressEnd >= 0.995 }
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
        // a day's start, as the sittings are keyed: a step from a day that began at 01:00 (the clocks went forward at
        // midnight) lands at 01:00 on the next, which no sitting is keyed by
        func day(_ offset: Int, from date: Date) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: date) ?? date)
        }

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

/// A notice of its own when a sitting takes the day to its goal: Goal Reached — “20 min today — goal met”. Pure, like
/// `ReadingStats` — the sittings and "now" come in — and `Reminders` (`Notifications/Reminders.swift`) posts what it
/// says through `NoticePost` (`NoticeKind.goal`) as a sitting is recorded (`ReadingLog.changed`).
///
/// It is named for its day, so one notice a day: a second one replaces the first. It says nothing when stats are off
/// (`AppPrefs.statsTracking`), and it is never shown over an open book (`NoticeKind.showsInFront`).
enum GoalNotice {
    /// What its notification is called in iOS's list — the day's, so a second notice for one day replaces the first,
    /// and every day's are told apart.
    static let prefix = "goal-reached-"

    static func identifier(for day: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return prefix + String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The day's minutes when its latest sitting has just taken the day to the goal: under it before the sitting, at
    /// or above it after — nil otherwise. A goal of none (`goal` 0) says nothing, and a day already at its goal before
    /// its latest sitting is not reached again by it.
    static func reached(
        _ sessions: [ReadingSession], goal: Int, now: Date = Date(), calendar: Calendar = .current
    ) -> Double? {
        guard goal > 0 else { return nil }
        let today = calendar.startOfDay(for: now)
        let day = sessions.filter {
            calendar.isDate($0.end, inSameDayAs: today) && $0.minutes.isFinite && $0.minutes > 0
        }
        guard let latest = day.max(by: { $0.end < $1.end }) else { return nil }
        let after = day.reduce(0) { $0 + $1.minutes }
        let before = after - latest.minutes
        return before < Double(goal) && after >= Double(goal) ? after : nil
    }

    /// What it says: “20 min today — goal met” — the day's minutes, with hours past the first one ("2 h 15 min").
    static func body(minutes: Double) -> String {
        "\(amount(minutes)) today — goal met"
    }

    /// "20 min", "1 h", "2 h 15 min".
    private static func amount(_ minutes: Double) -> String {
        let total = max(0, Int((minutes.isFinite ? minutes : 0).rounded()))
        guard total >= 60 else { return "\(total) min" }
        let hours = total / 60, rest = total % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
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
                // keyed by its start, as the sittings are: a month whose first began at 01:00 (the clocks went
                // forward at midnight) steps on at 01:00, and no sitting is keyed by that
                guard let date = calendar.date(byAdding: .day, value: day - 1, to: start).map(calendar.startOfDay)
                else { continue }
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

    /// One day as the log holds it now: its sittings, oldest first, and the minutes they add up to — a sitting
    /// deleted while its day is open goes from it here, and a sitting with no minutes is not reading.
    static func day(_ date: Date, in sessions: [ReadingSession], calendar: Calendar = .current) -> Day {
        let taken = sessions
            .filter { $0.minutes > 0 && $0.minutes.isFinite && calendar.isDate($0.end, inSameDayAs: date) }
            .sorted { $0.end < $1.end }
        return Day(date: calendar.startOfDay(for: date), minutes: taken.reduce(0) { $0 + $1.minutes }, sessions: taken)
    }
}

/// A month of reading, as one picture: the month's name, every minute read in it and the part listened to, the days
/// read, the books finished, the longest streak and the day read most — what Share This Month… draws with the year in
/// books' card. Pure, like `ReadingCalendar`: a month it holds comes in, so which day was busiest is the calendar's
/// own, and whether it is worth drawing is `worthDrawing` — a month nothing was read in is not offered.
struct ReadingMonth: Equatable {
    /// The month's name — "March".
    var name: String
    /// Every minute read and listened to in it.
    var minutes = 0.0
    /// The part of it that was listened to.
    var listenMinutes = 0.0
    /// The days something was read on.
    var daysRead = 0
    /// The books a sitting in it finished (`ReadingSession.finishedBook`).
    var booksFinished = 0
    /// The longest run of days that count for a streak, run as `ReadingStats` runs them.
    var longestStreak = 0
    /// The day read most — nil for a month nothing was read in.
    var busiest: ReadingCalendar.Day?

    /// Whether it is worth drawing: a month nothing was read in has nothing to say.
    var worthDrawing: Bool { minutes > 0 && daysRead > 0 }

    /// The month `month` holds — its days already made by `ReadingCalendar`, so the busiest of them is the
    /// calendar's own.
    static func of(_ month: ReadingCalendar.Month, calendar: Calendar = .current) -> ReadingMonth {
        let symbols = calendar.monthSymbols
        let number = calendar.component(.month, from: month.date)
        var report = ReadingMonth(name: symbols.indices.contains(number - 1) ? symbols[number - 1] : "\(number)")
        var finished: Set<UUID> = []
        var run = 0
        for day in month.days {
            guard let day, day.minutes.isFinite, day.minutes > 0 else {
                run = 0
                continue
            }
            report.minutes += day.minutes
            report.daysRead += 1
            for sitting in day.sessions {
                if sitting.audio { report.listenMinutes += sitting.minutes }
                if sitting.finishedBook { finished.insert(sitting.bookID) }
            }
            if day.minutes >= ReadingStats.streakMinutes {
                run += 1
                report.longestStreak = max(report.longestStreak, run)
            } else {
                run = 0
            }
            if report.busiest.map({ day.minutes > $0.minutes }) ?? true { report.busiest = day }
        }
        report.booksFinished = finished.count
        return report
    }
}

/// A sitting taken out of the log, or put back: which one a delete takes out — by its id, so the one beside it is
/// left as it is — and where Undo puts it back, by the end it had, in order, since the log is kept oldest first.
/// Pure, like `ReadingStats`: what the day, the week, the streak, the calendar and the year say afterwards is worked
/// out from what is left, and the checks can work it out too.
enum SittingEdit {
    /// The log without that sitting, and the one it took out — nil, and the log as it was, when it was not there.
    static func remove(_ id: UUID, from sessions: [ReadingSession]) -> (sessions: [ReadingSession], taken: ReadingSession?) {
        guard let taken = sessions.first(where: { $0.id == id }) else { return (sessions, nil) }
        return (sessions.filter { $0.id != id }, taken)
    }

    /// The log with it back where it was: by its end, in order, and never the same id twice.
    static func restore(_ session: ReadingSession, into sessions: [ReadingSession]) -> [ReadingSession] {
        var all = sessions.filter { $0.id != session.id }
        all.insert(session, at: all.firstIndex { $0.end > session.end } ?? all.count)
        return all
    }
}

/// A plan to finish a book by a date: how much a day it takes from where the reader is — in the book's own print
/// pages, or in minutes at their own pace (`ReadingPace`) — and whether that is more than they have ever read in a
/// day, which is said plainly rather than as a figure they cannot keep. Pure, like `ReadingStats`: a `Calendar` and
/// "now" come in, so the days and the day boundaries can be checked off-device.
enum FinishPlan {
    /// Pages of the book's own print pages, minutes at the reader's pace, or — for an audiobook, which has no pages —
    /// minutes of listening at the speed it plays.
    enum Basis: Equatable { case pages, minutes, listening }

    struct Plan: Equatable {
        /// The date the book is planned to be finished by.
        var due: Date
        /// The days there are to read it in, today counted.
        var days: Int
        /// What a day would have to hold — pages, or minutes.
        var perDay: Double
        var basis: Basis
        /// The most the reader has read in one day, in the same measure — nil when there is nothing to hold a plan to.
        var most: Double?
        /// More than they have ever read in a day: said plainly, rather than as a figure they cannot keep.
        var beyondThem: Bool {
            guard let most, most > 0 else { return false }
            return perDay > most + 0.000_1
        }
    }

    /// A year at the furthest: no plan is made further out than that.
    static let furthest = 366

    /// Whether a plan is done with: a book that is finished (the end a finish counts at, 0.995), or a date whose day
    /// has gone. Either clears it.
    static func isStale(due: Date, progress: Double, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        progress >= 0.995 || calendar.startOfDay(for: due) < calendar.startOfDay(for: now)
    }

    /// The days from today to `due`, today counted — nil for a day that has gone, and for one further off than a year.
    static func days(from now: Date, to due: Date, calendar: Calendar = .current) -> Int? {
        let today = calendar.startOfDay(for: now)
        let end = calendar.startOfDay(for: due)
        guard end >= today, let between = calendar.dateComponents([.day], from: today, to: end).day else { return nil }
        let count = between + 1
        return (1 ... furthest).contains(count) ? count : nil
    }

    /// The most minutes the reader has read in one day, over the sittings kept, today included — nil when there are
    /// none. A plan is held to what they really do rather than to a guess.
    static func mostMinutesInDay(_ sessions: [ReadingSession], calendar: Calendar = .current) -> Double? {
        var perDay: [Date: Double] = [:]
        for session in sessions where session.minutes > 0 && session.minutes.isFinite {
            perDay[calendar.startOfDay(for: session.end), default: 0] += session.minutes
        }
        return perDay.values.max()
    }

    /// The most minutes the reader has listened in one day, over the audiobook sittings kept — nil when there are
    /// none. An audiobook's plan is held to what they really listen to, as a read book's is to what they read.
    static func mostListenedInDay(_ sessions: [ReadingSession], calendar: Calendar = .current) -> Double? {
        var perDay: [Date: Double] = [:]
        for session in sessions where session.audio && session.minutes > 0 && session.minutes.isFinite {
            perDay[calendar.startOfDay(for: session.end), default: 0] += session.minutes
        }
        return perDay.values.max()
    }

    /// The plan for a book from where it is to `due`: nil for a date that has gone, a book finished, no days, or
    /// nothing to go on — no print pages and no pace. A book that gives its pages is planned in pages; one that does
    /// not, in minutes at the reader's own pace.
    static func plan(
        due: Date, progress: Double, pages: Int?, minutesPerBook: Double?, mostMinutesInDay: Double?,
        now: Date = Date(), calendar: Calendar = .current
    ) -> Plan? {
        guard !isStale(due: due, progress: progress, now: now, calendar: calendar),
              let days = days(from: now, to: due, calendar: calendar) else { return nil }
        let left = min(max(1 - (progress.isFinite ? progress : 0), 0), 1)
        let pace = minutesPerBook.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if let pages, pages > 0 {
            // the book's own print pages: what a day would have to hold of them, and the most they read in one —
            // a day's minutes at the book's own pages a minute
            let perDay = max(Double(pages) * left / Double(days), 1 / Double(days))
            let rate = pace.map { Double(pages) / $0 }
            let most = rate.flatMap { each in mostMinutesInDay.map { $0 * each } }
            return Plan(due: due, days: days, perDay: perDay, basis: .pages, most: most)
        }
        guard let pace else { return nil }
        // no pages: minutes at the reader's pace, and the most they read in a day as it is
        return Plan(due: due, days: days, perDay: max(left * pace / Double(days), 1 / Double(days)),
                    basis: .minutes, most: mostMinutesInDay)
    }

    /// The plan for an audiobook: the minutes of listening left in it at the speed it plays (`rate` — 1× before
    /// anything has been heard), from where the reader is — the plan of minutes a day a read book gets, in listening
    /// time, held to the most they listen to in a day. Nil for a date that has gone, a book finished, no days, or
    /// before anything has been heard (there is no recording's length to go on).
    static func listeningPlan(
        due: Date, position: Double?, progress: Double, rate: Double, mostMinutesInDay: Double?,
        now: Date = Date(), calendar: Calendar = .current
    ) -> Plan? {
        guard !isStale(due: due, progress: progress, now: now, calendar: calendar),
              let days = days(from: now, to: due, calendar: calendar),
              let left = ReadingPace.listeningLeft(position: position, progress: progress,
                                                  rate: rate.isFinite && rate > 0 ? rate : 1)
        else { return nil }
        return Plan(due: due, days: days, perDay: max(left / Double(days), 1 / Double(days)),
                    basis: .listening, most: mostMinutesInDay)
    }

    /// "32 pages", "45 min", "2 h 15 min" — what a day would hold, as the reader would say it.
    static func amount(_ plan: Plan) -> String {
        let value = max(1, Int(plan.perDay.rounded()))
        switch plan.basis {
        case .pages:
            return "\(value) \(value == 1 ? "page" : "pages")"
        case .minutes:
            return "\(value) min"
        case .listening:
            // an audiobook's day can be hours long, and "2 h 15 min" is how listening is said
            guard value >= 60 else { return "\(value) min" }
            let hours = value / 60, minutes = value % 60
            return minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes) min"
        }
    }

    /// "about 32 pages a day" — the plan in the app's own words, under the Reading tab's ribbon and on Book Info's
    /// row — and, for a date that would take more than they ever do, "more than you read in a day" (an audiobook's is
    /// "more than you listen to in a day").
    static func label(_ plan: Plan) -> String {
        guard plan.beyondThem else { return "about \(amount(plan)) a day" }
        return plan.basis == .listening ? "more than you listen to in a day" : "more than you read in a day"
    }
}

extension Book {
    /// The plan to finish this book by the date kept with it (`planDue`): in pages or minutes for a book read, and in
    /// listening time at `rate` — the speed the audiobook plays at — for one being listened to. Nil without a date,
    /// for one that has gone, and for a finished book.
    func finishPlan(_ sessions: [ReadingSession], rate: Double = 1, now: Date = Date(),
                    calendar: Calendar = .current) -> FinishPlan.Plan? {
        guard let due = planDue.map({ Date(timeIntervalSince1970: $0) }) else { return nil }
        if isAudio {
            return FinishPlan.listeningPlan(
                due: due, position: audioPosition, progress: progression ?? 0, rate: rate,
                mostMinutesInDay: FinishPlan.mostListenedInDay(sessions, calendar: calendar),
                now: now, calendar: calendar)
        }
        return FinishPlan.plan(
            due: due, progress: progression ?? 0, pages: pages,
            minutesPerBook: ReadingPace.minutesPerBook(sessions, bookID: id),
            mostMinutesInDay: FinishPlan.mostMinutesInDay(sessions, calendar: calendar),
            now: now, calendar: calendar)
    }
}


/// A date kept with a book, told about before it comes: two mornings out, the app posts its own notification —
/// “Dune” by 20 March · about 28 pages a day. Pure, so the checks can work the dates out — a `Calendar` and "now"
/// come in — and `Reminders` (`Notifications/Reminders.swift`) lines them up in iOS's hands.
///
/// A plan is told once, when it is first set and when it is set again for another date, and never while it is
/// already in hand: a date inside the two mornings says nothing at all, since the reader picked it knowing when it
/// is. Clearing the date, finishing the book and letting the date pass all take the notification back.
enum PlanNotice {
    /// The hour it comes at, in minutes after midnight: 9:00 am, before the day's reading rather than at the end of it.
    static let hour = 9 * 60

    /// How many mornings before the date it is told: two, so a weekend's worth of reading can still be moved about.
    static let lead = 2

    /// What a plan's notification is called in iOS's list — the book and the date, so one book's plan made again
    /// for another date is one notification, and every book's are told apart.
    static let prefix = "plan-due-"

    static func identifier(for book: UUID, due: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: due)
        return prefix + book.uuidString + "-" + String(format: "%04d-%02d-%02d",
                                                       parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Which book an identifier names — nil for one that is not a plan's. The book is the first 36 letters after the
    /// prefix, the date written after it.
    static func bookID(in identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        let rest = identifier.dropFirst(prefix.count)
        return UUID(uuidString: String(rest.prefix(36)))
    }

    /// Whether a plan is worth telling about: its date is still ahead, the book is not finished, and there are at
    /// least two mornings left to be told on. A date inside that says nothing — it is already in hand, and a
    /// notification about it would be the app saying what the reader decided a moment ago.
    static func shouldTell(due: Date, progress: Double, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !FinishPlan.isStale(due: due, progress: progress, now: now, calendar: calendar) else { return false }
        guard let when = moment(due: due, now: now, calendar: calendar) else { return false }
        return when > now
    }

    /// When it is told: the morning `lead` days before the date, at `hour` — nil for a date whose morning has
    /// already gone by, or whose date has.
    static func moment(due: Date, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let dueDay = calendar.startOfDay(for: due)
        guard dueDay >= calendar.startOfDay(for: now),
              let morning = calendar.date(byAdding: .day, value: -lead, to: dueDay),
              let at = calendar.date(bySettingHour: hour / 60, minute: hour % 60, second: 0, of: morning)
        else { return nil }
        return at
    }

    /// What it says: the book, its date and what a day holds — “Dune” by 20 March · about 28 pages a day. The date
    /// is said the way the Reading tab says it, so the two read as one thing.
    static func body(title: String, plan: FinishPlan.Plan) -> String {
        "“\(title)” by \(plan.due.formatted(.dateTime.month(.wide).day())) · \(FinishPlan.label(plan))"
    }

    /// The dates of every plan to tell about, from the books and where they have got to — the ones this app should
    /// have in iOS's list by the end of a look. A book with no date, a finished one and a date inside the lead are
    /// not here.
    static func wanted(
        _ books: [Book], sessions: [ReadingSession], rate: (Book) -> Double = { _ in 1 },
        now: Date = Date(), calendar: Calendar = .current
    ) -> [(id: String, book: UUID, at: Date, body: String)] {
        // the element's own type is written out: a closure that can return nil in more than one place has nothing
        // for the compiler to work back from
        books.compactMap { book -> (id: String, book: UUID, at: Date, body: String)? in
            guard let due = book.planDue.map({ Date(timeIntervalSince1970: $0) }),
                  let plan = book.finishPlan(sessions, rate: rate(book), now: now, calendar: calendar),
                  shouldTell(due: due, progress: book.progression ?? 0, now: now, calendar: calendar),
                  let at = moment(due: due, now: now, calendar: calendar)
            else { return nil }
            return (identifier(for: book.id, due: due, calendar: calendar), book.id, at,
                    PlanNotice.body(title: book.title, plan: plan))
        }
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
            // a sitting that read on to the end of the book finished it
            if session.finishedBook { finished.insert(session.bookID) }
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
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous).map(calendar.startOfDay) == date {
                run += 1
            } else {
                run = 1
            }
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

        /// The goal to show with `year`'s figures: the one set now, and only for the year it is set in — this year's
        /// goal says nothing of a year gone by.
        static func current(for year: Int, now: Date = Date(), calendar: Calendar = .current) -> Goal? {
            year == calendar.component(.year, from: now) ? current : nil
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
