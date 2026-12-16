import Foundation

/// How long this reader takes, from the sittings kept on the phone — for "about 1 h 12 min left". Pure logic,
/// checked off-device (Checks/bookmaster).
enum ReadingPace {
    /// Minutes to read a whole book: from this book's own sittings when they cover enough of it, else from all
    /// the text sittings. Nil when there is no history to go on, or the pace is not believable (a book left open).
    /// The time and pages read aloud are left out: they are the voice's pace, not the reader's (`voiceMinutesPerBook`).
    static func minutesPerBook(_ sessions: [ReadingSession], bookID: UUID? = nil) -> Double? {
        func pace(_ list: [ReadingSession]) -> Double? {
            let read = list.filter { !$0.audio }.map { s in
                (minutes: s.minutes - (s.voiceMinutes ?? 0), span: (s.progressEnd - s.progressStart) - (s.voiceSpan ?? 0))
            }
            let usable = read.filter { $0.minutes >= 1 && $0.span >= 0.005 }
            let covered = usable.reduce(0.0) { $0 + $1.span }
            let minutes = usable.reduce(0.0) { $0 + $1.minutes }
            guard covered >= 0.02, minutes > 0 else { return nil }
            let perBook = minutes / covered
            return perBook.isFinite && (30 ... 3000).contains(perBook) ? perBook : nil
        }
        if let bookID, let own = pace(sessions.filter { $0.bookID == bookID }) { return own }
        return pace(sessions)
    }

    /// Minutes the read-aloud voice takes for a whole book at 1×: from this book's listening when it covers enough
    /// of it, else from all of it. Nil without enough to go on, or when the pace is not believable.
    static func voiceMinutesPerBook(_ sessions: [ReadingSession], bookID: UUID? = nil) -> Double? {
        func pace(_ list: [ReadingSession]) -> Double? {
            let usable = list.filter { !$0.audio && ($0.voiceSpan ?? 0) > 0 && ($0.voiceMinutesAt1x ?? 0) > 0 }
            let covered = usable.reduce(0.0) { $0 + ($1.voiceSpan ?? 0) }
            let minutes = usable.reduce(0.0) { $0 + ($1.voiceMinutesAt1x ?? 0) }
            guard covered >= 0.02, minutes > 0 else { return nil }
            let perBook = minutes / covered
            return perBook.isFinite && (30 ... 6000).contains(perBook) ? perBook : nil
        }
        if let bookID, let own = pace(sessions.filter { $0.bookID == bookID }) { return own }
        return pace(sessions)
    }

    /// Minutes left in a book (not an audiobook) at `progress`. A book whose last sitting was mostly read aloud is
    /// timed at the voice's pace and the speed it is set to now (`voiceRate`); any other at the reader's own pace —
    /// as is a listened-to book before there is enough listening to judge the voice by.
    static func bookMinutesLeft(_ sessions: [ReadingSession], bookID: UUID, progress: Double,
                                voiceRate: Double) -> Double? {
        let last = sessions.filter { $0.bookID == bookID && !$0.audio }.max { $0.end < $1.end }
        if last?.mostlyListened == true, voiceRate.isFinite, voiceRate > 0,
           let pace = voiceMinutesPerBook(sessions, bookID: bookID) {
            return minutesLeft(progress: progress, minutesPerBook: pace / voiceRate)
        }
        guard let pace = minutesPerBook(sessions, bookID: bookID) else { return nil }
        return minutesLeft(progress: progress, minutesPerBook: pace)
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

/// What the read-aloud voice did in one sitting: how long it spoke, that time as it would have run at 1× (each
/// stretch times the speed it was said at), and how much of the book it read. Kept apart from the sitting's own
/// minutes and pages, so a book listened to does not pass for one read at the voice's speed. Pure, checked off-device.
struct VoiceTally: Equatable {
    private(set) var seconds: Double = 0
    private(set) var secondsAt1x: Double = 0
    private(set) var span: Double = 0

    /// `seconds` of speech at `rate` that took the voice from `from` to `to` (0…1 through the book). A stretch longer
    /// than any sentence, a speed that is no speed, or a move that is a jump (back, or far ahead) adds nothing of it.
    mutating func spoke(seconds: Double, rate: Double, from: Double, to: Double) {
        guard seconds.isFinite, seconds > 0, seconds < 300, rate.isFinite, rate > 0 else { return }
        self.seconds += seconds
        secondsAt1x += seconds * rate
        let moved = to - from
        if moved.isFinite, moved > 0, moved < 0.05 { span += moved }
    }

    /// The voice's part of a sitting of `minutes` that covered `span`, held within them; nil when it did not speak.
    func part(of minutes: Double, span sittingSpan: Double) -> (minutes: Double, minutesAt1x: Double, span: Double)? {
        guard seconds > 0, minutes.isFinite, minutes > 0 else { return nil }
        let spoke = min(seconds / 60, minutes)
        let at1x = spoke * (secondsAt1x / seconds)
        let read = sittingSpan.isFinite ? min(span, max(sittingSpan, 0)) : 0
        return (spoke, at1x, read)
    }
}
