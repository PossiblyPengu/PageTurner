import SwiftUI

/// A cover is a book, not a picture — the same book BookMaster draws (`.book` in its src/styles/app.css).
///
/// The corners of a bound book are nearly square, a hair softer at the fore-edge than at the spine, so the shape is
/// the book's and never the call site's. **The art is the front board and nothing else**: all of it shows, with
/// nothing laid across it but a breath of light from the top leading corner. The rest of the book is built round
/// it — at the leading edge the spine, a band of the book's width the art keeps clear of, in the colour of the cover's
/// own edge beside it (the cloth where there is no art) rolled like a cylinder, with the hinge's groove cut in its
/// trailing edge; and past the fore-edge the book's thickness: the edge of the front board, the page block (its
/// leaves running top to bottom) and the edge of the back board, narrowing as they go away. (The spine's roll and
/// the hinge groove used to be drawn over the art's first tenth, which put a crease through the lettering; and the
/// art ran to the very edge, as though a book had no spine.) Everything is in the book's own width, so a thumbnail
/// is the same book as a tile.
struct BookShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let spine = max(1, w * 0.006), fore = max(2, w * 0.02)
        return UnevenRoundedRectangle(
            cornerRadii: .init(topLeading: spine, bottomLeading: spine, bottomTrailing: fore, topTrailing: fore),
            style: .continuous
        ).path(in: rect)
    }
}

/// The light on the front board, laid over the art or the jacket: from the top leading corner, and no lines — nothing
/// bends the art.
private struct BindingLight: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.10), location: 0),
                .init(color: .clear, location: 0.38),
                .init(color: .clear, location: 0.7),
                .init(color: .black.opacity(0.12), location: 1),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        .allowsHitTesting(false)
    }
}

/// A cover's art as the front board. Art near the board's own shape fills it; art of another shape — an audiobook's
/// square, a letter-size PDF page — is shown whole, on a blurred, darkened copy of itself, so no letter of the title or
/// the author is cropped off (`CoverFit`).
struct BoardArt: View {
    let image: UIImage

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let fills = CoverFit.fills(artWidth: image.size.width, artHeight: image.size.height, boardWidth: w, boardHeight: h)
            if fills {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: w, height: h).clipped()
                    .spineTone(SpineTone.edge(of: image))
            } else {
                ZStack {
                    // a little larger than the board, so the blur's soft edge is past it
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: w, height: h)
                        .scaleEffect(1.3)
                        .blur(radius: 18)
                        .overlay { Color.black.opacity(0.3) }
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: w, height: h)
                }
                .frame(width: w, height: h).clipped()
                // its edge is the blurred, darkened copy: the whole art's colour, as dark as that is
                .spineTone(SpineTone.shown(whole: image))
            }
        }
    }
}

/// The colour a cover's spine takes, told up to `ptBound` by whatever draws the cover's face (`BoardArt`, `RemoteCover`):
/// the face knows its art, the binding does not.
struct SpineToneKey: PreferenceKey {
    static var defaultValue: Int? { nil }
    static func reduce(value: inout Int?, nextValue: () -> Int?) { value = value ?? nextValue() }
}

extension View {
    /// Say what colour (0xRRGGBB) the spine of the book this face belongs to should be.
    func spineTone(_ rgb: Int?) -> some View { preference(key: SpineToneKey.self, value: rgb) }
}

/// Where a cover's spine takes its colour: the cover's own edge, the strip of art the spine sits beside, so the book
/// goes round the spine in one colour — kept for as long as the image is, so a shelf of covers samples each once.
enum SpineTone {
    /// How much of the art's width, from its leading edge, the spine's colour is taken from.
    nonisolated static let edgeFraction: CGFloat = 0.06
    /// What a blurred copy of the art is dimmed to behind the whole art (`BoardArt`).
    nonisolated static let dimmed = 0.7

    private static let edges = NSCache<UIImage, NSNumber>()
    private static let averages = NSCache<UIImage, NSNumber>()

    /// The average colour of the art's leading edge.
    static func edge(of image: UIImage) -> Int? {
        if let hit = edges.object(forKey: image) { return hit.intValue }
        let strip = CGRect(x: 0, y: 0, width: edgeFraction, height: 1)
        guard let rgb = image.averageColor(in: strip)?.rgb else { return nil }
        edges.setObject(NSNumber(value: rgb), forKey: image)
        return rgb
    }

    /// The colour at the board's edge when the art is shown whole on a blurred, dimmed copy of itself: the art's
    /// average, as dark as the copy is.
    static func shown(whole image: UIImage) -> Int? {
        if let hit = averages.object(forKey: image) { return hit.intValue }
        guard let average = image.averageColor?.rgb else { return nil }
        func channel(_ shift: Int) -> Int { Int((Double((average >> shift) & 0xFF) * dimmed).rounded()) << shift }
        let rgb = channel(16) | channel(8) | channel(0)
        averages.setObject(NSNumber(value: rgb), forKey: image)
        return rgb
    }
}

/// The spine, beside the front board and never over it: a band in the colour of the cover's own edge, rolled away from
/// the board like a cylinder, with the hinge's groove cut in its trailing edge where it meets the board.
struct SpineEdge: View {
    /// How much of the book's width the spine takes; the board is narrowed by the same, never cropped.
    nonisolated static let fraction: CGFloat = 0.06

