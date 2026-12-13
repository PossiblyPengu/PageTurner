import Foundation

// Checks for the quality-of-life logic: how long a book will take at this reader's pace, the rewind after a
// pause, and the order a library is shown in. No servers needed.

private func sitting(_ book: UUID, minutes: Double, from: Double, to: Double, audio: Bool = false) -> ReadingSession {
    ReadingSession(bookID: book, title: "T", end: Date(), minutes: minutes, progressStart: from, progressEnd: to, audio: audio)
}

@MainActor
func runQolChecks() {
    section("Time left, smart rewind, library order")
    let a = UUID(), b = UUID()
    // 30 minutes for 10% of the book = 300 minutes a book
    let own = [sitting(a, minutes: 30, from: 0, to: 0.1)]
    check("the pace is minutes over the part of the book covered", ReadingPace.minutesPerBook(own, bookID: a) == 300)
    check("with no history there is no estimate", ReadingPace.minutesPerBook([], bookID: a) == nil)
    check("audio sittings are not text reading", ReadingPace.minutesPerBook([sitting(a, minutes: 30, from: 0, to: 0.1, audio: true)]) == nil)
    check("another book's sittings do when this book has none", ReadingPace.minutesPerBook(own, bookID: b) == 300)
    check("a sitting that went nowhere (a book left open) is not a pace",
          ReadingPace.minutesPerBook([sitting(a, minutes: 300, from: 0.5, to: 0.5)]) == nil
          && ReadingPace.minutesPerBook([sitting(a, minutes: 360, from: 0.1, to: 0.12)]) == nil)
    check("time left is what remains at that pace", ReadingPace.minutesLeft(progress: 0.5, minutesPerBook: 300) == 150
          && ReadingPace.minutesLeft(progress: 0.999, minutesPerBook: 300) == nil && ReadingPace.minutesLeft(progress: .nan, minutesPerBook: 300) == nil)
    // 3 h of a 10 h recording heard: 7 h left at 1×, 5 h 36 min at 1.25×
    check("an audiobook's time left is the rest of the recording at its speed",
          ReadingPace.listeningLeft(position: 10_800, progress: 0.3, rate: 1) == 420
          && ReadingPace.listeningLeft(position: 10_800, progress: 0.3, rate: 1.25) == 336)
    check("no time left before anything is heard, near the end, or at no speed",
          ReadingPace.listeningLeft(position: nil, progress: 0.3, rate: 1) == nil
          && ReadingPace.listeningLeft(position: 0, progress: 0, rate: 1) == nil
          && ReadingPace.listeningLeft(position: 36_000, progress: 0.999, rate: 1) == nil
          && ReadingPace.listeningLeft(position: 10_800, progress: 0.3, rate: 0) == nil
          && ReadingPace.listeningLeft(position: .infinity, progress: 0.3, rate: 1) == nil)
    check("an audiobook opens at its own speed, else the last one used, else 1×; one speed for every book wins",
          ReadingPace.startingRate(own: 1.5, lastUsed: 1.25, everyBook: false) == 1.5
          && ReadingPace.startingRate(own: nil, lastUsed: 1.25, everyBook: false) == 1.25
          && ReadingPace.startingRate(own: nil, lastUsed: 0, everyBook: false) == 1
          && ReadingPace.startingRate(own: 1.5, lastUsed: 1.25, everyBook: true) == 1.25)
    // read aloud: the voice's stretches, at the speed each was said at
    var tally = VoiceTally()
    tally.spoke(seconds: 60, rate: 2, from: 0.25, to: 0.265625)
    tally.spoke(seconds: 60, rate: 1, from: 0.265625, to: 0.28125)
    check("the voice's time is kept as spoken and as it would run at 1×, with the ground it covered",
          tally.seconds == 120 && tally.secondsAt1x == 180 && tally.span == 0.03125)
    var odd = VoiceTally()
    odd.spoke(seconds: 400, rate: 1, from: 0.1, to: 0.11)
    odd.spoke(seconds: 30, rate: 0, from: 0.1, to: 0.11)
    odd.spoke(seconds: .nan, rate: 1, from: 0.1, to: 0.11)
    odd.spoke(seconds: 30, rate: 1, from: 0.5, to: 0.25)
    odd.spoke(seconds: 30, rate: 1, from: 0.1, to: 0.9)
    check("a stretch no sentence takes, or at no speed, is no speech; a jump is time spoken but no ground covered",
          odd.seconds == 60 && odd.secondsAt1x == 60 && odd.span == 0)
    let part = tally.part(of: 10, span: 0.5)
    check("the voice's part of a sitting is its minutes, those at 1×, and its ground",
          part?.minutes == 2 && part?.minutesAt1x == 3 && part?.span == 0.03125)
    let squeezed = tally.part(of: 1, span: 0.015625)
    check("…held within the sitting's own minutes and pages", squeezed?.minutes == 1 && squeezed?.minutesAt1x == 1.5
          && squeezed?.span == 0.015625)
    check("no speech is no part of it", VoiceTally().part(of: 10, span: 0.1) == nil)
    let day: TimeInterval = 86_400
    let readDay = Date(timeIntervalSince1970: 1_800_000_000)
    // read: 30 min for 10% (300 min a book); then 100 min listened at 1.25× for a quarter (500 min a book at 1×)
    let read = ReadingSession(bookID: a, title: "T", end: readDay, minutes: 30, progressStart: 0, progressEnd: 0.1, audio: false)
    let listened = ReadingSession(bookID: a, title: "T", end: readDay.addingTimeInterval(day), minutes: 100,
                                  progressStart: 0.25, progressEnd: 0.5, audio: false,
                                  voiceMinutes: 100, voiceMinutesAt1x: 125, voiceSpan: 0.25)
    check("a sitting is listened to when the voice spoke for half of it or more",
          listened.mostlyListened && !read.mostlyListened
          && !ReadingSession(bookID: a, title: "T", end: readDay, minutes: 30, progressStart: 0, progressEnd: 0.1,
                             audio: false, voiceMinutes: 10).mostlyListened)
    check("what the voice read is not the reader's pace", ReadingPace.minutesPerBook([read, listened], bookID: a) == 300
          && ReadingPace.minutesPerBook([listened], bookID: a) == nil)
    check("the voice's pace is its time at 1× over the ground it covered",
          ReadingPace.voiceMinutesPerBook([read, listened], bookID: a) == 500
          && ReadingPace.voiceMinutesPerBook([read], bookID: a) == nil)
    check("a book last listened to is timed at the voice's pace and the speed set now",
          ReadingPace.bookMinutesLeft([read, listened], bookID: a, progress: 0.5, voiceRate: 2) == 125
          && ReadingPace.bookMinutesLeft([read, listened], bookID: a, progress: 0.5, voiceRate: 1) == 250)
    let readAgain = ReadingSession(bookID: a, title: "T", end: readDay.addingTimeInterval(2 * day), minutes: 30,
                                   progressStart: 0.5, progressEnd: 0.6, audio: false)
    check("a book last read is timed at the reader's own pace",
          ReadingPace.bookMinutesLeft([read, listened, readAgain], bookID: a, progress: 0.5, voiceRate: 2) == 150)
    check("a book listened to before the voice can be judged falls back on the reader's pace",
          ReadingPace.bookMinutesLeft([read, ReadingSession(bookID: a, title: "T", end: readDay.addingTimeInterval(day),
                                                            minutes: 10, progressStart: 0.1, progressEnd: 0.11,
                                                            audio: false, voiceMinutes: 10, voiceMinutesAt1x: 10,
                                                            voiceSpan: 0.01)],
                                      bookID: a, progress: 0.5, voiceRate: 2) == 150)
    check("read aloud's estimate follows a change of speed: twice as fast, half as long",
          NarrationProgress.rescaled(3600, from: 1, to: 2) == 1800 && NarrationProgress.rescaled(3600, from: 2, to: 1.5) == 4800
          && NarrationProgress.rescaled(nil, from: 1, to: 2) == nil && NarrationProgress.rescaled(3600, from: 0, to: 2) == 3600)
    check("it reads as people say it", ReadingPace.label(minutesLeft: 72) == "~1 h 12 min left" && ReadingPace.label(minutesLeft: 120) == "~2 h left"
          && ReadingPace.label(minutesLeft: 8.4) == "~8 min left" && ReadingPace.label(minutesLeft: 0.2) == "under a minute left")

    check("no rewind after a short pause, a little after longer ones, more after a long one",
          AudioChapters.smartRewind(pausedFor: 4) == 0 && AudioChapters.smartRewind(pausedFor: 30) == 2
          && AudioChapters.smartRewind(pausedFor: 300) == 5 && AudioChapters.smartRewind(pausedFor: 1800) == 10
          && AudioChapters.smartRewind(pausedFor: 86_400) == 20 && AudioChapters.smartRewind(pausedFor: .nan) == 0)

    func book(_ title: String, _ author: String) -> Book {
        Book(id: UUID(), title: title, author: author, fileName: "x.epub", fileNames: ["x.epub"], addedAt: Date())
    }
    check("articles do not decide where a title files",
          book("The Hobbit", "").sortTitle == "Hobbit" && book("A Tale of Two Cities", "").sortTitle == "Tale of Two Cities"
          && book("An Idiot Abroad", "").sortTitle == "Idiot Abroad" && book("The", "").sortTitle == "The"
          && book("Theory of Everything", "").sortTitle == "Theory of Everything" && book("Anathem", "").sortTitle == "Anathem")
    check("authors file by last name",
          book("T", "Frank Herbert").sortAuthor == "Herbert, Frank" && book("T", "Herbert, Frank").sortAuthor == "Herbert, Frank"
          && book("T", "Ursula K. Le Guin").sortAuthor == "Le Guin, Ursula K." && book("T", "Vincent van Gogh").sortAuthor == "van Gogh, Vincent"
          && book("T", "Plato").sortAuthor == "Plato"
          && book("T", "Neil Gaiman & Terry Pratchett").sortAuthor == "Gaiman, Neil" && book("T", "").sortAuthor == ""
          && book("T", "Martin Luther King Jr.").sortAuthor == "King, Martin Luther"
          && book("T", "Frank Herbert, Brian Herbert").sortAuthor == "Herbert, Frank")
}
