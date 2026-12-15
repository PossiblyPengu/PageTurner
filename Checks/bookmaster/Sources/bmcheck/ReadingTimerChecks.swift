import Foundation

/// The reading timer (`ReadingTimer`): the moment it runs out, what is left of it on the way back, what its notification
/// says, and what the menu calls its length.
func readingTimerChecks() {
    section("The reading timer")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: hour, minute: minute, second: second))!
    }
    let now = at(12, 0, 20)

    check("the menu offers 15, 30 or 45 minutes, or an hour", ReadingTimer.choices == [15, 30, 45, 60],
          "\(ReadingTimer.choices)")
    check("the menu's words", ReadingTimer.label(minutes: 15) == "15 minutes"
            && ReadingTimer.label(minutes: 60) == "1 hour", ReadingTimer.label(minutes: 60))

    check("a timer for 15 minutes runs out a quarter of an hour later",
          ReadingTimer.moment(minutes: 15, from: now) == at(12, 15, 20))
    let hour = ReadingTimer.state(minutes: 60, from: now)
    check("an hour's starts now and ends an hour later",
          hour?.startedAt == now && hour?.endsAt == at(13, 0, 20))
    check("no length, or one before nothing, is no timer",
          ReadingTimer.state(minutes: 0, from: now) == nil && ReadingTimer.state(minutes: -5, from: now) == nil)

    if let hour {
        check("a timer still running is live, and its moment left is its end",
              ReadingTimer.isLive(hour, now: at(12, 30))
                  && ReadingTimer.moment(until: hour.endsAt, from: at(12, 30)) == hour.endsAt)
        check("a timer that ran out while the app was away has no moment left",
              !ReadingTimer.isLive(hour, now: hour.endsAt)
                  && ReadingTimer.moment(until: hour.endsAt, from: hour.endsAt) == nil
                  && ReadingTimer.moment(until: hour.endsAt, from: at(14, 0)) == nil)
    }

    check("its notification says the book and the minutes read",
          ReadingTimer.body(title: "Dune", minutes: 30) == "“Dune” · 30 minutes read",
          ReadingTimer.body(title: "Dune", minutes: 30))
    check("one minute is a minute", ReadingTimer.body(title: "Dune", minutes: 1) == "“Dune” · 1 minute read")

    let dune = UUID(), other = UUID()
    check("a book's timer is one notification, its own, so a second replaces the first",
          ReadingTimer.identifier(for: dune) == ReadingTimer.identifier(for: dune)
              && ReadingTimer.identifier(for: dune) != ReadingTimer.identifier(for: other)
              && ReadingTimer.identifier(for: dune).hasPrefix(ReadingTimer.prefix))
    check("it is one of the app's own kinds, and its identifier says so",
          NoticeKind.of(identifier: ReadingTimer.identifier(for: dune)) == .timer)
    check("it shows even over a book, since the reader asked for it",
          NoticeKind.timer.title == "Time’s Up"
              && NoticeKind.showsInFront(.timer, bookOpen: true, dayRead: true, planLive: false))
    check("a tap on it opens the book it names, and it has no switch of its own",
          NoticeKind.destination(.timer, info: [NoticeKind.bookKey: dune.uuidString]) == .book(dune)
              && !NoticeKind.listed.contains(.timer))
}