    /// The spine's colour (0xRRGGBB).
    let tone: Int

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let band = w * Self.fraction
            Color(rgb: tone)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.26), location: 0),
                            .init(color: .white.opacity(0.12), location: 0.38),
                            .init(color: .clear, location: 0.66),
                            .init(color: .black.opacity(0.22), location: 1),
                        ],
                        startPoint: .leading, endPoint: .trailing)
                }
                // the groove: a dark line with a pale lip beside it, cut in the spine's side of the hinge
                .overlay(alignment: .trailing) {
                    HStack(spacing: 0) {
                        Color.white.opacity(0.16).frame(width: max(0.5, band * 0.08))
                        Color.black.opacity(0.5).frame(width: max(0.5, band * 0.14))
                    }
                    .frame(height: h)
                }
                .frame(width: band, height: h)
                .allowsHitTesting(false)
        }
    }
}

/// The book's thickness past the fore-edge: the front board's edge, the page block, the back board's edge, drawn
/// in `bookWidth`'s proportions and narrowing as it goes away.
struct PageEdge: View {
    let bookWidth: CGFloat
    /// The cloth the boards are bound in (0xRRGGBB).
    let cloth: Int

    static func width(for bookWidth: CGFloat) -> CGFloat { max(2, bookWidth * 0.04) + 1 }

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let recede = max(1, bookWidth * 0.012)
            var block = Path()
            block.move(to: .zero)
            block.addLine(to: CGPoint(x: w, y: recede))
            block.addLine(to: CGPoint(x: w, y: h - recede))
            block.addLine(to: CGPoint(x: 0, y: h))
            block.closeSubpath()
            context.clip(to: block)
            let all = CGRect(origin: .zero, size: size)
            // the paper, then its leaves
            context.fill(Path(all), with: .linearGradient(
                Gradient(colors: [Color(rgb: 0xF4ECDA), Color(rgb: 0xD3C5A6)]),
                startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
            var leaf = 0.9 as CGFloat
            while leaf < w {
                context.fill(Path(CGRect(x: leaf, y: 0, width: 0.4, height: h)),
                             with: .color(Color(red: 90 / 255, green: 70 / 255, blue: 40 / 255).opacity(0.22)))
                leaf += 1.3
            }
            // the boards stand a little proud of the pages at the head and the foot
            let lip = max(1.5, bookWidth * 0.016)
            context.fill(Path(all), with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(red: 40 / 255, green: 30 / 255, blue: 20 / 255).opacity(0.35), location: 0),
                    .init(color: .clear, location: min(0.5, lip / h)),
                    .init(color: .clear, location: max(0.5, 1 - lip / h)),
                    .init(color: Color(red: 40 / 255, green: 30 / 255, blue: 20 / 255).opacity(0.45), location: 1),
                ]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            // the two boards' edges
            let edge = Color(rgb: BookJacket.boardEdge(cloth))
            context.fill(Path(CGRect(x: 0, y: 0, width: w * 0.18, height: h)), with: .color(edge))
            context.fill(Path(CGRect(x: w * 0.84, y: 0, width: w * 0.16, height: h)), with: .color(edge))
        }
        .allowsHitTesting(false)
    }
}

private struct BookBinding: ViewModifier {
    let cloth: Int
    let pages: Bool
    let spine: Bool
    let wrap: UIImage?

    func body(content: Content) -> some View {
        content
            // the board keeps to its own side of the spine: narrowed a few percent from the trailing edge, not cropped
            .scaleEffect(x: spine ? 1 - SpineEdge.fraction : 1, y: 1, anchor: .trailing)
            // the face says what colour its edge is; failing that the art given, then the cloth
            .backgroundPreferenceValue(SpineToneKey.self) { told in
                if spine { SpineEdge(tone: wrap.flatMap(SpineTone.edge(of:)) ?? told ?? cloth) }
            }
            .overlay { BindingLight() }
            .clipShape(BookShape())
            // pale art (a white PDF page) still has an edge
            .overlay { BookShape().stroke(Color.black.opacity(0.22), lineWidth: 1).clipShape(BookShape()) }
            .background {
                if pages {
                    GeometryReader { proxy in
                        // the thickness past the fore-edge, built round the front board
                        PageEdge(bookWidth: proxy.size.width, cloth: cloth)
                            .frame(width: PageEdge.width(for: proxy.size.width), height: proxy.size.height)
                            .offset(x: proxy.size.width - 1)
                    }
                }
            }
    }
}

extension View {
    /// Bind this as a book: its shape, the spine at its leading edge, and — with `pages` — its thickness past the
    /// fore-edge, the boards in `cloth` (a jacket's own, or the default for a book with art). The spine is the colour of
    /// the art's edge — told by the face (`spineTone`), or from `wrap`, the art itself — and the cloth without either. `spine: false` for a book whose spine is drawn
    /// by something else (`BookSolidView` stands it on its own).
    func ptBound(cloth: Int = BookJacket.defaultCloth, pages: Bool = true, spine: Bool = true,
                 wrap: UIImage? = nil) -> some View {
        modifier(BookBinding(cloth: cloth, pages: pages, spine: spine, wrap: wrap))
    }
}
