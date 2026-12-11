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
