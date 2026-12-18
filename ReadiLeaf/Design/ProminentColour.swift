import Foundation

/// The colour most of a picture is — what a person would call the cover's colour — not the average of everything in
/// it: a red-and-blue cover averages to a muddy purple that is neither, and a cover with a title in white has a pale
/// cast the cover itself does not. The spine of a book is bound in that colour (`SpineTone`).
///
/// The pixels are sorted into families — a hue each (24 of them, and a pale and a strong tier of each, so a cream
/// page and a saturated yellow are two), or, for what has no colour to speak of (greys, near-white, near-black),
/// five levels of lightness. The largest family wins, and the colour is the mean of what is in it, so a gradient
/// of one colour is its middle and nothing from another family leaks in. A pale or grey family has to be clearly the
/// larger to beat a colour: a white page round a small red picture is read as red, a black cover with a red title as
/// black.
///
/// Pure, so `Checks` runs it.
enum ProminentColour {
    /// How much a family's pixels count for, against a strong colour's: the quieter ones must clearly lead.
    static let paleWeight = 0.75
    static let greyWeight = 0.6

    /// Below this saturation a pixel has no colour to speak of; below this lightness it is black whatever its hue.
    static let greySaturation = 0.18
    static let blackValue = 0.15
    /// Below this a coloured pixel is pale.
    static let strongSaturation = 0.4

    /// The most prominent colour (0xRRGGBB) of `rgba`: 8-bit pixels, four bytes each (red, green, blue, alpha — the
    /// colours multiplied by the alpha, as a bitmap context draws them), row after row. Pixels that are mostly
    /// transparent do not count. Nil when none does.
    static func of(rgba: [UInt8]) -> Int? {
        struct Family {
            var weight = 0.0
            var count = 0
            var red = 0, green = 0, blue = 0
        }
        var families: [Int: Family] = [:]
        var at = 0
        while at + 3 < rgba.count {
            defer { at += 4 }
            let alpha = Int(rgba[at + 3])
            guard alpha >= 128 else { continue }
            // un-multiplied: the colour the pixel is, not the one it was darkened to by being faint
            func straight(_ byte: UInt8) -> Int { alpha == 255 ? Int(byte) : min(255, (Int(byte) * 255 + alpha / 2) / alpha) }
            let r = straight(rgba[at]), g = straight(rgba[at + 1]), b = straight(rgba[at + 2])
            let top = max(r, g, b), bottom = min(r, g, b)
            let value = Double(top) / 255
            let saturation = top == 0 ? 0 : Double(top - bottom) / Double(top)
            let key: Int
            let weight: Double
            if saturation < greySaturation || value < blackValue {
                key = min(Int(value * 5), 4)
                weight = greyWeight
            } else {
                let delta = Double(top - bottom)
                var hue: Double
                if top == r { hue = (Double(g - b) / delta).truncatingRemainder(dividingBy: 6) }
                else if top == g { hue = Double(b - r) / delta + 2 }
                else { hue = Double(r - g) / delta + 4 }
                hue *= 60
                if hue < 0 { hue += 360 }
                let strong = saturation >= strongSaturation
                key = 100 + (strong ? 0 : 100) + Int(hue / 15) % 24
                weight = strong ? 1 : paleWeight
            }
            var family = families[key] ?? Family()
            family.weight += weight
            family.count += 1
            family.red += r; family.green += g; family.blue += b
            families[key] = family
        }
        // the largest; the lower key on a tie, so the answer never depends on the order a dictionary is read in
        guard let best = families.max(by: { $0.value.weight != $1.value.weight ? $0.value.weight < $1.value.weight : $0.key > $1.key })?.value,
              best.count > 0 else { return nil }
        func mean(_ sum: Int) -> Int { (sum + best.count / 2) / best.count }
        return mean(best.red) << 16 | mean(best.green) << 8 | mean(best.blue)
    }

    /// `rgb` scaled toward black by `factor` (1 leaves it): the colour of the art as far as a darkened copy of it goes.
    static func dimmed(_ rgb: Int, to factor: Double) -> Int {
        func channel(_ shift: Int) -> Int { Int((Double((rgb >> shift) & 0xFF) * factor).rounded()) << shift }
        return channel(16) | channel(8) | channel(0)
    }
}
