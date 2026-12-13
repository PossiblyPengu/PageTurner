import Foundation

/// How long this reader takes, from the sittings kept on the phone — for "about 1 h 12 min left". Pure logic,
/// checked off-device (Checks/bookmaster).
enum ReadingPace {
    /// Minutes to read a whole book: from this book's own sittings when they cover enough of it, else from all
    /// the text sittings. Nil when there is no history to go on, or the pace is not believable (a book left open).
    static func minutesPerBook(_ sessions: [ReadingSession], bookID: UUID? = nil) -> Double? {
        func pace(_ list: [ReadingSession]) -> Double? {
            let usable = list.filter { !$0.audio && $0.minutes >= 1 && ($0.progressEnd - $0.progressStart) >= 0.005 }
            let covered = usable.reduce(0.0) { $0 + ($1.progressEnd - $1.progressStart) }
            let minutes = usable.reduce(0.0) { $0 + $1.minutes }
            guard covered >= 0.02, minutes > 0 else { return nil }
            let perBook = minutes / covered
            return perBook.isFinite && (30 ... 3000).contains(perBook) ? perBook : nil
        }
        if let bookID, let own = pace(sessions.filter { $0.bookID == bookID }) { return own }
        return pace(sessions)
    }

    /// Minutes left at `progress` (0…1), or nil at the very start/end where an estimate means little.
    static func minutesLeft(progress: Double, minutesPerBook: Double) -> Double? {
        guard progress.isFinite, progress >= 0, progress < 0.995, minutesPerBook > 0 else { return nil }
        return (1 - progress) * minutesPerBook
    }

    /// Minutes of listening left in an audiobook, at the speed it plays at. Its progress is the share of the recording
    /// heard (`BookEnding.heardShare`), so the place in seconds over that share is the recording's length, and the rest
    /// of it, at `rate`, is what is left. Nil before anything is heard (no length to go on) and once it is all but done.
    static func listeningLeft(position: Double?, progress: Double?, rate: Double) -> Double? {
        guard let position, let progress, position.isFinite, position > 0, progress.isFinite,
              progress > 0.001, progress < 0.995, rate.isFinite, rate > 0 else { return nil }
        return (position / progress - position) / rate / 60
    }

    /// The speed an audiobook opens at (`AudioPlayer`): its own if it has one, else the last one used — or, with one
    /// speed for every book, that one — else 1×.
    static func startingRate(own: Double?, lastUsed: Double, everyBook: Bool) -> Double {
        let own = everyBook ? 0 : (own ?? 0)
        return own > 0 ? own : (lastUsed > 0 ? lastUsed : 1)
    }

    static func label(minutesLeft: Double) -> String {
        let minutes = Int(minutesLeft.rounded())
        if minutes < 1 { return "under a minute left" }
        if minutes < 60 { return "~\(minutes) min left" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "~\(h) h left" : "~\(h) h \(m) min left"
    }
}
