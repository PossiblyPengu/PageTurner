import Foundation

/// A plan to finish by a date (`FinishPlan`): the days there are, what a day would hold in pages or in minutes at the
/// reader's own pace, the most they read in a day — and a date that has gone, or a book finished, which clears it.
func finishPlanChecks() {
    section("The days a plan has")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    func at(_ day: Int, _ hour: Int = 9, month: Int = 3, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    let now = at(10, 12)

    check("today is one day", FinishPlan.days(from: now, to: at(10), calendar: calendar) == 1)
    check("a week from now is eight days, today counted", FinishPlan.days(from: now, to: at(17), calendar: calendar) == 8)
    check("a day that has gone has no days", FinishPlan.days(from: now, to: at(9), calendar: calendar) == nil)
    check("a year is a plan, and a day past it is not",
          FinishPlan.days(from: now, to: at(10, 12, month: 3, year: 2027), calendar: calendar) == 366
              && FinishPlan.days(from: now, to: at(11, 12, month: 3, year: 2027), calendar: calendar) == nil)

    section("What a day would hold")
    let pages = FinishPlan.plan(due: at(17), progress: 0.5, pages: 452, minutesPerBook: 452,
                                mostMinutesInDay: 40, now: now, calendar: calendar)
    check("half of 452 pages over 8 days is about 28 pages a day",
          pages.map { Int($0.perDay.rounded()) } == 28 && pages?.basis == .pages,
          pages.map { "\($0.perDay)" } ?? "none")
    check("said as the reader would", pages.map(FinishPlan.label) == "about 28 pages a day",
          pages.map(FinishPlan.label) ?? "none")

    let minutes = FinishPlan.plan(due: at(29), progress: 0.25, pages: nil, minutesPerBook: 400,
                                  mostMinutesInDay: 60, now: now, calendar: calendar)
    check("300 minutes over 20 days is 15 min a day",
          minutes.map { Int($0.perDay.rounded()) } == 15 && minutes?.basis == .minutes,
          minutes.map { "\($0.perDay)" } ?? "none")
    check("said as the reader would", minutes.map(FinishPlan.label) == "about 15 min a day")
    check("a book that gives no pages and has no pace has no plan",
          FinishPlan.plan(due: at(17), progress: 0.2, pages: nil, minutesPerBook: nil,
                          mostMinutesInDay: 40, now: now, calendar: calendar) == nil)

    section("A date beyond what they do")
    let tooMuch = FinishPlan.plan(due: at(10), progress: 0, pages: 452, minutesPerBook: 452,
                                  mostMinutesInDay: 40, now: now, calendar: calendar)
    check("a whole book today is more than they ever read in a day",
          tooMuch?.beyondThem == true && tooMuch.map(FinishPlan.label) == "more than you read in a day",
          tooMuch.map(FinishPlan.label) ?? "none")
    check("a plan within a day of their best is kept as a figure", pages?.beyondThem == false)

    section("A date that clears the plan")
    check("a book that is finished has no plan",
          FinishPlan.plan(due: at(17), progress: 1, pages: 452, minutesPerBook: 452,
                          mostMinutesInDay: 40, now: now, calendar: calendar) == nil)
    check("a date that has gone is stale, and one that is coming is not",
          FinishPlan.isStale(due: at(9), progress: 0.1, now: now, calendar: calendar)
              && !FinishPlan.isStale(due: at(11), progress: 0.1, now: now, calendar: calendar))
    check("a finished book is stale too",
          FinishPlan.isStale(due: at(17), progress: 1, now: now, calendar: calendar))

    section("The most they read in a day")
    let dune = UUID()
    func sitting(_ end: Date, _ minutes: Double, _ audio: Bool = false) -> ReadingSession {
        ReadingSession(bookID: dune, title: "Dune", end: end, minutes: minutes,
                       progressStart: 0, progressEnd: 0.1, audio: audio)
    }
    let sessions = [sitting(at(10, 9), 30), sitting(at(10, 20), 45), sitting(at(9, 20), 60)]
    check("a day's sittings add up to it",
          FinishPlan.mostMinutesInDay(sessions, calendar: calendar) == 75,
          "\(FinishPlan.mostMinutesInDay(sessions, calendar: calendar) ?? -1)")
    check("a log with nothing in it has no most",
          FinishPlan.mostMinutesInDay([], calendar: calendar) == nil)

    section("The most they listen to in a day")
    let listened = [sitting(at(10, 9), 40, true), sitting(at(10, 20), 50, true), sitting(at(9, 20), 30, true),
                    sitting(at(8, 20), 300)]
    check("a day's listening adds up, and the read minutes are not in it",
          FinishPlan.mostListenedInDay(listened, calendar: calendar) == 90,
          "\(FinishPlan.mostListenedInDay(listened, calendar: calendar) ?? -1)")
    check("what they read in a day counts the read minutes alone",
          FinishPlan.mostMinutesInDay(listened, calendar: calendar) == 300)
    check("a log with nothing listened to has no most",
          FinishPlan.mostListenedInDay([sitting(at(10, 9), 40)], calendar: calendar) == nil)

    section("An audiobook's plan")
    // 12 hours, a quarter heard at 1.5×: 360 minutes of listening left, over 31 days
    let listening = FinishPlan.listeningPlan(due: at(9, 12, month: 4), position: 10_800, progress: 0.25, rate: 1.5,
                                              mostMinutesInDay: 90, now: now, calendar: calendar)
    check("12 h a quarter heard at 1.5× is about 12 min a day for a month",
          listening.map { Int($0.perDay.rounded()) } == 12 && listening?.basis == .listening,
          listening.map { "\($0.perDay)" } ?? "none")
    check("said as the reader would", listening.map(FinishPlan.label) == "about 12 min a day",
          listening.map(FinishPlan.label) ?? "none")

    // the same recording at 1× over 4 days: 135 minutes a day, said in hours
    let hours = FinishPlan.listeningPlan(due: at(13), position: 10_800, progress: 0.25, rate: 1,
                                          mostMinutesInDay: 90, now: now, calendar: calendar)
    check("a long listening day is said in hours, not 135 min",
          hours.map { Int($0.perDay.rounded()) } == 135 && hours.map(FinishPlan.amount) == "2 h 15 min",
          hours.map { "\($0.perDay) → \(FinishPlan.amount($0))" } ?? "none")

    let loud = FinishPlan.listeningPlan(due: at(10), position: 10_800, progress: 0.25, rate: 1.5,
                                         mostMinutesInDay: 60, now: now, calendar: calendar)
    check("a whole recording today is more than they listen to in a day",
          loud?.beyondThem == true && loud.map(FinishPlan.label) == "more than you listen to in a day",
          loud.map(FinishPlan.label) ?? "none")
    check("an audiobook with nothing heard has no plan",
          FinishPlan.listeningPlan(due: at(13), position: nil, progress: 0, rate: 1,
                                    mostMinutesInDay: nil, now: now, calendar: calendar) == nil)

    section("A book with a date")
    var book = Book(id: UUID(), title: "Dune", author: "Frank Herbert", fileName: "dune.epub",
                    fileNames: ["dune.epub"], addedAt: now)
    book.pages = 452
    book.progression = 0.5
    book.planDue = at(17).timeIntervalSince1970
    check("the date kept with the book makes the plan", book.finishPlan([], now: now, calendar: calendar) != nil)
    book.planDue = nil
    check("a book with no date has no plan", book.finishPlan([], now: now, calendar: calendar) == nil)

    var audiobook = Book(id: UUID(), title: "Dune", author: "Frank Herbert", fileName: "dune.m4b",
                         fileNames: ["dune.m4b"], addedAt: now)
    audiobook.audioPosition = 10_800
    audiobook.progression = 0.25
    audiobook.planDue = at(13).timeIntervalSince1970
    let planned = audiobook.finishPlan([], rate: 1, now: now, calendar: calendar)
    check("an audiobook's date makes a plan in listening time",
          planned?.basis == .listening && planned.map { Int($0.perDay.rounded()) } == 135,
          planned.map { "\($0.perDay)" } ?? "none")
    check("at 1.5× it takes two thirds as long",
          audiobook.finishPlan([], rate: 1.5, now: now, calendar: calendar)
              .map { Int($0.perDay.rounded()) } == 90)

    section("A catalogue from before the plan")
    let old = """
    [{"id":"\(UUID().uuidString)","title":"Old","author":"A","fileName":"x.epub","addedAt":1760000000}]
    """
    if let b = (try? JSONDecoder().decode([Book].self, from: Data(old.utf8)))?.first {
        check("a book kept before the plan has none", b.planDue == nil)
    } else {
        check("a book kept before the plan has none", false)
    }
}
