import SwiftUI

/// A cover is a book, not a picture — the same book BookMaster draws (`.book` in its src/styles/app.css).
///
/// The corners of a bound book are nearly square, a hair softer at the fore-edge than at the spine, so the shape is
/// the book's and never the call site's. **The art is the front board and nothing else**: all of it shows, edge to
/// edge, with nothing laid across it but a breath of light from the top leading corner. The rest of the book is
/// built round it — the spine, a strip of cloth beside the leading edge, and past the fore-edge the book's thickness:
/// the edge of the front board, the page block (its leaves running top to bottom) and the edge of the back board,
/// narrowing as they go away. (The spine's roll and the hinge groove used to be drawn over the art's first tenth, which
/// put a crease through the lettering.) Everything is in the book's own width, so a thumbnail is the same book as a
/// tile.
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

/// The spine, beside the front board and never over it: a strip of the cloth, rolling away from the board, standing a
/// hair taller than the pages' head and foot do on the other side.
struct SpineEdge: View {
    let bookWidth: CGFloat
    /// The cloth the book is bound in (0xRRGGBB).
    let cloth: Int

    static func width(for bookWidth: CGFloat) -> CGFloat { max(2, bookWidth * 0.03) + 1 }

    var body: some View {
        let radius = max(1, bookWidth * 0.008)
        UnevenRoundedRectangle(cornerRadii: .init(topLeading: radius, bottomLeading: radius), style: .continuous)
            .fill(Color(rgb: BookJacket.boardEdge(cloth)))
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.4), location: 0),
                        .init(color: .white.opacity(0.14), location: 0.42),
                        .init(color: .black.opacity(0.1), location: 0.8),
                        .init(color: .black.opacity(0.35), location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing)
            }
            .allowsHitTesting(false)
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

    func body(content: Content) -> some View {
        content
            .overlay { BindingLight() }
            .clipShape(BookShape())
            // pale art (a white PDF page) still has an edge
            .overlay { BookShape().stroke(Color.black.opacity(0.22), lineWidth: 1).clipShape(BookShape()) }
            .background {
                if pages {
                    GeometryReader { proxy in
                        let edge = PageEdge.width(for: proxy.size.width)
                        let spine = SpineEdge.width(for: proxy.size.width)
                        // the thickness, built round the front board: the spine on its leading side, the pages on its
                        // trailing one — the board itself is all art
                        SpineEdge(bookWidth: proxy.size.width, cloth: cloth)
                            .frame(width: spine, height: proxy.size.height)
                            .offset(x: -spine + 1)
                        PageEdge(bookWidth: proxy.size.width, cloth: cloth)
                            .frame(width: edge, height: proxy.size.height)
                            .offset(x: proxy.size.width - 1)
                    }
                }
            }
    }
}

extension View {
    /// Bind this as a book: its shape, its spine and hinge, and — with `pages` — its thickness past the fore-edge, the
    /// boards in `cloth` (a jacket's own, or the default for a book with art).
    func ptBound(cloth: Int = BookJacket.defaultCloth, pages: Bool = true) -> some View {
        modifier(BookBinding(cloth: cloth, pages: pages))
    }
}
