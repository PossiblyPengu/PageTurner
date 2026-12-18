import Foundation

// A cover's spine is its most prominent colour, not the average of everything in it.
func runProminentColourChecks() {
    section("Prominent colour")
    typealias Swatch = (rgb: Int, share: Int)
    /// 100 pixels split by `share` (percent) between the colours given, as an opaque RGBA bitmap.
    func picture(_ swatches: [Swatch], alpha: UInt8 = 255) -> [UInt8] {
        swatches.flatMap { swatch in
            (0 ..< swatch.share).flatMap { _ in
                [UInt8((swatch.rgb >> 16) & 0xFF), UInt8((swatch.rgb >> 8) & 0xFF), UInt8(swatch.rgb & 0xFF), alpha]
            }
        }
    }
    func hex(_ value: Int?) -> String { value.map { String(format: "%06X", $0) } ?? "nil" }
    func close(_ value: Int?, to rgb: Int, within tolerance: Int = 3) -> Bool {
        guard let value else { return false }
        return [16, 8, 0].allSatisfy { abs(((value >> $0) & 0xFF) - ((rgb >> $0) & 0xFF)) <= tolerance }
    }

    check("a flat cover is its colour", ProminentColour.of(rgba: picture([(0xC0392B, 100)])) == 0xC0392B,
          hex(ProminentColour.of(rgba: picture([(0xC0392B, 100)]))))
    // red and blue average to a purple that is neither; the larger of the two is the cover's colour
    let redAndBlue = ProminentColour.of(rgba: picture([(0xD02020, 45), (0x2030D0, 40), (0xFFFFFF, 15)]))
    check("red and blue is red, not their purple", close(redAndBlue, to: 0xD02020), hex(redAndBlue))
    let blueAndRed = ProminentColour.of(rgba: picture([(0xD02020, 40), (0x2030D0, 45), (0xFFFFFF, 15)]))
    check("and blue when there is more of it", close(blueAndRed, to: 0x2030D0), hex(blueAndRed))

    // a gradient of one colour is its middle, whatever the lightness
    let orange = ProminentColour.of(rgba: picture([(0xFF8C00, 40), (0xC86400, 40), (0xFFFFFF, 20)]))
    check("a gradient of one colour is the middle of it", close(orange, to: 0xE37800, within: 4), hex(orange))

    // what has no colour has to lead clearly
    let blackWithTitle = ProminentColour.of(rgba: picture([(0x101010, 80), (0xCC2222, 20)]))
    check("a black cover with a red title is black", close(blackWithTitle, to: 0x101010), hex(blackWithTitle))
    let whitePage = ProminentColour.of(rgba: picture([(0xFFFFFF, 55), (0xCC2222, 45)]))
    check("a white page round a picture is the picture's colour", close(whitePage, to: 0xCC2222), hex(whitePage))
    let mostlyWhite = ProminentColour.of(rgba: picture([(0xFFFFFF, 80), (0xCC2222, 20)]))
    check("but a page that is mostly white is white", close(mostlyWhite, to: 0xFFFFFF), hex(mostlyWhite))
    let greys = ProminentColour.of(rgba: picture([(0x808080, 100)]))
    check("a grey cover is grey", close(greys, to: 0x808080), hex(greys))

    // pale and strong are different colours of one hue
    let cream = ProminentColour.of(rgba: picture([(0xF2E6C8, 55), (0xE0A000, 45)]))
    check("a cream page beside a saturated yellow is read as the yellow",
          close(cream, to: 0xE0A000), hex(cream))
    let pastel = ProminentColour.of(rgba: picture([(0xF2E6C8, 80), (0xE0A000, 20)]))
    check("a cover that is mostly cream is cream", close(pastel, to: 0xF2E6C8), hex(pastel))

    // no pixels, no answer
    check("nothing is nothing", ProminentColour.of(rgba: []) == nil)
    check("a transparent picture is nothing", ProminentColour.of(rgba: picture([(0xFF0000, 50)], alpha: 0)) == nil)
    check("a faint pixel does not count", ProminentColour.of(rgba: picture([(0xFF0000, 10)], alpha: 100)) == nil)
    check("a stray byte or two at the end is ignored", close(ProminentColour.of(rgba: picture([(0x2030D0, 10)]) + [1, 2]), to: 0x2030D0))
    // a half-transparent colour drawn into a bitmap is stored multiplied by its alpha: it is the colour it was
    let faint = ProminentColour.of(rgba: (0 ..< 10).flatMap { _ in [UInt8(100), UInt8(50), UInt8(0), UInt8(200)] })
    check("a colour stored dimmed by its alpha is read as it was", close(faint, to: 0x82_41_00, within: 3), hex(faint))

    // the same picture, the same answer
    let tied = picture([(0xD02020, 50), (0x2030D0, 50)])
    check("a tie is settled the same way every time", Set((0 ..< 20).map { _ in ProminentColour.of(rgba: tied) }).count == 1)
    check("whichever of two equal colours comes first", ProminentColour.of(rgba: tied) == ProminentColour.of(rgba: picture([(0x2030D0, 50), (0xD02020, 50)])))

    // a darkened copy
    check("dimming scales each channel", ProminentColour.dimmed(0x646464, to: 0.7) == 0x464646
          && ProminentColour.dimmed(0xFF8000, to: 0.5) == 0x804000, hex(ProminentColour.dimmed(0xFF8000, to: 0.5)))
    check("dimming by 1 changes nothing", ProminentColour.dimmed(0x123456, to: 1) == 0x123456)
}
