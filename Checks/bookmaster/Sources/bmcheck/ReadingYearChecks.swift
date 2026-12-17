import Foundation

/// The year in books (`ReadingYear`): what a year's sittings add up to, the year before it for the comparison, and the
/// picker that reaches back through the log.
func readingYearChecks() {
    section("The year in books")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 1

    func at(_ month: Int, _ day: Int, _ year: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
    func session(_ id: UUID, _ title: String, on date: Date, minutes: Double,
                 audio: Bool = false, to end: Double = 0.5) -> ReadingSession {
        ReadingSession(bookID: id, title: title, end: date, minutes: minutes,
                       progressStart: 0, progressEnd: end, audio: audio)
    }

    let dune = UUID(), circe = UUID(), piranesi = UUID()
    let sessions = [
        session(dune, "Dune", on: at(1, 5, 2026), minutes: 60, audio: true, to: 0.995),
        session(piranesi, "Piranesi", on: at(1, 5, 2026), minutes: 30),
        session(dune, "Dune", on: at(1, 6, 2026), minutes: 20),
        session(circe, "Circe", on: at(3, 2, 2026), minutes: 45, audio: true),
        // the year before, kept only for the comparison
        session(dune, "Dune", on: at(12, 30, 2025), minutes: 40),
        // a sitting with no minutes is not reading
        session(circe, "Circe", on: at(3, 3, 2026), minutes: 0),
    ]
    let authors = [dune: "Frank Herbert", piranesi: "Susanna Clarke", circe: "Madeline Miller"]
    let report = ReadingYear.compute(sessions, year: 2026, authors: authors, calendar: calendar)

    check("every minute of the year, and the part of it listened to",
          report.minutes == 155 && report.listenMinutes == 105 && report.sessionCount == 4,
          "\(report.minutes) min, \(report.listenMinutes) listened, \(report.sessionCount) sittings")
    check("the days read and the longest run of them",
          report.daysRead == 3 && report.longestStreak == 2, "\(report.daysRead) days, \(report.longestStreak) in a run")
    check("the books a sitting reached the end of", report.booksFinished == 1, "\(report.booksFinished)")

    // a book finished last year, opened again this year to look a passage up, is not finished again
    let lookedUp = ReadingSession(bookID: piranesi, title: "Piranesi", end: at(1, 3, 2026), minutes: 4,
                                  progressStart: 1, progressEnd: 1, audio: false)
    let again = ReadingYear.compute(sessions + [lookedUp], year: 2026, calendar: calendar)
    check("a sitting with a book already finished is not another finish", again.booksFinished == 1,
          "\(again.booksFinished)")
    check("a sitting that reads on to the end finishes its book",
          ReadingSession(bookID: piranesi, title: "Piranesi", end: at(1, 3, 2026), minutes: 4,
                         progressStart: 0.99, progressEnd: 1, audio: false).finishedBook)
    check("the month read most",
          report.bestMonth?.month == 1 && report.bestMonth?.minutes == 110,
          "\(String(describing: report.bestMonth))")
    check("the books, most time first", report.books.map(\.title) == ["Dune", "Circe", "Piranesi"],
          report.books.map { "\($0.title) \($0.minutes)" }.joined(separator: ", "))
    check("the authors, most time first",
          report.authors.map(\.name) == ["Frank Herbert", "Madeline Miller", "Susanna Clarke"],
          report.authors.map { "\($0.name) \($0.minutes)" }.joined(separator: ", "))
    check("the year before, for the comparison", report.previousMinutes == 40, "\(report.previousMinutes)")
    check("the year before is left out of the year's own", report.books.count == 3 && report.bestMonth?.minutes == 110)

    let quiet = ReadingYear.compute(sessions, year: 2026, authors: [:], calendar: calendar)
    check("a book with no author gathers under none", quiet.authors.isEmpty, "\(quiet.authors.count)")
    let empty = ReadingYear.compute([], year: 2026, calendar: calendar)
    check("a year nothing was read in answers nothing, quietly",
          empty.minutes == 0 && empty.bestMonth == nil && empty.books.isEmpty && empty.longestStreak == 0)
    check("the log's years, oldest first, ending with the year now is in",
          ReadingYear.years(sessions, now: at(3, 10, 2026), calendar: calendar) == [2025, 2026],
          ReadingYear.years(sessions, now: at(3, 10, 2026), calendar: calendar).map(String.init).joined(separator: ", "))

    section("The year's goal")
    let bookGoal = ReadingYear.Goal(kind: .books, amount: 4)
    check("a goal of books counts the books finished", bookGoal.label(report) == "1 of 4 books"
          && bookGoal.progress(report) == 0.25 && !bookGoal.done(report), bookGoal.label(report))
    let hourGoal = ReadingYear.Goal(kind: .hours, amount: 2)
    check("…one of hours counts the minutes read", hourGoal.label(report) == "2h 35m of 2h" && hourGoal.done(report),
          hourGoal.label(report))
    check("a year past its goal is all the way along, not beyond it",
          ReadingYear.Goal(kind: .books, amount: 1).progress(report) == 1
              && ReadingYear.Goal(kind: .hours, amount: 500).progress(report) < 1)
    check("a goal of nothing can't divide by nothing",
          ReadingYear.Goal(kind: .books, amount: 0).progress(report) == 1)
    check("how the goal itself reads", bookGoal.aim == "4 books" && hourGoal.aim == "2h")
}
