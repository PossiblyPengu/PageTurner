import Foundation

/// Taking a sitting back out of the log (`SittingEdit`): which one a delete takes out, where Undo puts it back, and
/// what the day, the week, the streak, the calendar and the year say with it gone.
func sittingEditChecks() {
    section("A sitting taken out of the log")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    func at(_ day: Int, _ hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }
    let dune = UUID(), piranesi = UUID()
    func sitting(_ id: UUID, _ title: String, _ end: Date, _ minutes: Double) -> ReadingSession {
        ReadingSession(bookID: id, title: title, end: end, minutes: minutes,
                       progressStart: 0, progressEnd: 0.1, audio: false)
    }
    let first = sitting(dune, "Dune", at(10, 9), 25)
    let second = sitting(piranesi, "Piranesi", at(10, 20), 40)
    let third = sitting(dune, "Dune", at(11, 9), 15)
    let log = [first, second, third]

    let (left, taken) = SittingEdit.remove(second.id, from: log)
    check("a delete takes out the one it names", taken?.id == second.id && left.count == 2,
          "took \(taken?.title ?? "nothing")")
    check("and leaves the one beside it",
          left.contains { $0.id == first.id } && left.contains { $0.id == third.id })
    let stranger = SittingEdit.remove(UUID(), from: log)
    check("a sitting that is not there takes nothing out", stranger.taken == nil && stranger.sessions.count == 3)

    check("Undo puts it back where it was, in order",
          SittingEdit.restore(second, into: left).map(\.id) == [first.id, second.id, third.id])
    check("and never the same sitting twice", SittingEdit.restore(second, into: left).count == 3
          && SittingEdit.restore(second, into: log).count == 3)

    section("What the numbers say afterwards")
    // a day's only sitting: the 10th holds it alone, and the streak runs through the 11th and the 10th
    let two = [second, third]
    let (one, gone) = SittingEdit.remove(second.id, from: two)
    let full = ReadingStats.compute(two, now: at(11, 12), calendar: calendar)
    let short = ReadingStats.compute(one, now: at(11, 12), calendar: calendar)
    check("a day's only sitting leaves the day blank, and the streak a day shorter",
          gone?.id == second.id && short.currentStreak == 1 && full.currentStreak == 2,
          "\(full.currentStreak) → \(short.currentStreak)")
    check("the week and the all-time total lose just that sitting",
          full.minutesLast7Days - short.minutesLast7Days == 40
              && full.minutesTotal - short.minutesTotal == 40 && short.sessionCount == 1,
          "\(full.minutesLast7Days) → \(short.minutesLast7Days)")

    let month = ReadingCalendar.months(two, ending: at(11, 12), count: 1, calendar: calendar)
    let bare = ReadingCalendar.months(one, ending: at(11, 12), count: 1, calendar: calendar)
    func day(_ months: [ReadingCalendar.Month], _ number: Int) -> ReadingCalendar.Day? {
        months.first?.days.compactMap { $0 }.first { calendar.component(.day, from: $0.date) == number }
    }
    check("the calendar's day loses its sitting and the shading with it",
          (day(month, 10)?.minutes ?? -1) == 40 && (day(bare, 10)?.minutes ?? -1) == 0
              && (day(bare, 10)?.sessions.isEmpty ?? false),
          "\(day(month, 10)?.minutes ?? -1) → \(day(bare, 10)?.minutes ?? -1)")
    check("the month's total loses it too", (month.first?.minutes ?? 0) - (bare.first?.minutes ?? 0) == 40)

    let thisYear = ReadingYear.compute(two, year: 2026, calendar: calendar)
    let yearWithout = ReadingYear.compute(one, year: 2026, calendar: calendar)
    check("the year loses it too", thisYear.minutes - yearWithout.minutes == 40,
          "\(thisYear.minutes) → \(yearWithout.minutes)")

    section("A day read from the log")
    let evening = ReadingCalendar.day(at(10, 12), in: two, calendar: calendar)
    check("a day holds only its own sittings, oldest first",
          evening.sessions.map(\.id) == [second.id] && evening.minutes == 40,
          evening.sessions.map(\.title).joined(separator: ", "))
    check("a day with nothing left has no sittings and no minutes",
          ReadingCalendar.day(at(10, 12), in: one, calendar: calendar).sessions.isEmpty
              && ReadingCalendar.day(at(10, 12), in: one, calendar: calendar).minutes == 0)
    check("a sitting with no minutes is not reading",
          ReadingCalendar.day(at(10, 12), in: [sitting(dune, "Dune", at(10, 12), 0)], calendar: calendar)
              .sessions.isEmpty)
}
