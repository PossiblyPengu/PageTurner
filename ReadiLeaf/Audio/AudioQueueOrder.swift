import Foundation

/// The queue's ordering rules, kept apart from the queue itself so the Linux checks run the same ones the app does —
/// `AudioQueue` holds the ids and the state, this says what the line looks like. Nothing here touches a player or the
/// defaults.
enum AudioQueueOrder {
    /// The line as it is ready to play: books still in the library only, each once, in their queued order. A book
    /// taken out (deleted, set aside, its file gone) leaves the others where they were.
    static func kept(_ items: [UUID], available: Set<UUID>) -> [UUID] {
        var seen: Set<UUID> = []
        return items.filter { available.contains($0) && seen.insert($0).inserted }
    }

    /// Whether a book is the one the line hands over next, after the books that have gone have stepped out of it and
    /// the book on stage is passed over (it is not waiting behind itself).
    static func isNext(_ id: UUID, items: [UUID], available: Set<UUID>, playing: UUID?) -> Bool {
        kept(items, available: available).first { $0 != playing } == id
    }

    /// The line with a book put in it: played next, at the end, or left once if it is already there.
    static func adding(_ id: UUID, to items: [UUID], next: Bool) -> [UUID] {
        var line = items.filter { $0 != id }
        if next { line.insert(id, at: 0) } else { line.append(id) }
        return line
    }

    /// The line with a series' audiobooks put on it, in the order given, after anything already waiting: each one
    /// not already queued is added, one already queued moves to the end — never twice — and the book on stage is not
    /// put behind itself. The books given are the series' audiobooks on this phone, not finished, in reading order.
    static func addingSeries(_ books: [UUID], to items: [UUID], playing: UUID? = nil) -> [UUID] {
        var line = items
        for id in books where id != playing {
            line = adding(id, to: line, next: false)
        }
        return line
    }

    /// What a queue says in one line: the next book's title, then how many are waiting.
    static func summary(items: [UUID], titles: [UUID: String]) -> String? {
        guard let first = items.first else { return nil }
        let waiting = items.count == 1 ? "1 waiting" : "\(items.count) waiting"
        guard let title = titles[first] else { return items.count == 1 ? "1 audiobook waiting" : "\(items.count) audiobooks waiting" }
        return "Up next · \(title) · \(waiting)"
    }
}