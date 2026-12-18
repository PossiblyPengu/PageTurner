import Foundation

/// What makes the standing book (`BookSolidView`) read as a thing in a room rather than a picture of one: the gloss
/// that crosses its cover as it turns, the uneven leaves of its page block, and the sway a turn of the phone gives it.
/// Pure, so the Linux checks hold them to their rules.

/// The glare on the front board. A laminated board is bowed a little across its width, so the light is thrown back to
/// the eye where the board's surface bisects the light and the eye — and that place travels across the cover as the book
/// turns, which is what tells the eye it is a surface and not a flat print.
enum BookSheen {
    /// How far the board's surface turns from its spine edge to its fore-edge, in degrees.
    static let bow = 44.0
    /// Where the glare sits on a board that faces the eye square on: the bisector of the light's and the eye's
    /// directions, in degrees from the way the board faces.
    static var bisector: Double {
        let l = BookSolid.lightDirection
        return atan2(l.x, l.z) * 180 / .pi / 2
    }

    /// Where across the board the glare falls when the book is turned `spin` degrees and leans `lean` degrees: 0 is the
    /// spine edge, 1 the fore-edge, beyond either is off the board. Turning the book toward its fore-edge sends the
    /// glare toward the spine; the lean slides it a little along its slant.
    static func centre(spin: Double, lean: Double) -> Double {
        0.5 + (bisector - spin) / bow + (lean + 3) * 0.012
    }

    /// How strong it is, 0…1: full while its centre is on the board or a little past it, gone by the time it is a
    /// half-board beyond.
    static func strength(centre: Double) -> Double {
        let past = abs(centre - 0.5) - 0.65
        return min(1, max(0, 1 - past / 0.35))
    }

    /// The glare's profile across its width as gradient stops (location along the band 0…1, opacity 0…1): a soft peak,
    /// like a lit window's reflection, not a stripe.
    static let profile: [(location: Double, opacity: Double)] = [
        (0, 0), (0.15, 0.08), (0.3, 0.35), (0.5, 1), (0.7, 0.35), (0.85, 0.08), (1, 0),
    ]
}

/// The lines between the leaves of the page block. Real leaves are never evenly laid: some stand a hair proud, some sit
/// deeper, and the paper is gathered in signatures that show as a darker line every so often. Deterministic, so a book
/// has the same edge each time it is drawn.
enum LeafMarks {
    struct Mark: Equatable {
        /// Where along the edge, in points from the start.
        var at: Double
        /// How thick the line is, in points.
        var thickness: Double
        /// How dark, 0.5…1: the share of the line's full colour.
        var tone: Double
    }

    /// The marks down a `length`-point edge, a leaf about `leaf` points across, `seed` fixing the pattern.
    static func marks(length: Double, leaf: Double, seed: UInt64 = 0x9E3779B97F4A7C15) -> [Mark] {
        guard length > 0, leaf > 0, length / leaf < 4000 else { return [] }
        var state = seed
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 33) / Double(1 << 31)
        }
        var marks: [Mark] = []
        var at = leaf * (0.4 + 0.6 * next())
        var count = 0
        while at < length {
            count += 1
            // a signature every ten or so leaves: a darker, thicker line
            let gathered = count % 11 == 0
            let tone = gathered ? 1 : 0.5 + 0.5 * next()
            let thickness = leaf * (gathered ? 0.5 : 0.25 + 0.3 * next())
            marks.append(Mark(at: at, thickness: thickness, tone: tone))
            at += leaf * (0.65 + 0.7 * next())
        }
        return marks
    }
}

/// The sway a turn of the phone gives the book: it stays where it stands in the room, so turning the phone one way
/// turns the book the other, and it settles back as the phone is still. A leaky integral of the turn rate, kept to a
/// few degrees.
struct BookSway: Equatable {
    /// Where the book is turned from rest by the phone, in degrees.
    private(set) var angle = 0.0

    /// The most it turns either way, in degrees.
    static let limit = 9.0
    /// How long it takes to settle, in seconds.
    static let settle = 0.9
    /// Turns slower than this (radians a second) are the hand's tremor and the gyroscope's drift, not a turn.
    static let deadband = 0.04
    /// Degrees the book turns for a degree the phone does.
    static let gain = 0.6

    /// Take a reading: the phone is turning at `rate` radians a second about its long axis (positive turns its screen
    /// toward its right edge), and `seconds` have passed since the last one. Anything that is not a plain reading — a
    /// gap of half a second or more, not a number — is let go.
    mutating func turn(rate: Double, over seconds: Double) {
        guard rate.isFinite, seconds.isFinite, seconds > 0, seconds < 0.5 else { return }
        if abs(rate) > Self.deadband {
            angle -= rate * 180 / .pi * seconds * Self.gain
        }
        angle *= exp(-seconds / Self.settle)
        angle = min(max(angle, -Self.limit), Self.limit)
    }

    mutating func rest() { angle = 0 }
}
