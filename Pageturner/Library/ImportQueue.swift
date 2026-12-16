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

/// What an import batch brought in, remembered for a short while.
///
/// A folder picked and a file inside it picked a moment later are two batches — `ImportFold` cannot see across them, and
/// each alone would import the file, the second landing on the store's duplicate guard: "Couldn't Add a File" for a book
/// that is on the shelf. So a book a batch has just made is remembered against the file it came from, and a file picked
/// again within `window` is answered with that book instead of being imported again. The window is short and nothing is
/// remembered between launches: a file that is a book already, picked again later, is a genuine re-add and still says so.
struct ImportMemo {
    private struct Entry: Equatable {
        let at: Date
        /// The book the file made — nil while the batch that claimed it is still importing it.
        var book: UUID?
        /// What the file at that path was when it was claimed (`stamp(of:)`): its size and when it was written.
        var stamp: String?
    }

    /// What a batch found when it asked about its files.
    struct Division {
        /// To import now: claimed for this batch, so no other batch will take them.
        var fresh: [URL] = []
        /// A batch a moment ago made these books from these files.
        var known: [(url: URL, book: UUID)] = []
        /// Another batch is importing these right now. Nothing to do, and no book to answer with yet.
        var busy: [URL] = []
    }

    /// How long a book is remembered as just brought in — a moment's double pick, not a second visit to the library.
    let window: TimeInterval
    /// How long a claim on a file lasts. Longer than `window`, because an audiobook's parts take minutes to copy, and
    /// long enough that a cheap duplicate check is not started twice for one file; a claim that never lands (the app was
    /// closed mid-import) is forgotten by itself.
    let claimWindow: TimeInterval
    private var entries: [URL: Entry] = [:]

    init(window: TimeInterval = 120, claimWindow: TimeInterval = 900) {
        self.window = window
        self.claimWindow = claimWindow
    }

    /// The book this file made a moment ago, if a batch made one within the window.
    mutating func recall(_ url: URL, at now: Date) -> UUID? {
        prune(at: now)
        return entries[url]?.book
    }

    /// Remember that a batch just made `book` from `url` — with what the file was when its batch claimed it.
    mutating func remember(_ url: URL, made book: UUID, at now: Date) {
        prune(at: now)
        entries[url] = Entry(at: now, book: book, stamp: entries[url]?.stamp)
    }

    /// Let a claimed file go — its import failed, or it was refused as a book already — so a later pick is tried again.
    mutating func release(_ url: URL) {
        entries[url] = nil
    }

    /// Split a batch's files and **claim** the ones to import: the claim is taken when the import starts, not when it
    /// lands, so a file picked twice while its own copy is still being written is imported once. `known` files are
    /// answered with the book they made; `busy` ones belong to another batch that has not finished yet.
    ///
    /// A path is the same file only while it holds the same thing (`stamp`). The picker's copies and "Open in"'s all
    /// land in one folder under the file's own name, and each is removed once its book is in — so a second
    /// `download.epub` from another folder, a minute later, comes in at the very path the first one did. Taken for
    /// the first by its path alone, it was answered with the first book and never imported.
    mutating func divide(_ urls: [URL], at now: Date, stamp: (URL) -> String? = { _ in nil }) -> Division {
        prune(at: now)
        var division = Division()
        for url in urls {
            let mark = stamp(url)
            if let entry = entries[url], entry.stamp == mark {
                if let book = entry.book {
                    division.known.append((url, book))
                } else {
                    division.busy.append(url)
                }
            } else {
                entries[url] = Entry(at: now, book: nil, stamp: mark)
                division.fresh.append(url)
            }
        }
        return division
    }

    /// What a file is, cheaply, for telling apart two files that came in at one path: its size and when it was
    /// written — nil when it cannot be read, so a path that cannot be stamped is told by the path alone.
    static func stamp(of url: URL) -> String? {
        // Read the file itself each time: a `URL` answers `resourceValues` with the values it read the first
        // time, so the same URL object rewritten in the picker's folder kept the stamp it had at first.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        if (attributes[.type] as? FileAttributeType) == .typeDirectory { return "folder" }
        guard let size = attributes[.size] as? NSNumber else { return nil }
        let written = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(size.int64Value)@\(written)"
    }

    /// Entries older than what they are worth go — a recount of what is left is all it costs, and there are never many.
    private mutating func prune(at now: Date) {
        entries = entries.filter {
            let life = $0.value.book == nil ? claimWindow : window
            return now.timeIntervalSince($0.value.at) < life
        }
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
