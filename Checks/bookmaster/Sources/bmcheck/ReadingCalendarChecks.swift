import Foundation

/// The Reading Stats calendar (`ReadingCalendar`): a day shaded by the minutes read on it and kept with the sittings that
/// made them, the empty days that line the grid up under the weekday names, and a month with nothing read in it still
/// there.
func readingCalendarChecks() {
    section("The calendar")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 1
    // the month's name is the calendar's own words — English here, as the reader's locale gives them on the phone
    calendar.locale = Locale(identifier: "en_US_POSIX")

    // a day is its start, as the calendar keeps it — midnight, not noon
    func at(_ month: Int, _ day: Int, _ year: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
    func session(_ title: String, on date: Date, minutes: Double, audio: Bool = false) -> ReadingSession {
        ReadingSession(bookID: UUID(), title: title, end: date, minutes: minutes,
                       progressStart: 0, progressEnd: 0.1, audio: audio)
    }

    let sessions = [
        session("Dune", on: at(3, 3, 2026), minutes: 20),
        session("Dune", on: at(3, 3, 2026).addingTimeInterval(3_600), minutes: 10),
        session("Piranesi", on: at(3, 5, 2026), minutes: 35, audio: true),
        session("Dune", on: at(1, 9, 2026), minutes: 25),
        session("Dune", on: at(1, 9, 2026).addingTimeInterval(3_600), minutes: 5),
        // a sitting with no minutes is not reading
        session("Dune", on: at(2, 2, 2026), minutes: 0),
        // …and one from before the year shown is not in it
        session("Dune", on: at(8, 20, 2024), minutes: 60),
    ]
    let months = ReadingCalendar.months(sessions, ending: at(3, 10, 2026), count: 12, calendar: calendar)
    check("twelve months, oldest first",
          months.count == 12 && months.first?.date == at(4, 1, 2025) && months.last?.date == at(3, 1, 2026),
          months.map { "\($0.date)" }.joined(separator: " "))
    check("a month nothing was read in is kept, its days all there and none of them read",
          months.first?.minutes == 0
              && months.first?.days.compactMap { $0 }.count == 30
              && months.first?.days.compactMap { $0 }.allSatisfy { $0.minutes == 0 && $0.sessions.isEmpty } == true,
          "\(String(describing: months.first?.minutes))")
    check("the grid is whole weeks, whatever day a month starts on",
          months.allSatisfy { $0.days.count % 7 == 0 }, months.map { "\($0.days.count)" }.joined(separator: " "))
    // April 2025 starts on a Tuesday: two blank days before the 1st; March 2026 on a Sunday: none
    check("a day in the month is there, with blanks either side of it",
          months.first?.days.compactMap { $0 }.first?.date == at(4, 1, 2025)
              && months.last?.days.first??.date == at(3, 1, 2026)
              && months.last?.days.compactMap { $0 }.last?.date == at(3, 31, 2026),
          "\(months.last?.days.count ?? 0) cells")

    let march = months.last
    check("a month holds every minute read in it", march?.minutes == 65, "\(String(describing: march?.minutes))")
    let third = march?.days.compactMap { $0 }.first { $0.date == at(3, 3, 2026) }
    check("two sittings on a day add up", third?.minutes == 30, "\(String(describing: third?.minutes))")
    check("a day keeps its sittings, oldest first", third?.sessions.map(\.minutes) == [20, 10])
    check("whether a sitting was a listen is kept with it",
          march?.days.compactMap { $0 }.first { $0.date == at(3, 5, 2026) }?.sessions.first?.audio == true)
    check("a sitting from before the year shown is left out",
          months.reduce(0) { $0 + $1.minutes } == 95, "\(months.reduce(0) { $0 + $1.minutes })")
    check("a sitting with no minutes is not a day of reading",
          months.first { $0.date == at(2, 1, 2026) }?
              .days.compactMap { $0 }.first { $0.date == at(2, 2, 2026) }?.sessions.isEmpty == true)

    section("A month to share")
    if let march {
        let report = ReadingMonth.of(march, calendar: calendar)
        check("its name, its minutes and the part listened to",
              report.name == "March" && report.minutes == 65 && report.listenMinutes == 35,
              "\(report.name) \(report.minutes) \(report.listenMinutes)")
        check("the days read", report.daysRead == 2 && report.booksFinished == 0)
        check("the longest streak, and the day read most",
              report.longestStreak == 1 && report.busiest?.date == at(3, 5, 2026),
              "\(report.longestStreak) \(String(describing: report.busiest?.date))")
        check("a month something was read in is worth drawing", report.worthDrawing)
    } else {
        check("March is in the calendar, to be drawn", false)
    }
    if let quiet = months.first {
        let empty = ReadingMonth.of(quiet, calendar: calendar)
        check("a month nothing was read in is not worth drawing, and has no busiest day",
              !empty.worthDrawing && empty.busiest == nil && empty.minutes == 0 && empty.daysRead == 0,
              "\(empty.minutes) \(empty.daysRead)")
    }

    // a month made by hand: a book finished over two days, with a day off between the runs
    let dune = UUID()
    func day(_ number: Int, _ minutes: Double, finish: Bool = false) -> ReadingCalendar.Day {
        let date = at(4, number, 2026)
        let sitting = ReadingSession(bookID: dune, title: "Dune", end: date, minutes: minutes,
                                     progressStart: 0.9, progressEnd: finish ? 1 : 0.95, audio: false)
        return ReadingCalendar.Day(date: date, minutes: minutes, sessions: [sitting])
    }
    let april = ReadingCalendar.Month(
        date: at(4, 1, 2026),
        days: [day(1, 30, finish: true), day(2, 20, finish: true), nil, day(4, 15), day(5, 10)],
        minutes: 75)
    let aprilReport = ReadingMonth.of(april, calendar: calendar)
    check("a book finished is counted once, and a day off breaks the streak",
          aprilReport.booksFinished == 1 && aprilReport.longestStreak == 2 && aprilReport.daysRead == 4,
          "books \(aprilReport.booksFinished), streak \(aprilReport.longestStreak), days \(aprilReport.daysRead)")
    check("the day read most is the calendar's own", aprilReport.busiest?.date == at(4, 1, 2026))

    // where the clocks go forward at midnight on the 1st (Asunción, 1 October 2023), the month's first day begins at
    // 01:00 — the days after it still begin at midnight, and are found by the sittings on them
    if let asuncion = TimeZone(identifier: "America/Asuncion") {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = asuncion
        let noon = { (day: Int) in local.date(from: DateComponents(year: 2023, month: 10, day: day, hour: 12))! }
        let read = [session("Dune", on: noon(2), minutes: 20), session("Dune", on: noon(15), minutes: 10)]
        let october = ReadingCalendar.months(read, ending: noon(20), count: 1, calendar: local).first
        let found = october?.days.compactMap { $0 }.filter { $0.minutes > 0 }.count ?? 0
        check("a month that begins at 01:00 still finds its days' sittings",
              october?.minutes == 30 && found == 2, "\(String(describing: october?.minutes)) on \(found) days")
        let stats = ReadingStats.compute(read + [session("Dune", on: noon(1), minutes: 5),
                                                 session("Dune", on: noon(3), minutes: 5)],
                                         now: noon(3), calendar: local)
        check("a streak runs on over a day that began at 01:00", stats.currentStreak == 3, "\(stats.currentStreak)")
    }
}
