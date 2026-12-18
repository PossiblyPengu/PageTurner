import Foundation

struct PlaybackProgress {
    private var written: (position: TimeInterval?, progression: Double?)?
    private var finishedAt: TimeInterval?

    mutating func adopt(position: TimeInterval?, progression: Double?, playhead: TimeInterval) -> Bool {
        guard position != written?.position || progression != written?.progression else { return false }
        written = (position, progression)
        finishedAt = (progression ?? 0) >= 0.995 ? playhead : nil
        return true
    }

    func maySave(at position: TimeInterval) -> Bool {
        finishedAt.map { abs(position - $0) > 0.001 } ?? true
    }

    mutating func saved(position: TimeInterval, progression: Double) {
        written = (position, progression)
        finishedAt = nil
    }
}

/// A playhead as the player writes it — "4:07", "1:02:33". A wild number (a NaN from an item that hasn't
/// loaded, a mark restored from a hand-edited file, a scrubber a hair below zero) reads as "0:00" instead of
/// trapping the way `Int(_:)` on a NaN, an infinity or anything past `Int.max` does; these labels are drawn
/// every second, on every player screen.
enum PlaybackClock {
    static func text(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let s = Int(min(seconds.rounded(.down), 359_999_999))
        let h = s / 3600, m = (s % 3600) / 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }
}

/// A bookmark made in an audiobook (`Bookmark.audioPosition`): what it is called and how far through the book it
/// was. Pure, so `Checks` runs it.
enum AudioBookmark {
    /// The bookmark's name: its chapter and the time into it ("Chapter 3 · 1:02"), or just the time into the book
    /// when the book has no chapter there.
    static func title(chapter: String?, into: TimeInterval) -> String {
        let name = chapter?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let clock = PlaybackClock.text(into)
        return name.isEmpty ? clock : "\(name) · \(clock)"
    }

    /// How far through the book a moment at `position` is, 0…1 — nil when the book's length is not known yet.
    static func progression(at position: TimeInterval, duration: TimeInterval) -> Double? {
        guard position.isFinite, duration.isFinite, duration > 0 else { return nil }
        return min(max(position / duration, 0), 1)
    }
}
