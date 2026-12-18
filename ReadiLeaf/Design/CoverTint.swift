import CoreImage
import SwiftUI
import UIKit

/// One context for every cover: creating a CIContext is the expensive part.
private let coverTintContext = CIContext(options: [.workingColorSpace: NSNull()])

extension UIImage {
    /// The average colour of the image, for tinting a backdrop to match a cover.
    /// Nil when it can't be worked out; callers fall back to the accent.
    var averageColor: UIColor? {
        guard let input = CIImage(image: self),
              !input.extent.isEmpty,
              let filter = CIFilter(name: "CIAreaAverage", parameters: [
                  kCIInputImageKey: input,
                  kCIInputExtentKey: CIVector(cgRect: input.extent),
              ]),
              let output = filter.outputImage
        else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        coverTintContext.render(
            output, toBitmap: &pixel, rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8, colorSpace: nil)
        return UIColor(
            red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}

extension UIImage {
    /// The colour most of the picture is (`ProminentColour`), 0xRRGGBB, read off a small copy of it. Upside down in
    /// that copy, which a count of colours does not mind. Nil when it can't be drawn.
    var prominentColour: Int? {
        let width = 24, height = 36
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            UIGraphicsPushContext(context)
            draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            UIGraphicsPopContext()
            return true
        }
        return drawn ? ProminentColour.of(rgba: pixels) : nil
    }
}

extension UIColor {
    /// 0xRRGGBB, for `PlayerPour` and a cover's spine (`SpineTone`).
    var rgb: Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}

/// The book's colour, flat behind its page, so the page belongs to the book without a fade from a picture to a panel.
struct CoverTintBackdrop: View {
    let tint: Color

    var body: some View {
        Color.ptPage
            .overlay(tint.opacity(0.18))
            .ignoresSafeArea()
    }
}
