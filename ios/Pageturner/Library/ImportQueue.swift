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
        /// Each file once, in the order it first came ("Open in" twice, the watched folder plus a manual import).
        let urls: [URL]
        /// In the order the calls came.
        let tickets: [Int]
        /// Which calls brought each file, in the order they came — a file delivered twice belongs to both, so a book
        /// made from it is reported to each. A file expanded out of a folder belongs to the call that picked the folder.
        let owners: [URL: [Int]]
        var isEmpty: Bool { urls.isEmpty }
    }

    /// The files held for the next batch, each with the call that brought it — a file two calls gave is held once per
    /// call, and the drain makes it one file for both.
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
    ///
    /// A file two calls gave is one file for the batch: imported twice, the second lands on the store's duplicate guard
    /// and the reader gets an error alert for a book that arrived — so it goes in at its first place, owned by both
    /// calls, and each of them is still answered with the book it brought.
    mutating func drain() -> Batch {
        var urls: [URL] = []
        var owners: [URL: [Int]] = [:]
        for item in held {
            if owners[item.url] == nil { urls.append(item.url) }
            if owners[item.url]?.contains(item.ticket) != true {
                owners[item.url, default: []].append(item.ticket)
            }
        }
        let batch = Batch(urls: urls, tickets: waiting, owners: owners)
        held = []
        waiting = []
        return batch
    }

    /// Whether a batch has files to take: a call whose wait was taken over must wait when it does, and may go now when
    /// it does not (nothing is held, so its batch has been taken already).
    var isHolding: Bool { !held.isEmpty }
}

/// The files a batch's calls resolved to, folded back to one entry per file.
///
/// The queue merges the urls it is handed, but a picker can give a folder and a file inside it as two different urls:
/// the folder expands to that file, so the batch would import it twice — the second copy landing on the store's duplicate
/// guard, which the reader sees as an error for a book that arrived. A file keeps the place it first came in, and the
/// tickets of every call that brought it (through the folder, or picked itself), so both calls are still answered with it.
enum ImportFold {
    static func fold(_ deliveries: [(url: URL, tickets: [Int])]) -> [(url: URL, tickets: [Int])] {
        var order: [URL] = []
        var owners: [URL: [Int]] = [:]
        var seen: Set<URL> = []
        for delivery in deliveries {
            if seen.insert(delivery.url).inserted { order.append(delivery.url) }
            for ticket in delivery.tickets where !(owners[delivery.url]?.contains(ticket) ?? false) {
                owners[delivery.url, default: []].append(ticket)
            }
        }
        return order.map { ($0, owners[$0] ?? []) }
    }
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
