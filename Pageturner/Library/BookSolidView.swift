import SwiftUI

/// A big cover as a book standing in the light: BookMaster's solid cover (`BookCover solid`, `.book-solid` in its
/// src/styles/app.css) — the front board, the page block set in from the boards with its fore-edge and head showing,
/// the edges of both boards, the back board behind it all, and the spine, turned on the spine and seen from a little
/// above. `BookSolid` is the geometry; each face here is drawn flat and mapped onto its place. It turns
/// in on its spine as it shows (not under Reduce Motion) and comes to rest where BookMaster's does.
///
/// For the one big cover on a screen (Book Info, the Reading tab's hero); covers in a grid or a list are
/// `BookCoverView`, bound but flat.
struct BookSolidView: View {
    let book: Book
    let cover: UIImage?
    /// Seconds before it turns in.
    var delay: Double = 0.15

    /// Where it comes to rest — BookMaster's `--spin` — and where it turns in from.
    static let rest = -30.0
    static let from = -70.0

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                PTArrival(delay: delay) { arrived in
                    SolidBook(book: book, cover: cover, spin: arrived ? Self.rest : Self.from)
                        .opacity(arrived ? 1 : 0)
                }
            }
            // a cover is artwork with a fixed shape: its lettering doesn't grow with the text size
            .dynamicTypeSize(...DynamicTypeSize.large)
            .accessibilityHidden(true)
    }
}

/// The solid at one turn. `Animatable`, so a change of `spin` is drawn at every step between, not as a cross-fade of
/// two pictures.
private struct SolidBook: View, Animatable {
    let book: Book
    let cover: UIImage?
    var spin: Double

    var animatableData: Double {
        get { spin }
        set { spin = newValue }
    }

    /// The cloth of the spine, and of the back board and the boards' edges (darker: they face away from the light) —
    /// the jacket's own for a book with no art, as BookMaster's `--cloth`; its fallbacks for a book with art.
    private var spineCloth: Int { cover == nil ? BookJacket.colour(title: book.title, author: book.author) : 0x3A2C23 }
    private var backCloth: Int { cover == nil ? BookJacket.colour(title: book.title, author: book.author) : 0x2A2019 }

