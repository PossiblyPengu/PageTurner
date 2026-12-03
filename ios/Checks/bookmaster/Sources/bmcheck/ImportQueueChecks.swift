import Foundation

/// The batching behind `LibraryStore.importFiles` (`ImportQueue`): a call's ticket is answered by exactly one drain —
/// the first after it was made — so a call whose 800 ms wait a later call took over is let go when the batch carrying
/// its files is done, never before it and never not at all. That guarantee is the whole point of the ticket; the store
/// used to match waiting calls on their URL, which a re-delivered or folder-expanded file could miss for good.
///
/// The same ticket says which call a book belongs to (`ImportLedger`), so two adds running at once no longer pass each
/// other's book back or lose their own in a shared array.
func runImportQueueChecks() {
    section("The import queue")

    let a = URL(fileURLWithPath: "/tmp/a.epub")
    let b = URL(fileURLWithPath: "/tmp/b.epub")
    let c = URL(fileURLWithPath: "/tmp/c.epub")

    var queue = ImportQueue()
    check("nothing is held to start with", !queue.isHolding)
    check("a drain of nothing answers nobody",
          queue.drain() == ImportQueue.Batch(urls: [], tickets: [], owners: [:]))

    let first = queue.enqueue([a])
    let second = queue.enqueue([b, c])
    check("every call gets its own ticket", first != second)
    let batch = queue.drain()
    check("a drain takes every call's files, in the order they came",
          batch.urls == [a, b, c] && batch.tickets == [first, second], "\(batch)")
    check("and says which call brought each file",
          batch.owners == [a: [first], b: [second], c: [second]], "\(batch.owners)")
    check("and leaves nothing held", !queue.isHolding)
    check("the drain after it takes nothing and answers nobody",
          queue.drain() == ImportQueue.Batch(urls: [], tickets: [], owners: [:]))

    // the same file from two calls: the queue does not fold it (the store's duplicate guard refuses the second copy),
    // but the book that does come in is both calls' to report
    var twice = ImportQueue()
    let early = twice.enqueue([a])
    let late = twice.enqueue([a])
    let shared = twice.drain()
    check("a file delivered twice is both calls', and imported as each call gave it",
          shared.urls == [a, a] && shared.owners[a] == [early, late], "\(shared)")

    // the takeover: one call holds a file, a later one takes the wait over and its batch carries it
    var taken = ImportQueue()
    let waiting = taken.enqueue([a])
    let running = taken.drain()
    check("a call whose wait was taken over is answered by the batch that took its file",
          running.tickets == [waiting] && running.urls == [a])
    // and one arriving while that batch is still importing waits for the next
    let arrived = taken.enqueue([b])
    check("a call arriving while a batch runs is held for the next one", taken.isHolding && arrived != waiting)
    let following = taken.drain()
    check("which answers it, not the one that was running",
          following.tickets == [arrived] && following.urls == [b], "\(following)")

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

    section("What an import call brought")

    let one = UUID()
    let two = UUID()
    var ledger = ImportLedger()
    check("a call's book is its own", ledger.take(7).isEmpty)

    ledger.record(one, for: [1])
    ledger.record(two, for: [2])
    check("two calls at once answer with their own books",
          ledger.take(1) == [one] && ledger.take(2) == [two], "1: \(ledger.take(1)), 2: \(ledger.take(2))")
    check("and a call that has had its answer gets nothing the second time",
          ledger.take(1).isEmpty && ledger.take(2).isEmpty)

    // a book made from files two calls both brought (a file delivered twice, an album of parts picked in two lots)
    // belongs to each of them
    var sharedLedger = ImportLedger()
    sharedLedger.record(one, for: [1, 2])
    sharedLedger.record(two, for: [2])
    check("a book two calls brought is answered to both",
          sharedLedger.take(1) == [one] && sharedLedger.take(2) == [one, two],
          "1: \(sharedLedger.take(1)), 2: \(sharedLedger.take(2))")

    // recorded twice (a book and its file in one batch, say) is one book for the call
    var once = ImportLedger()
    once.record(one, for: [3])
    once.record(one, for: [3])
    check("the same book is listed once for its call", once.take(3) == [one])

    // and a book of nobody's — a text version the app makes, say — goes to nobody
    var orphan = ImportLedger()
    orphan.record(one, for: [])
    check("a book no call brought is answered to no call", orphan.take(0).isEmpty && orphan.take(4).isEmpty)
}
