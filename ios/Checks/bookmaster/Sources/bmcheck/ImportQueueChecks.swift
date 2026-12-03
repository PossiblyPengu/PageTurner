import Foundation

/// The batching behind `LibraryStore.importFiles` (`ImportQueue`): a call's ticket is answered by exactly one drain —
/// the first after it was made — so a call whose 800 ms wait a later call took over is let go when the batch carrying
/// its files is done, never before it and never not at all. That guarantee is the whole point of the ticket; the store
/// used to match waiting calls on their URL, which a re-delivered or folder-expanded file could miss for good.
func runImportQueueChecks() {
    section("The import queue")

    let a = URL(fileURLWithPath: "/tmp/a.epub")
    let b = URL(fileURLWithPath: "/tmp/b.epub")
    let c = URL(fileURLWithPath: "/tmp/c.epub")

    var queue = ImportQueue()
    check("nothing is held to start with", !queue.isHolding)
    check("a drain of nothing answers nobody",
          queue.drain() == ImportQueue.Batch(urls: [], tickets: []))

    let first = queue.enqueue([a])
    let second = queue.enqueue([b, c])
    check("every call gets its own ticket", first != second)
    let batch = queue.drain()
    check("a drain takes every call's files, in the order they came",
          batch.urls == [a, b, c] && batch.tickets == [first, second], "\(batch)")
    check("and leaves nothing held", !queue.isHolding)
    check("the drain after it takes nothing and answers nobody",
          queue.drain() == ImportQueue.Batch(urls: [], tickets: []))

    // the takeover: one call holds a file, a later one takes the wait over and its batch carries it
    var taken = ImportQueue()
    let early = taken.enqueue([a])
    let running = taken.drain()
    check("a call whose wait was taken over is answered by the batch that took its file",
          running.tickets == [early] && running.urls == [a])
    // and one arriving while that batch is still importing waits for the next
    let late = taken.enqueue([b])
    check("a call arriving while a batch runs is held for the next one", taken.isHolding && late != early)
    let following = taken.drain()
    check("which answers it, not the one that was running",
          following.tickets == [late] && following.urls == [b], "\(following)")

    // a call with no files: the store returns before waiting on it, but the ticket must still be harmless
    var empty = ImportQueue()
    let none = empty.enqueue([])
    check("a call with no files holds no batch", !empty.isHolding)
    let answered = empty.drain()
    check("the next drain takes its ticket with nothing to import",
          answered.isEmpty && answered.tickets == [none], "\(answered)")

    // every interleaving of the two: a ticket is answered once, by the first drain after it was made, and no file is
    // lost or moved
    var random = ImportQueue()
    var madeAt: [Int: Int] = [:]
    var answeredAt: [Int: Int] = [:]
    var answers = 0
    var drains = 0
    var sent: [URL] = []
    var got: [URL] = []
    var generator = SystemRandomNumberGenerator()
    for _ in 0 ..< 500 {
        if Bool.random(using: &generator) {
            let count = Int.random(in: 0 ... 3, using: &generator)
            let urls = (0 ..< count).map { _ in URL(fileURLWithPath: "/tmp/\(UUID().uuidString).epub") }
            madeAt[random.enqueue(urls)] = drains
            sent.append(contentsOf: urls)
        } else {
            drains += 1
            let batch = random.drain()
            got.append(contentsOf: batch.urls)
            for ticket in batch.tickets {
                answers += 1
                answeredAt[ticket] = drains
            }
        }
    }
    // whatever is still held goes with a last drain, as the store's next batch would take it
    drains += 1
    let last = random.drain()
    got.append(contentsOf: last.urls)
    for ticket in last.tickets {
        answers += 1
        answeredAt[ticket] = drains
    }
    check("every ticket is answered exactly once, out of the whole run",
          answers == madeAt.count && Set(answeredAt.keys) == Set(madeAt.keys),
          "\(answers) answers for \(madeAt.count) tickets")
    check("always by the very next drain",
          madeAt.allSatisfy { answeredAt[$0.key] == $0.value + 1 },
          "\(madeAt.count) tickets")
    check("and every file goes in one batch, in the order it was given", got == sent,
          "\(got.count) of \(sent.count) files")
}
