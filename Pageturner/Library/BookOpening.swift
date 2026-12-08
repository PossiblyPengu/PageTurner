import Foundation

/// A book opened from its cover on the shelf: the cover comes off the shelf and grows to fill the screen, swinging
/// open on its spine as it comes, and the page beneath it — in the reader's own colour — gives way to the reader.
/// This is the timeline alone: where the book is, how far the cover has turned and how dark it has gone, at any point
/// of the opening, from 0 (on the shelf) to 1 (the page fills the screen, the cover edge-on). `BookOpeningLayer`
/// draws it; BookMaster's `src/lib/bookOpening.ts` is its twin, with the same numbers. Pure, so the Linux checks hold
/// it to its shape.
enum BookOpening {
    /// A rectangle in screen points: where the cover sat on the shelf, the screen, the book part way.
    struct Box: Equatable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
    }

    /// The book at one point of the opening.
    struct Pose: Equatable {
        /// Where the book is — its page, and its cover over it, hinged on the leading edge.
        var box: Box
        /// Degrees the cover has swung open on its spine: 0 shut, 90 edge-on to the eye (gone).
        var angle: Double
        /// How dark the cover has gone, turning away from the light (0…`shadeMost`).
        var shade: Double
        /// How far the screen behind the book has dimmed (0…`scrimMost`).
        var scrim: Double
    }

    /// Seconds from the tap to the page filling the screen.
    static let duration = 0.7
    /// Seconds the page then takes to fade into the reader under it.
    static let fade = 0.25
    /// The share of the opening by which the book has grown to the screen; it stays there while the cover finishes.
    static let grown = 0.7
    /// The share of the opening before the cover starts to swing: first it leaves the shelf.
    static let swingFrom = 0.12
    static let shadeMost = 0.45
    static let scrimMost = 0.25
    /// The eye's distance from the screen, in points: Core Animation's `m34 = -1 / perspective`, CSS's
    /// `perspective()` — the reader's flip turn uses the same. On a wider screen it stands further off (`eye`).
    static let perspective = 1400.0
    /// How many screen widths off the eye stands at least: on a phone `perspective` is already that far; an iPad or a
    /// desktop window held at 1,400 had its cover rush at the eye, its fore-edge nearly six times nearer at the peak.
    static let eyeWidths = 3.5

    /// The eye's distance for a screen `width` across: as far as on a phone, in the screen's own proportion.
    static func eye(across width: Double) -> Double { max(perspective, width * eyeWidths) }

    /// The book at `t` (0…1, clamped) of an opening from the shelf's `from` to the screen's `to`.
    static func pose(at t: Double, from: Box, to: Box) -> Pose {
        let t = clamp(t)
        let grow = easeInOut(clamp(t / grown))
        let swing = easeIn(clamp((t - swingFrom) / (1 - swingFrom)))
        let angle = 90 * swing
        return Pose(
            box: Box(
                x: mix(from.x, to.x, grow),
                y: mix(from.y, to.y, grow),
                width: mix(from.width, to.width, grow),
                height: mix(from.height, to.height, grow)),
            angle: angle,
            shade: shadeMost * swing,
            scrim: scrimMost * grow)
    }

    /// The cover swung `degrees` open on its leading edge, its fore-edge coming toward the eye (`eye` away, level with
    /// the hinge's middle), as a plane projective map of a cover `height` tall: the 3×3 matrix, row by row, that
    /// takes a point `[x, y, 1]` of the cover (from its top leading corner) to `[x′w, y′w, w]` on the screen — SwiftUI's
    /// `ProjectionTransform(m11:…m33:)` and, set into a 4×4, CSS's `matrix3d` with `transform-origin: 0 0`. Worked out
    /// here rather than left to a rotation's sign: the hinge stays put, the fore-edge narrows toward it and grows as it
    /// comes nearer, and at 90° the cover is a line along the hinge.
    static func swing(_ degrees: Double, height: Double, eye: Double = perspective) -> [Double] {
        let a = degrees * .pi / 180
        let near = sin(a) / eye
        return [
            cos(a), -height / 2 * near, -near,
            0, 1, 0,
            0, 0, 1,
        ]
    }

    /// Where `swing` puts the cover's point (`x`, `y`).
    static func swung(_ degrees: Double, height: Double, eye: Double = perspective, x: Double, y: Double) -> (x: Double, y: Double) {
        let m = swing(degrees, height: height, eye: eye)
        let w = x * m[2] + y * m[5] + m[8]
        return ((x * m[0] + y * m[3] + m[6]) / w, (x * m[1] + y * m[4] + m[7]) / w)
    }

    /// Whether a book opened from `from` opens with its cover: a cover that is there to be seen (some of it on
    /// `screen`, and big enough to be one), with Reduce Motion off. An audiobook is never asked: the player rises on its
    /// own, and has no page.
    static func wanted(from: Box?, screen: Box, reduceMotion: Bool) -> Bool {
        guard !reduceMotion, let from, from.width >= 8, from.height >= 8, screen.width > 0, screen.height > 0 else {
            return false
        }
        let across = min(from.x + from.width, screen.x + screen.width) - max(from.x, screen.x)
        let down = min(from.y + from.height, screen.y + screen.height) - max(from.y, screen.y)
        return across > 0 && down > 0
    }

    private static func clamp(_ x: Double) -> Double { x.isNaN ? 0 : min(max(x, 0), 1) }
    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    /// Off the shelf gently, quickest mid-way, settling as it fills the screen.
    private static func easeInOut(_ u: Double) -> Double { u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2 }
    /// A board swinging from rest, gathering pace until it is gone.
    private static func easeIn(_ u: Double) -> Double { 1 - cos(u * .pi / 2) }
}
