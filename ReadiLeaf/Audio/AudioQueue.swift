import Foundation
import Observation

/// The other audiobooks waiting to play, next first. Add a book next (before everything queued) or at the end of the
/// line; a book added again moves rather than showing twice. A book removed or set aside is let go as it happens
/// (`drop`), so the line never holds a book the shelf no longer has. Pure ordering rules (`Order`) are kept beside the
/// state so the Linux checks can hold them to their shape.
@MainActor
@Observable
final class AudioQueue {
    static let shared = AudioQueue()

    /// The queued audiobook ids, next first.
    private(set) var items: [UUID] {
        didSet { save() }
    }

    nonisolated private static let key = "audio-queue"

    private init() {
        items = (UserDefaults.standard.stringArray(forKey: Self.key) ?? []).compactMap(UUID.init(uuidString:))
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.uuidString), forKey: Self.key)
    }

    /// Take the next queued book off the line, when there is one.
    func takeNext() -> UUID? {
        guard !items.isEmpty else { return nil }
        return items.removeFirst()
    }

    /// The next book in line, without taking it.
    var next: UUID? { items.first }

    var count: Int { items.count }

    /// Nothing left waiting.
    func clear() { items = [] }

    // MARK: Editing

    /// Put a book in the queue: played next, at the end, or left where it is if it is already there. The book on
    /// stage is not put behind itself.
    func add(_ id: UUID, next: Bool) {
        guard PlaybackCoordinator.shared.playing != id else { return }
        items = AudioQueueOrder.adding(id, to: items, next: next)
    }

    /// Put a series' audiobooks on the line, in the order given: after anything already waiting, each once — one
    /// already queued moves to the end — and the book on stage is not put behind itself. Returns how many of them are
    /// queued.
    @discardableResult
    func addSeries(_ ids: [UUID]) -> Int {
        let playing = PlaybackCoordinator.shared.playing
        items = AudioQueueOrder.addingSeries(ids, to: items, playing: playing)
        return ids.filter { $0 != playing }.count
    }

    /// Drop the books no longer in the library (deleted, set aside): the rest keep their places.
    func prune(available: Set<UUID>) {
        items = AudioQueueOrder.kept(items, available: available)
    }

    /// A queued book dragged to another place in the line.
    func move(from offsets: IndexSet, to destination: Int) {
        items.move(fromOffsets: offsets, toOffset: destination)
    }

    /// The book changed (removed, set aside, its file gone): it has nothing to play, so it leaves the line.
    func drop(_ id: UUID) {
        guard items.contains(id) else { return }
        items.removeAll { $0 == id }
    }

    /// Whether the book is the one holding the stage or already in line.
    func holds(_ id: UUID) -> Bool {
        items.contains(id) || PlaybackCoordinator.shared.playing == id
    }

    /// The book the line hands over when the finished prompt is answered, minus any that have gone from the library
    /// and the one on stage (it is not waiting behind itself).
    func nextBook(in books: [Book], playing: UUID?) -> Book? {
        let ready = AudioQueueOrder.kept(items, available: Set(books.map(\.id))).first { $0 != playing }
        guard let ready else { return nil }
        return books.first { $0.id == ready }
    }

    /// What is next, said in a line: "Up next · Dune" or "Up next · Dune +2".
    func summary(titles: [UUID: String]) -> String? {
        AudioQueueOrder.summary(items: items, titles: titles)
    }
}