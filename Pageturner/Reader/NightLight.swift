import Foundation

/// Night Light: a warm tint and a lowering over the page for reading in the dark, with the warmth and dimmer the reader
/// sets. Pure — what the sliders come to and the words they say — so the checks can work it out; `ReaderVeil` draws it,
/// over the page view alone, under every control and sheet. The narration's screen dimmer (`ScreenDimmer`) goes on
/// working alongside it.
enum NightLight {
    /// The dimmer's reach: the page is lowered by up to this much.
    static let maxDim = 0.6
    /// The most the tint ever stains the page — a soft tint of the theme's terracotta, never a colour of its own.
    static let stain = 0.3

    /// Where the warmth and the dimmer start when Night Light is turned on and neither has been set.
    static let startWarmth = 0.5
    static let startDim = 0.25

    /// How strongly the terracotta is laid over the page, from the warmth slider (0…1): soft at the most.
    static func tint(warmth: Double) -> Double {
        guard warmth.isFinite else { return 0 }
        return min(max(warmth, 0), 1) * stain
    }

    /// How far the page is lowered from the dimmer, 0…`maxDim`.
    static func shade(dim: Double) -> Double {
        guard dim.isFinite else { return 0 }
        return min(max(dim, 0), maxDim)
    }

    /// Whether the veil has anything to draw at all.
    static func draws(warmth: Double, dim: Double) -> Bool {
        tint(warmth: warmth) > 0 || shade(dim: dim) > 0
    }

    /// What the warmth slider says as it moves: "60% warm".
    static func warmthLabel(_ warmth: Double) -> String {
        "\(percent(warmth))% warm"
    }

    /// What the dimmer says: "50%".
    static func dimLabel(_ dim: Double) -> String {
        "\(percent(dim / maxDim))%"
    }

    /// The warmth to start from when Night Light is turned on: what the reader set, unless it is nothing yet.
    static func startingWarmth(_ warmth: Double) -> Double {
        warmth.isFinite && warmth > 0 ? warmth : startWarmth
    }

    /// The dimmer to start from when Night Light is turned on: what the reader set, unless it is nothing yet.
    static func startingDim(_ dim: Double) -> Double {
        dim.isFinite && dim > 0 ? dim : startDim
    }

    private static func percent(_ fraction: Double) -> Int {
        guard fraction.isFinite else { return 0 }
        return Int((min(max(fraction, 0), 1) * 100).rounded())
    }
}
