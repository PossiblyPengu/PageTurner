import Foundation

/// The reminder to read (`ReadingReminder`): the nights it schedules from the sittings and the hour the reader
/// picked — a day already read has none, a night that has gone is left for tomorrow, and the seven nights still
/// reach past a week that has been read.
func readReminderChecks() {
    section("The reminder to read")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!

    func at(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }
    let dune = UUID()
    func sitting(_ end: Date, _ minutes: Double = 25) -> ReadingSession {
        ReadingSession(bookID: dune, title: "Dune", end: end, minutes: minutes,
                       progressStart: 0, progressEnd: 0.1, audio: false)
    }
    let evening = 20 * 60

    check("eight o'clock to start", ReadingReminder.defaultMinutes == evening)
    check("the hour on a day is the hour picked",
          ReadingReminder.moment(on: at(10), minutes: evening, calendar: calendar) == at(10, 20))
    check("midnight is an hour, and so is a minute to it",
          ReadingReminder.moment(on: at(10), minutes: 0, calendar: calendar) == at(10, 0)
              && ReadingReminder.moment(on: at(10), minutes: 1439, calendar: calendar) == at(10, 23, 59))
    check("an hour that is not one has no night",
          ReadingReminder.moment(on: at(10), minutes: 24 * 60, calendar: calendar) == nil
              && ReadingReminder.moment(on: at(10), minutes: -1, calendar: calendar) == nil)

    section("A day that has been read")
    check("a day with nothing on it has not been read",
          !ReadingReminder.isRead(at(10, 20), sessions: [], calendar: calendar))
    check("a sitting reads its day",
          ReadingReminder.isRead(at(10, 20), sessions: [sitting(at(10, 18, 30))], calendar: calendar))
    check("a tap that left the reader in the book is not reading",
          !ReadingReminder.isRead(at(10, 20), sessions: [sitting(at(10, 18, 30), 0)], calendar: calendar))
    check("nor is a sitting in the seconds",
          !ReadingReminder.isRead(at(10, 20), sessions: [sitting(at(10, 18, 30), 0.5)], calendar: calendar))
    check("the minute a streak counts is reading",
          ReadingReminder.isRead(at(10, 20), sessions: [sitting(at(10, 18, 30), 0.5), sitting(at(10, 19), 0.5)],
                                 calendar: calendar))
    check("a number the log cannot read is no time either",
          !ReadingReminder.isRead(at(10, 20), sessions: [sitting(at(10, 18, 30), .nan)], calendar: calendar))
    check("a sitting just after midnight reads the day it ends on, not the one before",
          ReadingReminder.isRead(at(11), sessions: [sitting(at(11, 0, 30))], calendar: calendar)
              && !ReadingReminder.isRead(at(10), sessions: [sitting(at(11, 0, 30))], calendar: calendar))
    check("another day's sitting is not this day's",
          !ReadingReminder.isRead(at(10, 20), sessions: [sitting(at(9, 20))], calendar: calendar))

    section("The nights to schedule")
    let week = ReadingReminder.nights(from: at(10, 14), minutes: evening, count: 7, sessions: [], calendar: calendar)
    check("seven nights, tonight first",
          week.count == 7 && week.first == at(10, 20) && week.last == at(16, 20),
          "\(week.count) nights: \(week.first.map { "\($0)" } ?? "none") → \(week.last.map { "\($0)" } ?? "none")")
    check("each at the hour, one a day",
          zip(week, week.dropFirst()).allSatisfy { a, b in
              calendar.dateComponents([.hour, .minute], from: b).hour == 20 && b.timeIntervalSince(a) == 86_400
          })

    // an hour that has gone tonight: the first night is tomorrow's
    let late = ReadingReminder.nights(from: at(10, 21), minutes: evening, count: 7, sessions: [], calendar: calendar)
    check("a night that has gone is left for tomorrow", late.first == at(11, 20) && late.count == 7,
          late.first.map { "\($0)" } ?? "none")

    // a day read: its night is not made, and the seven reach a day further
    let readOne = ReadingReminder.nights(
        from: at(10, 14), minutes: evening, count: 7, sessions: [sitting(at(11, 18))], calendar: calendar)
    check("a day read has no reminder",
          readOne.count == 7 && readOne.first == at(10, 20) && readOne[1] == at(12, 20) && readOne.last == at(17, 20),
          readOne.map { "\(calendar.component(.day, from: $0))" }.joined(separator: ", "))

    // a week read ahead: the seven still come, from the day after it
    let readWeek = ReadingReminder.nights(
        from: at(10, 14), minutes: evening, count: 7,
        sessions: (10 ... 16).map { sitting(at($0, 18)) }, calendar: calendar)
    check("a week read still leaves seven nights",
          readWeek.count == 7 && readWeek.first == at(17, 20) && readWeek.last == at(23, 20),
          "\(readWeek.count) nights, first \(readWeek.first.map { "\($0)" } ?? "none")")

    let readFortnight = ReadingReminder.nights(
        from: at(10, 14), minutes: evening, count: 7,
        sessions: (10 ... 23).map { sitting(at($0, 18)) }, calendar: calendar)
    check("a fortnight read leaves nothing to schedule", readFortnight.isEmpty)

    check("no nights asked for, none made",
          ReadingReminder.nights(from: at(10, 14), minutes: evening, count: 0, sessions: [], calendar: calendar).isEmpty)
    check("an hour that is not one makes no night",
          ReadingReminder.nights(from: at(10, 14), minutes: 24 * 60, count: 7, sessions: [], calendar: calendar).isEmpty)

    // midnight: tonight's has not come at nine in the evening — today's own is the day after
    let midnight = ReadingReminder.nights(from: at(10, 21), minutes: 0, count: 2, sessions: [], calendar: calendar)
    check("midnight is an hour too", midnight.first == at(11, 0) && midnight.count == 2,
          midnight.map { "\($0)" }.joined(separator: ", "))
}
