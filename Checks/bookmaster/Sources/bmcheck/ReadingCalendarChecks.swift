import Foundation

/// The Reading Stats calendar (`ReadingCalendar`): a day shaded by the minutes read on it and kept with the sittings that
/// made them, the empty days that line the grid up under the weekday names, and a month with nothing read in it still
/// there.
func readingCalendarChecks() {
    section("The calendar")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 1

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
}
