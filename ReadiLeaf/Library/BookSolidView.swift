import SwiftUI

/// A big cover as a book standing in the light: BookMaster's solid cover (`BookCover solid`, `.book-solid` in its
/// src/styles/app.css) — the front board, the page block set in from the boards with its fore-edge and head showing,
/// the edges of both boards, the back board behind it all, and the spine, turned on the spine and seen from a little
/// above. `BookSolid` is the geometry; each face here is drawn flat and mapped onto its place. It turns
/// in on its spine as it shows (not under Reduce Motion) and comes to rest where BookMaster's does.
///
/// A finger on the book tilts it on its spine toward the touch — and, where the caller asks, leans it toward the touch
/// top to bottom — and holding it down presses it slightly, so the standing book answers a hand instead of only being
/// looked at. The heroes stand turned as BookMaster's do; the player's book faces you (`rest: 0`) and tilts further.
///
/// For the one big cover on a screen (Book Info, the Reading tab's hero, the player); covers in a grid or a list are
/// `BookCoverView`, bound but flat.
struct BookSolidView: View {
    let book: Book
    let cover: UIImage?
    /// Seconds before it turns in.
    var delay: Double = 0.15
    /// The turn it comes to rest at: BookMaster's `--spin`, or 0 to face you.
    var rest: Double = BookSolidView.standing
    /// How far apart a finger at the left edge and one at the right edge turn the book, in degrees, and how far the
    /// top and the bottom lean it (0: not at all).
    var maxTilt: Double = BookSolidView.defaultTilt
    var maxLean: Double = 0

    /// Where the heroes stand — BookMaster's `--spin` — and how far from rest a book turns in.
    nonisolated static let standing = -30.0
    nonisolated static let turnIn = 40.0
    /// How far a finger at either edge turns the book on its spine.
    nonisolated static let defaultTilt = 14.0
    /// The lean at rest (BookMaster's `-3°`).
    nonisolated static let restingLean = -3.0

    /// Where the finger is on the book, as shares of its width and height (0 = left edge / top, 1 = right / bottom),
    /// nil untouched.
    @State private var finger: CGPoint?
    /// The finger is holding the book down.
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    let width = max(geo.size.width, 1), height = max(geo.size.height, 1)
                    PTArrival(delay: delay) { arrived in
                        let base = arrived ? rest : rest - Self.turnIn
                        let tilt: Double = finger.map { Double($0.x - 0.5) * maxTilt } ?? 0
                        // a finger at the top leans the top away; at the bottom, the bottom
                        let lean: Double = Self.restingLean + (finger.map { Double(0.5 - $0.y) * maxLean } ?? 0)
                        SolidBook(book: book, cover: cover, spin: base + tilt, lean: lean, rest: rest)
                            .opacity(arrived ? 1 : 0)
                    }
                    // a cover is artwork with a fixed shape: its lettering doesn't grow with the text size
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    // it is a picture of the book, not a control: tilting is a flourish, so VoiceOver hears what the
                    // book is and no action is claimed. A screen that already names the book hides this (ReadingNowView)
                    .accessibilityElement()
                    .accessibilityLabel(book.author.isEmpty ? book.title : "\(book.title), by \(book.author)")
                    // the finger tilts the book on its spine toward the touch and presses it down. A drag needs a
                    // point of travel to begin, so a still tap still reaches the button the book sits in (Book Info
                    // opens the cover picker with it). The solid itself takes no touches (`SolidBook` is hit-test
                    // free, so it never blocks the page behind it), so the area the finger has to land in is given
                    // here.
                    .contentShape(Rectangle())
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                guard !reduceMotion else { return }
                                finger = CGPoint(x: min(max(value.location.x / width, 0), 1),
                                                 y: min(max(value.location.y / height, 0), 1))
                                pressed = true
                            }
                            .onEnded { _ in
                                finger = nil
                                pressed = false
                            }
                    )
                    .scaleEffect(pressed ? 0.96 : 1)
                    .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.3), value: pressed)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: finger)
                }
            }
    }
}

/// The solid at one turn. `Animatable`, so a change of `spin` is drawn at every step between, not as a cross-fade of
/// two pictures.
private struct SolidBook: View, Animatable {
    let book: Book
    let cover: UIImage?
    var spin: Double
    var lean: Double
    /// Where the book comes to rest (the box it is fitted in is the resting book's).
    let rest: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(spin, lean) }
        set { spin = newValue.first; lean = newValue.second }
    }

    /// The cloth of the spine, and of the back board and the boards' edges (darker: they face away from the light) —
    /// the jacket's own for a book with no art, as BookMaster's `--cloth`; for a book with art the art's most prominent
    /// colour, the same the front board's spine strip takes (`BoardArt` tells `ptBound` it), so the book is one colour
    /// all round its spine as the flat covers are, the boards' edges a shade darker.
    private var spineCloth: Int {
        guard let cover else { return BookJacket.colour(title: book.title, author: book.author) }
        // the front board is 2:3: art that is not near it is shown whole on its own dimmed copy (`BoardArt`)
        let fills = CoverFit.fills(artWidth: Double(cover.size.width), artHeight: Double(cover.size.height),
                                   boardWidth: 2, boardHeight: 3)
        return (fills ? SpineTone.prominent(of: cover) : SpineTone.shown(whole: cover)) ?? 0x3A2C23
    }
    private var backCloth: Int {
        cover == nil ? BookJacket.colour(title: book.title, author: book.author) : BookJacket.boardEdge(spineCloth)
    }
    /// The cloth the front board is bound in, as a flat cover's (`BookCoverView`): a jacket's own, the default for art.
    private var boundCloth: Int {
        cover == nil ? BookJacket.colour(title: book.title, author: book.author) : BookJacket.defaultCloth
    }

    var body: some View {
        GeometryReader { proxy in
            let placed = BookSolid.fitted(boxWidth: proxy.size.width, boxHeight: proxy.size.height, spin: spin,
                                          rest: rest, lean: lean)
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
            // the solid draws its own page block: the board, with the spine strip a flat cover has beside its art
            CoverArt(book: book, cover: cover).ptBound(cloth: boundCloth, pages: false)
        case .spine:
            // the same spine as the flat cover's (`SpineBand`), seen from the side; its hinge groove is on the board
            SpineBand(tone: spineCloth, groove: false)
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
                    BoardArt(image: cover)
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
