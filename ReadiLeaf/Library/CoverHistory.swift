import Foundation

/// The covers a book wore before its current one, newest first, kept on this phone so a pick can be undone.
///
/// The history is this device's own: it is never sent to BookMaster (only the current cover is), and a book's
/// earlier jackets are removed with the book. Pure Foundation so the Linux checks can run the rule.
enum CoverHistory {
    /// How many earlier covers a book keeps. A cover replaced by mistake stays undoable; older ones are let go.
    static let limit = 3

    /// One earlier cover: what it was (`CoverState`) and the file it was kept in, named by `key`.
    struct Entry: Codable, Hashable {
        /// The file's name in the covers folder, unique per entry.
        var key: String
        var source: CoverSource
        var at: Double
        var square: Bool
    }

    /// The history with `kept` put in front, the oldest dropped past `limit`, and the dropped entries returned so
    /// their files can be removed.
    static func pushing(_ kept: Entry, onto entries: [Entry]) -> (entries: [Entry], dropped: [Entry]) {
        var all = [kept] + entries.filter { $0.key != kept.key }
        let dropped = Array(all.dropFirst(limit))
        all = Array(all.prefix(limit))
        return (all, dropped)
    }

    /// A new key for an entry's file: the book's id, a short random tail, so two kept covers never share a file.
    static func newKey(for id: UUID) -> String {
        id.uuidString + "-" + String(UUID().uuidString.prefix(8))
    }
}
