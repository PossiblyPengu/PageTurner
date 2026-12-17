import Foundation

/// The player's own colour: the book's — its cover's average, or its jacket's cloth — poured over the whole screen
/// the way the leaf green is poured into a hero, with white words on it. Pure (no UIKit), so it is checked on Linux.
///
/// A cover's average can be anything from a white paperback to a black one, so it is never used as it is: its hue is
/// kept, its saturation held between muddy and neon, and its brightness brought down until white text — small text,
/// with the pour's glow over it — keeps 4.5:1. The bottom of the pour is the same colour, deeper.
enum PlayerPour {
    /// The contrast white words keep at the top of the pour, where the glow lies over it.
    static let minimumContrast = 4.5
    /// The glow's strength at its brightest (`PTPour`): a veil of white this strong over the top stop.
    static let glow = 0.14

    /// The pour's two ends, 0xRRGGBB: `top` where the cover and the words sit, `bottom` under the controls.
    static func stops(from rgb: Int) -> (top: Int, bottom: Int) {
        let own = hsb(rgb)
        var h = own.h, s = own.s
        let v0 = own.v
        // a grey cover (black and white art, a plain jacket) pours as warm graphite, the paper's own warmth
        if s < 0.08 {
            h = 30.0 / 360
            s = 0.12
        } else {
            s = min(max(s, 0.22), 0.62)
        }
        // the brightest the top may be: the cover's own, or less until white reads on it under the glow
        var low = 0.12, high = max(min(v0, 0.72), low)
        if readable(h: h, s: s, v: high) {
            low = high
        } else {
            for _ in 0..<24 {
                let mid = (low + high) / 2
                if readable(h: h, s: s, v: mid) { low = mid } else { high = mid }
            }
        }
        let top = rgbInt(h: h, s: s, v: low)
        let bottom = rgbInt(h: h, s: min(s + 0.08, 0.7), v: max(low * 0.42, 0.06))
        return (top, bottom)
    }

    /// White on this colour with the glow's veil over it keeps `minimumContrast`.
    private static func readable(h: Double, s: Double, v: Double) -> Bool {
        let base = rgb(h: h, s: s, v: v)
        let lit = (base.r + (1 - base.r) * glow, base.g + (1 - base.g) * glow, base.b + (1 - base.b) * glow)
        // a little over, so rounding to whole bytes can't take it under
        return contrastWithWhite(lit.0, lit.1, lit.2) >= minimumContrast + 0.05
    }

    /// WCAG contrast of white on a colour given as 0…1 channels.
    static func contrastWithWhite(_ r: Double, _ g: Double, _ b: Double) -> Double {
        1.05 / (luminance(r, g, b) + 0.05)
    }

    /// WCAG contrast of white on 0xRRGGBB.
    static func contrastWithWhite(_ rgb: Int) -> Double {
        let c = channels(rgb)
        return contrastWithWhite(c.r, c.g, c.b)
    }

    static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    // MARK: Colour arithmetic

    static func channels(_ rgb: Int) -> (r: Double, g: Double, b: Double) {
        (Double((rgb >> 16) & 0xFF) / 255, Double((rgb >> 8) & 0xFF) / 255, Double(rgb & 0xFF) / 255)
    }

    static func hsb(_ rgb: Int) -> (h: Double, s: Double, v: Double) {
        let (r, g, b) = channels(rgb)
        let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
        var h = 0.0
        if delta > 0 {
            if maxC == r { h = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxC == g { h = (b - r) / delta + 2 }
            else { h = (r - g) / delta + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, maxC > 0 ? delta / maxC : 0, maxC)
    }

    private static func rgb(h: Double, s: Double, v: Double) -> (r: Double, g: Double, b: Double) {
        let i = Int((h * 6).rounded(.down)) % 6
        let f = h * 6 - (h * 6).rounded(.down)
        let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }

    private static func rgbInt(h: Double, s: Double, v: Double) -> Int {
        let c = rgb(h: h, s: s, v: v)
        func byte(_ x: Double) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return byte(c.r) << 16 | byte(c.g) << 8 | byte(c.b)
    }
}

/// What the player's bar spans and says. With chapters, the bar is the chapter being played — a 40-minute chapter
/// across the screen can be scrubbed to the sentence, where the whole book across it moves minutes at a touch — unless
/// the listener asks for the whole book. Pure, checked on Linux.
struct PlayerSpan: Equatable {
    let start: TimeInterval
    let end: TimeInterval
    /// The chapter this is, or nil for the whole book.
    let chapter: Int?

    var length: TimeInterval { max(end - start, 0) }

    /// The bar for `position`: its chapter's span when there are chapters and the whole book isn't asked for, else
    /// the book's.
    static func at(_ position: TimeInterval, duration: TimeInterval, chapters: [AudioChapter],
                   wholeBook: Bool) -> PlayerSpan {
        let book = PlayerSpan(start: 0, end: max(duration.isFinite ? duration : 0, 0), chapter: nil)
        guard !wholeBook, chapters.count > 1,
              let index = AudioChapters.index(at: position.isFinite ? position : 0, in: chapters) else { return book }
        let chapter = chapters[index]
        guard chapter.length > 0 else { return book }
        return PlayerSpan(start: chapter.start, end: chapter.end, chapter: index)
    }

    /// Where `position` sits along the bar, 0…1.
    func fraction(of position: TimeInterval) -> Double {
        guard length > 0, position.isFinite else { return 0 }
        return min(max((position - start) / length, 0), 1)
    }

    /// The place a finger at `fraction` (0…1, clamped) of the bar asks for.
    func position(at fraction: Double) -> TimeInterval {
        let f = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        return start + f * length
    }

    /// Played and left of this span at `position`, for the labels under the bar.
    func played(at place: TimeInterval) -> TimeInterval { fraction(of: place) * length }
    func left(at place: TimeInterval) -> TimeInterval { length - played(at: place) }

    /// The book's chapters as marks along a whole-book bar, 0…1 — none for a chapter's own bar, or for a book with
    /// so many that the marks would be a fence (more than `limit`).
    static func ticks(chapters: [AudioChapter], duration: TimeInterval, limit: Int = 60) -> [Double] {
        guard chapters.count > 1, chapters.count <= limit, duration.isFinite, duration > 0 else { return [] }
        return chapters.dropFirst().map { min(max($0.start / duration, 0), 1) }
    }
}
