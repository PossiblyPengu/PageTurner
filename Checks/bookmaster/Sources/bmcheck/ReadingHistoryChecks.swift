import Foundation

/// Book Info's **Your history** (`ReadingHistory`): one book's sittings newest first, each with its day, how long it
/// lasted, whether it was a listen and where it stopped, and the first and last time the book was read here — and a book
/// never opened here, which has none.
func readingHistoryChecks() {
    section("A book's history")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!

    func at(_ month: Int, _ day: Int, _ year: Int, _ hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    let dune = UUID()
    let piranesi = UUID()
    func session(_ id: UUID, _ title: String, on date: Date, minutes: Double, audio: Bool = false,
                 from start: Double = 0, to end: Double = 0.1) -> ReadingSession {
        ReadingSession(bookID: id, title: title, end: date, minutes: minutes,
                       progressStart: start, progressEnd: end, audio: audio)
    }

    let sessions = [
        session(dune, "Dune", on: at(3, 2, 2026, 20), minutes: 25, from: 0, to: 0.12),
        session(dune, "Dune", on: at(3, 5, 2026, 8), minutes: 40, audio: true, from: 0.12, to: 0.34),
        session(piranesi, "Piranesi", on: at(3, 4, 2026), minutes: 30),
        // a sitting that ends later on the same day as another, so the order inside a day is the time
        session(dune, "Dune", on: at(3, 5, 2026, 21), minutes: 15, from: 0.34, to: 0.4),
        // a tap, not reading
        session(dune, "Dune", on: at(3, 1, 2026), minutes: 0.0),
    ]
    let history = ReadingHistory.of(sessions, bookID: dune, calendar: calendar)

    check("only this book's sittings are here", history.sittings.count == 3,
          "\(history.sittings.count) sittings")
    check("newest first, the day's own newest first too",
          history.sittings.map(\.minutes) == [15, 40, 25],
          history.sittings.map { "\($0.minutes)" }.joined(separator: ", "))
    check("how long the book has taken, and the part of it listened to",
          history.minutesTotal == 80 && history.listenMinutes == 40,
          "\(history.minutesTotal) / \(history.listenMinutes)")
    check("the days it was read on, each counted once — two sittings on one day are one day",
          history.days == 2, "\(history.days) days")
    check("first and last read here, the ends of the list",
          history.first == at(3, 2, 2026, 20) && history.last == at(3, 5, 2026, 21),
          "\(String(describing: history.first)) → \(String(describing: history.last))")
    check("whether a sitting was a listen is kept with it",
          history.sittings[1].audio && !history.sittings[0].audio)
    check("where it stopped, as a percentage of the book",
          history.sittings.map(\.stoppedText) == ["40% in", "34% in", "12% in"],
          history.sittings.map(\.stoppedText).joined(separator: ", "))

    // numbers a restored log can carry: a stopped-at beyond the book, and one that cannot be read at all
    let odd = [
        session(dune, "Dune", on: at(4, 1, 2026), minutes: 10, to: 3.5),
        ReadingSession(bookID: dune, title: "Dune", end: at(4, 2, 2026), minutes: 10,
                       progressStart: 0, progressEnd: .nan, audio: false),
    ]
    let oddHistory = ReadingHistory.of(odd, bookID: dune, calendar: calendar)
    check("a stopped-at past the end of the book is the end of it", oddHistory.sittings[1].stoppedText == "100% in",
          oddHistory.sittings[1].stoppedText)
    check("…and one that cannot be read goes unsaid, the sitting still kept",
          oddHistory.sittings[0].stoppedText.isEmpty && oddHistory.sittings.count == 2,
          "\(oddHistory.sittings.count) sittings, \(oddHistory.sittings[0].stoppedText.isEmpty ? "no place" : "a place")")

    check("a book never opened here has no history", ReadingHistory.of(sessions, bookID: UUID()).isEmpty)
    check("a log with nothing in it answers nothing", ReadingHistory.of([], bookID: dune).isEmpty)
}
