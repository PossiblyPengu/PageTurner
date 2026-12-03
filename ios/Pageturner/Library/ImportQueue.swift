import Foundation

/// The batching behind `LibraryStore.importFiles`: the files held for a beat so a multi-part delivery (Open in, a share
/// sheet, a watched folder, a Drive download) lands as one batch, and a ticket per call.
///
/// Pure Foundation, checked on Linux (`ImportQueueChecks`), because the rule it keeps is the one that used to be spread
/// through the store's tasks and got it wrong: a ticket is answered by exactly one drain, and that drain is the first
/// one after the ticket was made — the batch that carries the call's files. So a call whose 800 ms wait a later call
/// took over can put its ticket down and be let go when that batch ends, never before, and never not at all.
struct ImportQueue {
    /// What one drain took: the files to import, and the tickets waiting on them.
    struct Batch: Equatable {
        let urls: [URL]
        /// In the order the calls came.
        let tickets: [Int]
        /// Which calls brought each file, in the order they came — a file delivered twice belongs to both, so a book
        /// made from it is reported to each. A file expanded out of a folder belongs to the call that picked the folder.
        let owners: [URL: [Int]]
        var isEmpty: Bool { urls.isEmpty }
    }

    /// The files held for the next batch, each with the call that brought it.
    private(set) var held: [(url: URL, ticket: Int)] = []
    /// Tickets not yet answered — those still holding files when a drain comes.
    private var waiting: [Int] = []
    private var nextTicket = 0

    /// Hold `urls` for the next batch, and answer the ticket this call waits on. A call with no files still gets a
    /// ticket (the store never waits on it): the next drain reports it with the rest.
    mutating func enqueue(_ urls: [URL]) -> Int {
        nextTicket += 1
        held.append(contentsOf: urls.map { (url: $0, ticket: nextTicket) })
        waiting.append(nextTicket)
        return nextTicket
    }

    /// Take everything held, with the tickets waiting on it. Nothing held takes no tickets (an empty batch nobody is
    /// waiting for).
    mutating func drain() -> Batch {
        var owners: [URL: [Int]] = [:]
        for item in held where !(owners[item.url]?.contains(item.ticket) ?? false) {
            owners[item.url, default: []].append(item.ticket)
        }
        let batch = Batch(urls: held.map(\.url), tickets: waiting, owners: owners)
        held = []
        waiting = []
        return batch
    }

    /// Whether a batch has files to take: a call whose wait was taken over must wait when it does, and may go now when
    /// it does not (nothing is held, so its batch has been taken already).
    var isHolding: Bool { !held.isEmpty }
}

/// Which books an import brought in, and for which call — the ticket the book's file came in on (`ImportQueue`).
///
/// One array in the store served every call at once, so two `add` calls running together could hand each other's book
/// back (a book one relinked reported by the other) or lose one between the two resets. Here a call takes only what its
/// own files brought, once.
struct ImportLedger {
    private var byTicket: [Int: [UUID]] = [:]

    /// File `id` came in for each of `tickets` — a grouped audiobook or a zipped book belongs to every call whose file
    /// was part of it, and the same book is not listed twice for one.
    mutating func record(_ id: UUID, for tickets: [Int]) {
        for ticket in tickets where !(byTicket[ticket]?.contains(id) ?? false) {
            byTicket[ticket, default: []].append(id)
        }
    }

    /// The books this call brought, in the order they came in; a second ask answers nothing (it has had them).
    mutating func take(_ ticket: Int) -> [UUID] {
        byTicket.removeValue(forKey: ticket) ?? []
    }
}
