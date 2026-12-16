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

    // the same file from two calls: one import, and the book that comes in is both calls' to report. Imported twice it
    // would land on the store's duplicate guard, which the reader sees as a failure for a book that arrived fine.
    var twice = ImportQueue()
    let early = twice.enqueue([a])
    let late = twice.enqueue([a])
    let shared = twice.drain()
    check("a file delivered twice is imported once, owned by both calls",
          shared.urls == [a] && shared.owners == [a: [early, late]], "\(shared)")

    // a repeat after other files keeps the place it first came in
    var merged = ImportQueue()
    let firstCall = merged.enqueue([a, b])
    let secondCall = merged.enqueue([b, c, a])
    let mixed = merged.drain()
    check("a repeat keeps its first place among the batch's files,",
          mixed.urls == [a, b, c], "\(mixed.urls)")
    check("and belongs to every call that gave it,",
          mixed.owners == [a: [firstCall, secondCall], b: [firstCall, secondCall], c: [secondCall]]
              && mixed.tickets == [firstCall, secondCall],
          "\(mixed.owners)")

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

    // every interleaving of the two: a ticket is answered once, by the first drain after it was made, and each batch
    // imports each file once, in the order it first came, however often it was given — while a file given again in a
    // later batch is imported again (that is the store's duplicate guard's business, not the queue's)
    var random = ImportQueue()
    var madeAt: [Int: Int] = [:]
    var answeredAt: [Int: Int] = [:]
    var answers = 0
    var drains = 0
    var deliveries = 0
    var imports = 0
    var given: [URL] = []
    var expectedBatch: [URL] = []
    var batchOwners: [URL: [Int]] = [:]
    var filesMatch = true
    var ownersMatch = true
    var mismatch = ""
    var generator = SystemRandomNumberGenerator()
    func take() {
        drains += 1
        let batch = random.drain()
        imports += batch.urls.count
        if batch.urls != expectedBatch {
            filesMatch = false
            if mismatch == "" {
                mismatch = "took \(batch.urls.map(\.lastPathComponent)) expected \(expectedBatch.map(\.lastPathComponent))"
            }
        }
        if batch.owners != batchOwners { ownersMatch = false }
        expectedBatch = []
        batchOwners = [:]
        for ticket in batch.tickets {
            answers += 1
            answeredAt[ticket] = drains
        }
    }
    for _ in 0 ..< 500 {
        if Bool.random(using: &generator) {
            var urls: [URL] = []
            for _ in 0 ..< Int.random(in: 0 ... 3, using: &generator) {
                // half the deliveries are a file already given, as a re-delivered or twice-picked file is
                let repeatOne = !given.isEmpty && Bool.random(using: &generator)
                let url = repeatOne
                    ? given.randomElement(using: &generator)!
                    : URL(fileURLWithPath: "/tmp/\(UUID().uuidString).epub")
                urls.append(url)
                given.append(url)
                deliveries += 1
            }
            let ticket = random.enqueue(urls)
            madeAt[ticket] = drains
            // first place across the whole batch, and the call's own once, however often this call gave the file
            for url in urls {
                if batchOwners[url] == nil { expectedBatch.append(url) }
                if batchOwners[url]?.contains(ticket) != true { batchOwners[url, default: []].append(ticket) }
            }
        } else {
            take()
        }
    }
    // whatever is still held goes with a last drain, as the store's next batch would take it
    take()
    check("every ticket is answered exactly once, out of the whole run",
          answers == madeAt.count && Set(answeredAt.keys) == Set(madeAt.keys),
          "\(answers) answers for \(madeAt.count) tickets")
    check("always by the very next drain",
          madeAt.allSatisfy { answeredAt[$0.key] == $0.value + 1 },
          "\(madeAt.count) tickets")
    check("a batch imports each file once, in the order it first came", filesMatch && imports < deliveries,
          "\(imports) imports for \(deliveries) deliveries; \(mismatch)")
    check("and each is every call's in that batch that gave it", ownersMatch, "\(imports) imports")

    section("What a picked folder expands to")

    let inside = URL(fileURLWithPath: "/tmp/Inbox/a.epub")
    let other = URL(fileURLWithPath: "/tmp/Inbox/b.epub")

    // the picker hands over the folder and a file inside it, and the folder expands to that file
    let folderFirst = ImportFold.fold([(inside, [1]), (other, [1]), (inside, [2])])
    check("a file inside a picked folder that was picked itself is one file, owned by both calls",
          folderFirst.map(\.url) == [inside, other] && folderFirst[0].tickets == [1, 2]
              && folderFirst[1].tickets == [1], "\(folderFirst)")
    check("and keeps the place it first came in, not the place it was picked",
          ImportFold.fold([(inside, [2]), (inside, [1])]).map(\.url) == [inside])
    check("the file picked first keeps the tickets in the order the calls came",
          ImportFold.fold([(inside, [2]), (inside, [1])])[0].tickets == [2, 1])

    // a file no call brought (a folder handed to `importFiles` directly) must not repeat on every delivery
    let nobody = ImportFold.fold([(inside, []), (other, []), (inside, [])])
    check("a file with no call behind it is still one entry",
          nobody.map(\.url) == [inside, other] && nobody[0].tickets == [], "\(nobody)")

    let sameAction = ImportFold.fold([(inside, [3]), (inside, [3])])
    check("the same call's file twice is one entry with its ticket once",
          sameAction.map(\.url) == [inside] && sameAction[0].tickets == [3], "\(sameAction)")

    check("files that differ are left as they came",
          ImportFold.fold([(other, [1]), (inside, [2])]).map(\.url) == [other, inside])

    section("What a batch a moment ago brought in")

    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let book = UUID()
    var memo = ImportMemo(window: 120, claimWindow: 900)
    let firstAsk = memo.divide([a, b], at: start)
    check("nothing is known to start with",
          firstAsk.fresh == [a, b] && firstAsk.known.isEmpty && firstAsk.busy.isEmpty)
    check("a file being imported is nobody's answer yet", memo.recall(a, at: start) == nil)

    memo.remember(a, made: book, at: start)
    memo.release(b)
    check("a file a batch just brought is answered with its book",
          memo.recall(a, at: start.addingTimeInterval(30)) == book)
    let afterIt = memo.divide([a, b], at: start.addingTimeInterval(31))
    check("and is not brought in a second time",
          afterIt.fresh == [b] && afterIt.known.count == 1 && afterIt.known[0].url == a
              && afterIt.known[0].book == book, "\(afterIt)")

    check("a file picked long enough after is a genuine re-add",
          memo.recall(a, at: start.addingTimeInterval(120)) == nil)
    check("and its next batch imports it again",
          memo.divide([a], at: start.addingTimeInterval(121)).fresh == [a])

    // the case it is for: a folder picked, and a file inside it picked a moment later
    var folderMemo = ImportMemo(window: 120, claimWindow: 900)
    let inFolder = ImportFold.fold([(inside, [1]), (other, [1])])
    check("the folder's files are all imported",
          folderMemo.divide(inFolder.map(\.url), at: start).fresh == [inside, other])
    let madeInside = UUID()
    folderMemo.remember(inside, made: madeInside, at: start.addingTimeInterval(2))
    folderMemo.release(other)
    let again = folderMemo.divide([inside], at: start.addingTimeInterval(3))
    check("the file picked a moment later is that book, not a second import",
          again.fresh.isEmpty && again.known.map(\.book) == [madeInside], "\(again)")

    memo.remember(a, made: UUID(), at: start.addingTimeInterval(100))
    let latest = UUID()
    memo.remember(a, made: latest, at: start.addingTimeInterval(140))
    check("the latest book for a file is the one answered",
          memo.recall(a, at: start.addingTimeInterval(141)) == latest)

    // the claim is taken when the import starts, not when it lands: that is what keeps two batches apart
    var claims = ImportMemo(window: 120, claimWindow: 900)
    let claimed = claims.divide([a], at: start)
    let whileCopying = claims.divide([a], at: start.addingTimeInterval(20))
    check("a file being imported belongs to the batch importing it",
          claimed.fresh == [a] && whileCopying.fresh.isEmpty && whileCopying.busy == [a]
              && whileCopying.known.isEmpty, "\(whileCopying)")
    let stillCopying = claims.divide([a], at: start.addingTimeInterval(600))
    check("however long its copy takes", stillCopying.busy == [a] && stillCopying.fresh.isEmpty)
    let forgotten = claims.divide([a], at: start.addingTimeInterval(901))
    check("a claim that never landed is forgotten", forgotten.fresh == [a] && forgotten.busy.isEmpty)

    var failed = ImportMemo()
    _ = failed.divide([a], at: start)
    failed.release(a)
    check("a file whose import failed can be picked again at once",
          failed.divide([a], at: start.addingTimeInterval(1)).fresh == [a])

    var landed = ImportMemo()
    _ = landed.divide([a], at: start)
    landed.remember(a, made: book, at: start.addingTimeInterval(5))
    check("a book that landed answers its file",
          landed.divide([a], at: start.addingTimeInterval(90)).known.map(\.book) == [book])
    check("until its window is over", landed.divide([a], at: start.addingTimeInterval(200)).fresh == [a])

    // the picker's copies and "Open in"'s land in one folder under the file's own name, and go once their book is in:
    // two different books called download.epub come in at one path, a minute apart
    var copies = ImportMemo()
    let copied = URL(fileURLWithPath: "/tmp/io.github.possiblypengu.pageturner-Inbox/download.epub")
    _ = copies.divide([copied], at: start, stamp: { _ in "1000@5" })
    copies.remember(copied, made: book, at: start.addingTimeInterval(2))
    let sameAgain = copies.divide([copied], at: start.addingTimeInterval(30), stamp: { _ in "1000@5" })
    check("the same file at that path a moment later is answered with its book",
          sameAgain.known.map(\.book) == [book] && sameAgain.fresh.isEmpty, "\(sameAgain)")
    let anotherBook = copies.divide([copied], at: start.addingTimeInterval(60), stamp: { _ in "2400@9" })
    check("another book come in at the same path is imported, not answered with the first",
          anotherBook.fresh == [copied] && anotherBook.known.isEmpty && anotherBook.busy.isEmpty, "\(anotherBook)")
    let newBook = UUID()
    copies.remember(copied, made: newBook, at: start.addingTimeInterval(62))
    check("and is then the book that path answers",
          copies.divide([copied], at: start.addingTimeInterval(70), stamp: { _ in "2400@9" }).known.map(\.book) == [newBook])

    // the stamp itself, on real files: a file rewritten with other bytes is another stamp
    let stampDir = FileManager.default.temporaryDirectory.appendingPathComponent("memo-stamp-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: stampDir, withIntermediateDirectories: true)
    let stamped = stampDir.appendingPathComponent("download.epub")
    try? Data(repeating: 1, count: 1000).write(to: stamped)
    let firstStamp = ImportMemo.stamp(of: stamped)
    try? Data(repeating: 2, count: 2400).write(to: stamped)
    let secondStamp = ImportMemo.stamp(of: stamped)
    check("a file's stamp is its size and when it was written",
          firstStamp != nil && secondStamp != nil && firstStamp != secondStamp,
          "\(firstStamp ?? "nil") / \(secondStamp ?? "nil")")
    check("a file that is not there has none", ImportMemo.stamp(of: stampDir.appendingPathComponent("gone.epub")) == nil)
    try? FileManager.default.removeItem(at: stampDir)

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
