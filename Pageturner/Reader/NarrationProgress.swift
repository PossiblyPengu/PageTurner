import Foundation

/// The whole book as someone listening to it sees it: "38%", or "38% · ~4 h 20 min left" once the voice has
/// played enough of it to judge. On the reader's read-aloud bar and on the strip that shows while the reader is
/// closed. Pure, so `Checks` runs it.
enum NarrationProgress {
    /// Where in the book the voice is, 0…1. Nothing said yet, a NaN or a wild value reads as the start.
    static func fraction(_ progression: Double?) -> Double {
        guard let progression, progression.isFinite else { return 0 }
        return min(max(progression, 0), 1)
    }

    static func percent(_ progression: Double?) -> String {
        "\(Int((fraction(progression) * 100).rounded()))%"
    }

    /// "38%", or with the estimate once there is one worth showing — an estimate of seconds, under a minute
    /// left says nothing the percent doesn't.
    /// An estimate of the whole book's narration made at one speed, at another: twice as fast takes half as long.
    /// Anything that is no estimate or no speed leaves it as it was.
    static func rescaled(_ duration: TimeInterval?, from old: Double, to new: Double) -> TimeInterval? {
        guard let duration, duration.isFinite, old.isFinite, new.isFinite, old > 0, new > 0 else { return duration }
        return duration * old / new
    }

    static func line(progression: Double?, secondsLeft: TimeInterval?) -> String {
        let head = percent(progression)
        guard let secondsLeft, secondsLeft.isFinite, secondsLeft > 0, secondsLeft >= 60 else { return head }
        return "\(head) · \(ReadingPace.label(minutesLeft: secondsLeft / 60))"
    }
}
