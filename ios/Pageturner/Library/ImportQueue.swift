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
        var isEmpty: Bool { urls.isEmpty }
    }

    /// The files held for the next batch.
    private(set) var pending: [URL] = []
    /// Tickets not yet answered — those whose files this drain will not take, or whose call is still holding.
    private var waiting: [Int] = []
    private var nextTicket = 0

    /// Hold `urls` for the next batch, and answer the ticket this call waits on. A call with no files still gets a
    /// ticket (the store never waits on it): the next drain reports it with the rest.
    mutating func enqueue(_ urls: [URL]) -> Int {
        nextTicket += 1
        pending.append(contentsOf: urls)
        waiting.append(nextTicket)
        return nextTicket
    }

    /// Take everything held, with the tickets waiting on it. Nothing held takes no tickets (an empty batch nobody is
    /// waiting for).
    mutating func drain() -> Batch {
        let batch = Batch(urls: pending, tickets: waiting)
        pending = []
        waiting = []
        return batch
    }

    /// Whether a batch has files to take: a call whose wait was taken over must wait when it does, and may go now when
    /// it does not (nothing is held, so its batch has been taken already).
    var isHolding: Bool { !pending.isEmpty }
}
