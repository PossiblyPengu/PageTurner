import Foundation

/// Every cover is the physical book's: a jacket, taller than it is wide. Square art is an album's — an audiobook's — and
/// is the thing a shelf of jackets replaces (`CoverRule`: square art loses to any book-shaped cover that is not a
/// pick). Pure Foundation so the Linux checks can run it.
enum PortraitCover {
    /// How long a book that found no jacket waits before it is asked again, in seconds: the catalogues are not asked
    /// about the same book on every launch.
    static let retryAfter: Double = 3 * 24 * 3600

    /// Does a book wearing `state` want a jacket looked for? Square art that the reader did not pick, and that has not
    /// been looked into lately (`lastTried`, seconds since 1970).
    static func wants(_ state: CoverState, lastTried: Double?, now: Double) -> Bool {
        guard let source = state.source, source != .pick, state.square else { return false }
        guard let lastTried else { return true }
        return now - lastTried >= retryAfter
    }

    /// Is an image the shape of a book's jacket? Jackets run about 2:3 (a mass-market 0.62, a trade paperback 0.67, a
    /// tall hardback 0.72); a square, a banner and a sliver are not.
    static func isJacket(width: Double, height: Double) -> Bool {
        guard width > 0, height > 0 else { return false }
        return (0.45 ... 0.85).contains(width / height)
    }
}
