import Foundation

/// What the audiobook queue's line looks like — the rules `AudioQueue` runs on the phone, checked here.
func runAudioQueueChecks() {
    section("Audiobook queue")

    let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    let all: Set<UUID> = [a, b, c, d]

    check("a book added to play next goes to the front of the line",
          AudioQueueOrder.adding(d, to: [a, b, c], next: true) == [d, a, b, c])
    check("a book added to the queue goes to the end",
          AudioQueueOrder.adding(d, to: [a, b, c], next: false) == [a, b, c, d])
    check("a book already queued moves rather than appearing twice", {
        let moved = AudioQueueOrder.adding(b, to: [a, b, c], next: true)
        return moved == [b, a, c] && moved.filter { $0 == b }.count == 1
    }(), "\(AudioQueueOrder.adding(b, to: [a, b, c], next: true))")
    check("a book already queued moves to the end too",
          AudioQueueOrder.adding(a, to: [a, b, c], next: false) == [b, c, a])
    check("a book put in an empty line is alone",
          AudioQueueOrder.adding(a, to: [], next: true) == [a] && AudioQueueOrder.adding(a, to: [], next: false) == [a])

    check("a series is queued after what is waiting, in its reading order",
          AudioQueueOrder.addingSeries([b, c, d], to: [a]) == [a, b, c, d])
    check("a queued book in the series moves into its place rather than appearing twice",
          AudioQueueOrder.addingSeries([c, d], to: [c, a, b]) == [a, b, c, d],
          "\(AudioQueueOrder.addingSeries([c, d], to: [c, a, b]))")
    check("the book on stage is not put behind itself",
          AudioQueueOrder.addingSeries([a, b], to: [c], playing: a) == [c, b])
    check("a series queued twice is in the line once",
          AudioQueueOrder.addingSeries([a, b], to: AudioQueueOrder.addingSeries([a, b], to: [])) == [a, b])
    check("a series with nothing to queue leaves the line as it was",
          AudioQueueOrder.addingSeries([], to: [a, b], playing: b) == [a, b])

    check("a book deleted or set aside leaves the rest in order",
          AudioQueueOrder.kept([a, b, c], available: [a, c, d]) == [a, c])
    check("a book gone from the library is not next — the one after it is",
          AudioQueueOrder.isNext(c, items: [a, b, c], available: [c, d], playing: nil)
              && !AudioQueueOrder.isNext(a, items: [a, b, c], available: [c, d], playing: nil))
    check("the book playing now is never the next one",
          !AudioQueueOrder.isNext(a, items: [a, b], available: all, playing: a)
              && AudioQueueOrder.isNext(b, items: [a, b], available: all, playing: a))
    check("an empty line has no next book",
          !AudioQueueOrder.isNext(a, items: [], available: all, playing: nil))

    check("what is next is said by its title, then how many wait behind it",
          AudioQueueOrder.summary(items: [a], titles: [a: "Dune"]) == "Up next · Dune · 1 waiting"
              && AudioQueueOrder.summary(items: [a, b, c], titles: [a: "Dune"]) == "Up next · Dune · 3 waiting",
          AudioQueueOrder.summary(items: [a, b, c], titles: [a: "Dune"]) ?? "nil")
    check("a line of books not in the library says how many wait",
          AudioQueueOrder.summary(items: [a, b], titles: [:]) == "2 audiobooks waiting")
    check("an empty line says nothing",
          AudioQueueOrder.summary(items: [], titles: [a: "Dune"]) == nil)
}