    var body: some View {
        GeometryReader { proxy in
            let placed = BookSolid.fitted(boxWidth: proxy.size.width, boxHeight: proxy.size.height, spin: spin,
                                          rest: BookSolidView.rest)
            let solid = placed.solid
            ZStack(alignment: .topLeading) {
                tableShadow(solid, dx: placed.dx, dy: placed.dy)
                ForEach(solid.faces, id: \.face.rawValue) { face in
                    if let map = Homography(width: face.width, height: face.height, to: face.corners)?
                        .fitted(scale: 1, dx: placed.dx, dy: placed.dy) {
                        content(of: face.face, in: solid)
                            .frame(width: face.width, height: face.height)
                            .projectionEffect(map.transform)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
    }

    /// The book's shadow on the table it stands on — flat and soft, wider toward the fore-edge, as BookMaster draws it.
    private func tableShadow(_ solid: BookSolid, dx: Double, dy: Double) -> some View {
        let w = solid.width, h = solid.height
        return Ellipse()
            .fill(EllipticalGradient(stops: [
                .init(color: .black.opacity(0.6), location: 0),
                .init(color: .black.opacity(0.2), location: 0.6),
                .init(color: .clear, location: 1),
            ], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
            .frame(width: w * 1.16, height: h * 0.11)
            .blur(radius: max(2, w * 0.04))
            .offset(x: dx + w * 0.02, y: dy + h * (1 + 0.045 - 0.11))
    }

    @ViewBuilder
    private func content(of face: BookSolid.Face, in solid: BookSolid) -> some View {
        let w = solid.width
        switch face {
        case .front:
            // the solid draws its own page block: the board alone
            CoverArt(book: book, cover: cover).ptBound(pages: false)
        case .spine:
            ZStack {
                Color(rgb: spineCloth)
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.5), location: 0),
                    .init(color: .white.opacity(0.1), location: 0.22),
                    .init(color: .black.opacity(0.12), location: 0.55),
                    .init(color: .black.opacity(0.5), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            }
        case .frontEdge, .backEdge:
            ZStack {
                Color(rgb: backCloth)
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.45)], startPoint: .leading, endPoint: .trailing)
            }
        case .backBoard:
            ZStack {
                Color(rgb: backCloth)
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.3), location: 0),
                    .init(color: .black.opacity(0.2), location: 0.7),
                    .init(color: .black.opacity(0.45), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            }
            .clipShape(UnevenRoundedRectangle(cornerRadii: .init(topLeading: w * 0.006, bottomLeading: w * 0.006,
                                                                 bottomTrailing: w * 0.016, topTrailing: w * 0.016)))
        case .caseTop:
            // one piece round the head of the pages, lit from above: a shade lighter than the edges along the fore-edge
            ZStack {
                Color(rgb: backCloth)
                LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.3)], startPoint: .leading, endPoint: .trailing)
            }
            .clipShape(CaseTopShape(outline: solid.caseTopOutline))
        case .pages:
            Leaves(across: false, unit: w / 100)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .white.opacity(0.25), location: 0),
                        .init(color: .clear, location: 0.3),
                        .init(color: Self.paperShade.opacity(0.18), location: 1),
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .overlay {
                    LinearGradient(stops: [
                        .init(color: Self.paperShade.opacity(0.4), location: 0),
                        .init(color: .clear, location: 0.03),
                        .init(color: .clear, location: 0.97),
                        .init(color: Self.paperShade.opacity(0.45), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
        case .head:
            Leaves(across: true, unit: w / 100)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: Self.paperShade.opacity(0.35), location: 0),
                        .init(color: .clear, location: 0.04),
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .overlay {
                    LinearGradient(stops: [
                        .init(color: Self.paperShade.opacity(0.2), location: 0),
                        .init(color: .clear, location: 0.4),
                        .init(color: Self.paperShade.opacity(0.25), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
        }
    }

    /// The brown the paper darkens to in shadow.
    private static let paperShade = Color(red: 60 / 255, green: 45 / 255, blue: 25 / 255)
}

/// The page block's leaves: paper with a darker line between each leaf, `unit` being a hundredth of the book's width.
/// Down the fore-edge the leaves run top to bottom; across the head (`across`), side to side.
private struct Leaves: View {
    let across: Bool
    let unit: Double

    var body: some View {
        Canvas { context, size in
            let all = CGRect(origin: .zero, size: size)
            context.fill(Path(all), with: .color(Color(rgb: 0xF2EADB)))
            let line = Color(rgb: across ? 0xDDD1B6 : 0xD9CCB0)
            let light = max(0.32 * unit, 0.6), dark = max(0.14 * unit, 0.3)
            var at = light
            let end = Double(across ? size.height : size.width)
            while at < end {
                let leaf = across ? CGRect(x: 0, y: at, width: size.width, height: dark)
                    : CGRect(x: at, y: 0, width: dark, height: size.height)
                context.fill(Path(leaf), with: .color(line))
                at += light + dark
            }
        }
    }
}

/// The case's edge along the head (`BookSolid.caseTopOutline`, in the flat face's own points): a U round the head of
/// the pages.
private struct CaseTopShape: Shape {
    let outline: [BookSolid.Point]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(outline.map { CGPoint(x: rect.minX + CGFloat($0.x), y: rect.minY + CGFloat($0.y)) })
        path.closeSubpath()
        return path
    }
}

/// The art, or the jacket of a book with none, filling the front board.
private struct CoverArt: View {
    let book: Book
    let cover: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFill()
                } else {
                    JacketView(title: book.title, author: book.author)
                }
            }
            .clipped()
    }
}

extension Homography {
    /// SwiftUI's form of the map (`projectionEffect`), which reads its rows the same way.
    var transform: ProjectionTransform {
        var t = ProjectionTransform()
        t.m11 = CGFloat(m11); t.m12 = CGFloat(m12); t.m13 = CGFloat(m13)
        t.m21 = CGFloat(m21); t.m22 = CGFloat(m22); t.m23 = CGFloat(m23)
        t.m31 = CGFloat(m31); t.m32 = CGFloat(m32); t.m33 = CGFloat(m33)
        return t
    }
}
