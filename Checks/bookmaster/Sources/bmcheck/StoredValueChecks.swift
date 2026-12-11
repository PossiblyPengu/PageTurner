import Foundation

/// What a corrupt, hand-edited or foreign library file can put into the catalogue, and what the stats show of a
/// log it wrote into: the value is stopped at the door, because `Int(_:)` on a NaN, an infinity or a number past
/// `Int.max` is a crash, and the player and the progress rings can't use them either.
func storedValueChecks() {
    section("Values out of a file")
    func decode(_ json: String) -> Book? {
        try? JSONDecoder().decode([Book].self, from: Data(json.utf8)).first
    }
    let hostile = """
    [{"id":"\(UUID().uuidString)","title":"T","author":"A","fileName":"x.epub","addedAt":1760000000,
      "progression":1e300,"audioPosition":-4,"seriesIndex":1e308,"bmRemotePercent":-7,"audioRate":0}]
    """
    if let book = decode(hostile) {
        check("a place past the end of the book is dropped", book.progression == nil, "\(String(describing: book.progression))")
        check("a negative audio position is dropped", book.audioPosition == nil, "\(String(describing: book.audioPosition))")
        check("a series number that is not one is dropped", book.seriesIndex == nil, "\(String(describing: book.seriesIndex))")
        check("a percent off the scale is dropped", book.bmRemotePercent == nil, "\(String(describing: book.bmRemotePercent))")
        check("a speed of zero is dropped", book.audioRate == nil, "\(String(describing: book.audioRate))")
    } else { check("a record with wild numbers still decodes", false) }

    let real = """
    [{"id":"\(UUID().uuidString)","title":"T","author":"A","fileName":"x.epub","addedAt":1760000000,
      "progression":0.4,"audioPosition":12.5,"seriesIndex":2,"bmRemotePercent":42,"audioRate":1.5}]
    """
    if let book = decode(real) {
        check("a real place, position, series number, percent and speed are kept",
              book.progression == 0.4 && book.audioPosition == 12.5 && book.seriesIndex == 2
                  && book.bmRemotePercent == 42 && book.audioRate == 1.5,
              "\(String(describing: book.progression)) \(String(describing: book.audioPosition))")
    } else { check("a normal record decodes", false) }

    let edges = """
    [{"id":"\(UUID().uuidString)","title":"T","author":"A","fileName":"x.epub","addedAt":1760000000,
      "progression":1,"audioPosition":0}]
    """
    if let book = decode(edges) {
        check("a finished book keeps its 1, and a book at the start its 0",
              book.progression == 1 && book.audioPosition == 0,
              "\(String(describing: book.progression)) \(String(describing: book.audioPosition))")
    }
    let text = """
    [{"id":"\(UUID().uuidString)","title":"T","author":"A","fileName":"x.epub","addedAt":1760000000,"progression":"0.4"}]
    """
    check("a place written as text is no place at all", decode(text)?.progression == nil)

    // a rounding at the last page must not turn a finished book into an unread one
    let rounded = """
    [{"id":"\(UUID().uuidString)","title":"T","author":"A","fileName":"x.epub","addedAt":1760000000,"progression":1.0000001}]
    """
    check("a place a hair past the end is the end", decode(rounded)?.progression == 1, "\(String(describing: decode(rounded)?.progression))")

    section("Durations")
    check("minutes", ReadingStats.duration(minutes: 42) == "42m", ReadingStats.duration(minutes: 42))
    check("an hour and five minutes", ReadingStats.duration(minutes: 65) == "1h 05m", ReadingStats.duration(minutes: 65))
    check("under a minute is none", ReadingStats.duration(minutes: 0.4) == "0m")
    check("nothing, and less than nothing", ReadingStats.duration(minutes: 0) == "0m" && ReadingStats.duration(minutes: -5) == "0m")
    check("59.6 minutes rounds to the hour, never 1h 60m", ReadingStats.duration(minutes: 59.6) == "1h 00m", ReadingStats.duration(minutes: 59.6))
    check("119.7 minutes is 2h 00m", ReadingStats.duration(minutes: 119.7) == "2h 00m", ReadingStats.duration(minutes: 119.7))
    // the ones that used to trap: Int() of a NaN, an infinity or a number past Int.max
    check("a NaN is none", ReadingStats.duration(minutes: .nan) == "0m")
    check("an infinity is none", ReadingStats.duration(minutes: .infinity) == "0m" && ReadingStats.duration(minutes: -.infinity) == "0m")
    check("a number past Int.max is held at its ceiling", ReadingStats.duration(minutes: 1e300) == "16666h 39m", ReadingStats.duration(minutes: 1e300))
    check("…and so is the largest one there is",
          ReadingStats.duration(minutes: .greatestFiniteMagnitude) == "16666h 39m", ReadingStats.duration(minutes: .greatestFiniteMagnitude))

    section("Playback clock")
    check("a playhead", PlaybackClock.text(247) == "4:07", PlaybackClock.text(247))
    check("a playhead under a minute pads the seconds", PlaybackClock.text(5) == "0:05", PlaybackClock.text(5))
    check("past an hour", PlaybackClock.text(3725) == "1:02:05", PlaybackClock.text(3725))
    check("fractions of a second are dropped", PlaybackClock.text(59.9) == "0:59", PlaybackClock.text(59.9))
    check("nothing is 0:00", PlaybackClock.text(0) == "0:00")
    check("a scrubber a hair below zero is 0:00, not 0:-01", PlaybackClock.text(-0.4) == "0:00", PlaybackClock.text(-0.4))
    // what an item that hasn't loaded, or a mark from a hand-edited file, hands over
    check("a NaN is 0:00", PlaybackClock.text(.nan) == "0:00")
    check("an infinity is 0:00", PlaybackClock.text(.infinity) == "0:00" && PlaybackClock.text(-.infinity) == "0:00")
    check("a number past Int.max is held at its ceiling", PlaybackClock.text(1e300) == "99999:59:59", PlaybackClock.text(1e300))

    section("Which copy of a book to keep")
    func book(_ title: String, progress: Double?, added: TimeInterval = 0, marks: Int = 0) -> Book {
        var book = Book(id: UUID(), title: title, author: "A", fileName: "\(UUID().uuidString).epub",
                        fileNames: [], addedAt: Date(timeIntervalSince1970: 1_700_000_000 + added))
        book.progression = progress
        book.highlights = (0 ..< marks).map {
            Highlight(id: UUID(), locatorJSON: "{}", text: "t\($0)", createdAt: Date(), progression: nil)
        }
        return book
    }
    let readable: (Book) -> Bool = { _ in false }
    let gone: (Book) -> Bool = { _ in true }
    let older = book("Dune", progress: 0.8, added: 0, marks: 4)
    let newer = book("Dune", progress: 0.2, added: 100)
    check("the copy furthest along is the one kept", DuplicateRule.keepFirst(older, newer, fileless: readable))
    check("…and it is kept whichever side it comes from", !DuplicateRule.keepFirst(newer, older, fileless: readable))
    // merging deletes the other copies' files, so a copy whose file has gone can never be the one kept
    check("a copy with no file loses to one that can be opened, however far along it is",
          !DuplicateRule.keepFirst(older, newer) { $0.id == older.id })
    check("…and wins when the other one is the one with no file",
          DuplicateRule.keepFirst(older, newer) { $0.id == newer.id })
    let marked = book("Dune", progress: 0.5, added: 0, marks: 9)
    let plain = book("Dune", progress: 0.5, added: 0, marks: 1)
    check("at the same place, the more marked-up copy is kept", DuplicateRule.keepFirst(marked, plain, fileless: readable))
    let first = book("Dune", progress: 0.5, added: 0)
    let second = book("Dune", progress: 0.5, added: 1_000)
    check("and with nothing to choose, the one added first", DuplicateRule.keepFirst(first, second, fileless: readable))
    check("two copies with no file still order themselves", DuplicateRule.keepFirst(older, newer, fileless: gone))

    section("Narration progress")
    check("nothing said yet is the start", NarrationProgress.fraction(nil) == 0 && NarrationProgress.percent(nil) == "0%")
    check("a place is its own", NarrationProgress.fraction(0.384) == 0.384 && NarrationProgress.percent(0.384) == "38%")
    check("a place past the end is the end", NarrationProgress.fraction(3) == 1 && NarrationProgress.percent(3) == "100%")
    check("a place below the start is the start", NarrationProgress.fraction(-2) == 0)
    check("a NaN is the start", NarrationProgress.fraction(.nan) == 0 && NarrationProgress.percent(.nan) == "0%")
    check("an infinity is the start too — a wild place is no place", NarrationProgress.fraction(.infinity) == 0)
    check("the line without an estimate is the percent", NarrationProgress.line(progression: 0.38, secondsLeft: nil) == "38%")
    check("…and with one, the time left too", NarrationProgress.line(progression: 0.38, secondsLeft: 15_600) == "38% · ~4 h 20 min left",
          NarrationProgress.line(progression: 0.38, secondsLeft: 15_600))
    check("minutes, not hours, are said in minutes", NarrationProgress.line(progression: 0.9, secondsLeft: 420) == "90% · ~7 min left",
          NarrationProgress.line(progression: 0.9, secondsLeft: 420))
    // an estimate under a minute says nothing the percent doesn't, and a broken one says nothing at all
    check("under a minute is left off", NarrationProgress.line(progression: 0.99, secondsLeft: 30) == "99%")
    check("a NaN estimate is left off", NarrationProgress.line(progression: 0.5, secondsLeft: .nan) == "50%")
    check("a negative estimate is left off", NarrationProgress.line(progression: 0.5, secondsLeft: -60) == "50%")
}
