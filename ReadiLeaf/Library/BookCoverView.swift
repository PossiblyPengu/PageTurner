import SwiftUI

/// A book's cover — the real art when there is some, otherwise a designed
/// jacket in a colour chosen from the title so the shelf isn't a wall of one
/// gradient — bound as a book (`ptBound`: nearly square corners, the spine and
/// hinge, the page block past the fore-edge), as BookMaster draws its covers.
/// What the book is (an audiobook, a download, a file missing) hangs over
/// the art as a short ribbon from the head (`BookRibbon`), and where the
/// reader is a vine growing along its foot (`BookVine`) — never glass or a bar of fill. The one big cover on a screen is
/// `BookSolidView`, the same book standing turned in the light.
struct BookCoverView: View {
    let book: Book
    let cover: UIImage?
    /// nil outside select mode; true/false draws the tick.
    var selected: Bool?
    /// A book from Google Drive that has not come down (or is on its way): nil for any other.
    var cloud: DriveDownloads.Badge?
    /// The book's file has gone from the device.
    var missing = false
    /// A PDF that has a text version.
    var hasTextVersion = false
    /// Whether the cover carries its marks (its ribbons and the vine at its place): off where the facts are
    /// said beside it (a list row, a sheet, a finished book).
    var showsRibbons = true

    var body: some View {
        // The 2:3 box is a clear base and the art an overlay on it: an overlay never changes its
        // base's size, so a PDF's or a comic's cover (not exactly 2:3) can't make the cell wider than its neighbours:
        // `BoardArt` crops only a jacket's trim and shows any other shape whole, on its own blurred colour.
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                if let cover {
                    BoardArt(image: cover)
                } else {
                    jacket
                }
            }
            // a book, not a picture: its corners, spine and hinge, and its pages past the fore-edge — the boards' edges
            // in the jacket's cloth, or the dark default under art
            .ptBound(cloth: cover == nil ? BookJacket.colour(title: book.title, author: book.author) : BookJacket.defaultCloth)
            // a cover is artwork with a fixed shape: its lettering doesn't grow with the text size
            .dynamicTypeSize(...DynamicTypeSize.large)
            .overlay {
                if showsRibbons { ribbons }
            }
            .overlay(alignment: .topTrailing) {
                if let selected {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? Color.ptAccent : Color.white)
                        // ticked, the circle fills with a bounce
                        .ptSymbolSwap(on: selected)
                        .ptSymbolBounce(on: selected)
                        .background(Circle().fill(Color.black.opacity(selected ? 0 : 0.25)))
                        .padding(6)
                }
            }
            // sitting on the shelf: a tight shadow where it touches and a soft one under it
            .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1)
            .shadow(color: .black.opacity(0.16), radius: 9, y: 6)
            .accessibilityHidden(true)
    }

    /// A cloth-bound jacket for a book with no art — `JacketView`.
    private var jacket: some View { JacketView(title: book.title, author: book.author) }

    /// How far through the book the reader is, 0…1; nil for one not started.
    private var progress: Double? {
        guard let p = book.progression, p.isFinite, p > 0 else { return nil }
        return min(max(p, 0), 1)
    }

    /// Read or heard through — the vine is fully grown and ends in a white bloom.
    private var finished: Bool { (book.progression ?? 0) >= BulkStatus.finishedMargin }

    /// The marks on the cover. From the book's head, past the spine strip, a short ribbon for each thing the
    /// book is — a download in Google Drive (its ring the progress), a file missing, a text version, an
    /// audiobook and set aside — in the poured leaf green, or a quiet, amber or brick ribbon for the reader's
    /// own mark, one that needs a look or one that failed. Along the foot, a vine grows from the spine as far as
    /// the reader is through the book (`BookVine`), putting out small alternating leaves and, finished, a white
    /// bloom at its tip. A ribbon is never a bar of fill, the vine never a straight track and no mark is glass:
    /// the art stays whole but for what one hangs over.
    private var ribbons: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let tab = max(12, min(16, w * 0.095))
            let tabHeight = tab * 1.65
            let gap = max(3, tab * 0.3)
            ZStack(alignment: .topLeading) {
                HStack(alignment: .top, spacing: gap) {
                    if let cloud {
                        CloudRibbon(badge: cloud, width: tab, height: tabHeight)
                    }
                    if missing {
                        // a file removed to free the space is not a fault: a quiet ribbon, not the warning
                        BookRibbon(width: tab, height: tabHeight, tint: book.fileRemoved ? .quiet : .warning,
                                   label: book.fileRemoved ? "File removed" : "File missing") {
                            Image(systemName: book.fileRemoved ? "archivebox" : "exclamationmark.triangle.fill")
                        }
                    }
                    if hasTextVersion {
                        BookRibbon(width: tab, height: tabHeight, tint: .leaf, label: "Has a text version") {
                            Image(systemName: "doc.plaintext")
                        }
                    }
                    if book.isAudio {
                        BookRibbon(width: tab, height: tabHeight, tint: .leaf, label: "Audiobook") {
                            Image(systemName: "headphones")
                        }
                    }
                    if book.setAside {
                        // set aside is the reader's own mark, not a fault: a quiet ribbon (`SetAside`)
                        BookRibbon(width: tab, height: tabHeight, tint: .quiet, label: "Set aside") {
                            Image(systemName: "book.closed")
                        }
                    }
                }
                .frame(width: w, height: h, alignment: .topLeading)
                .padding(.leading, w * 0.06 + gap)
                if let progress { BookVine(progress: progress, width: w, height: h, finished: finished) }
            }
        }
        .allowsHitTesting(false)
    }

    /// Book cloth: oxblood, forest, navy, ochre… chosen from the book's title and author, so the same
    /// book always gets the same one and a shelf of plain jackets is a shelf of bound books, not a wall
    /// of one hue. The colours and the hash are `BookJacket`'s, the same as BookMaster's
    /// (`src/lib/cloth.ts`), so a book that has no art is one colour here and on BookMaster's pages.
    static func colour(for title: String, author: String) -> Color {
        Color(rgb: BookJacket.colour(title: title, author: author))
    }

    /// The colour a book's pages take on — its cover's, or its jacket's when it has no art.
    static func tint(for book: Book, cover: UIImage?) -> Color {
        if let average = cover?.averageColor { return Color(average) }
        return colour(for: book.title, author: book.author)
    }
}

/// The cloth a book with no art is bound in: its colour from title and author, a ruled frame, the title in serif and the author
/// in small capitals. Lettering is sized to what it is given, so a thumbnail is as tidy as a big one — and a search result, a
/// catalogue entry or a finished book without art looks as bound as one on the shelf.
struct JacketView: View {
    let title: String
    let author: String

    var body: some View {
        let base = BookCoverView.colour(for: title, author: author)
        return GeometryReader { proxy in
            let w = proxy.size.width
            ZStack {
                base
                LinearGradient(colors: [.white.opacity(0.10), .black.opacity(0.24)], startPoint: .top, endPoint: .bottom)
                RoundedRectangle(cornerRadius: max(1, w * 0.02), style: .continuous)
                    .strokeBorder(.white.opacity(0.24), lineWidth: max(0.5, w * 0.007))
                    .padding(w * 0.07)
                VStack(spacing: w * 0.06) {
                    Text(title)
                        .font(.system(size: max(7, w * 0.125), weight: .semibold, design: .serif))
                        .multilineTextAlignment(.center)
                        .lineLimit(5)
                        .minimumScaleFactor(0.7)
                    if !author.isEmpty, w >= 60 {
                        Capsule().fill(.white.opacity(0.5)).frame(width: w * 0.2, height: max(0.5, w * 0.008))
                        Text(author.uppercased())
                            .font(.system(size: max(5.5, w * 0.066), weight: .medium, design: .serif))
                            .tracking(w * 0.008)
                            .opacity(0.88)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, w * 0.15)
                .padding(.vertical, w * 0.16)
            }
        }
    }
}

/// A ribbon's shape: from the book's head straight down, its sides parallel, and its foot cut to a point — the
/// ribbon a book's marks hang from, wound at the head and cut to a point at its foot.
struct BookmarkRibbon: Shape {
    /// How deep the point at its foot is.
    var notch: CGFloat = 4

    func path(in rect: CGRect) -> Path {
        let n = min(max(notch, 0), rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - n))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - n))
        path.closeSubpath()
        return path
    }
}

/// What colour a cover's ribbon is: the app's poured leaf green (`ptGem`) for what the book is (an audiobook, a text
/// version, a download in Drive), quiet muted for the reader's own mark or one waiting, amber for a file that needs a
/// look, and brick for one that failed. The ink on it is `ptOnAccent` — white on the gem in the lit room, dark on the
/// lighter gem and on the other colours in the dark one.
enum RibbonTint {
    case leaf, quiet, warning, danger

    var fill: AnyShapeStyle {
        switch self {
        case .leaf: return AnyShapeStyle(LinearGradient.ptGem)
        case .quiet: return AnyShapeStyle(Color.ptMuted)
        case .warning: return AnyShapeStyle(Color.ptWarning)
        case .danger: return AnyShapeStyle(Color.ptDanger)
        }
    }
}

/// A ribbon hanging from the book's head (`BookCoverView`'s ribbons): a strip of the gem pour (or of its tint's
/// quieter colour), rolled with a dark seam at either side and a light down it, cut to a point at its foot, and casting
/// a shadow on the cover so it stands off the art — and, for a mark, its glyph in ink on it.
struct BookRibbon<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    var tint: RibbonTint = .leaf
    /// What VoiceOver calls the mark; nil for a ribbon that says nothing of its own.
    var label: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        let notch = width * 0.42
        let shape = BookmarkRibbon(notch: notch)
        ZStack {
            shape.fill(tint.fill)
            // the ribbon's roll, as the spine's: darker where it turns away at either side, a light down it
            shape.fill(LinearGradient(stops: [
                .init(color: .black.opacity(0.3), location: 0),
                .init(color: .white.opacity(0.16), location: 0.3),
                .init(color: .clear, location: 0.55),
                .init(color: .black.opacity(0.26), location: 1),
            ], startPoint: .leading, endPoint: .trailing))
            content()
                .font(.system(size: width * 0.62, weight: .bold))
                .foregroundStyle(Color.ptOnAccent)
                .frame(width: width, height: height - notch, alignment: .center)
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.34), radius: 2, x: 0.5, y: 2)
        .accessibilityLabel(label ?? "")
        .accessibilityHidden(label == nil)
    }
}

/// What a ribbon on the cover says about a Drive book that is not on the phone: waiting to be downloaded, coming
/// down, or stuck — a short ribbon hanging from the head, the ring of its progress in its ink.
struct CloudRibbon: View {
    let badge: DriveDownloads.Badge
    var width: CGFloat = 13
    var height: CGFloat = 22

    var body: some View {
        switch badge {
        case .available:
            BookRibbon(width: width, height: height, tint: .leaf, label: "In Google Drive, not downloaded") {
                Image(systemName: "icloud.and.arrow.down")
            }
        case .waiting:
            BookRibbon(width: width, height: height, tint: .quiet, label: "Waiting to download") {
                Image(systemName: "hourglass")
            }
        case let .downloading(fraction):
            BookRibbon(width: width, height: height, tint: .leaf,
                       label: fraction.map { "Downloading, \(Int(($0 * 100).rounded())) percent" } ?? "Downloading") {
                ring(fraction)
            }
        case .failed:
            BookRibbon(width: width, height: height, tint: .danger, label: "Download failed") {
                Image(systemName: "exclamationmark.triangle.fill")
            }
        }
    }

    @ViewBuilder
    private func ring(_ fraction: Double?) -> some View {
        if let fraction {
            let size = width * 0.68
            ZStack {
                Circle().stroke(Color.ptOnAccent.opacity(0.3), lineWidth: 1.6)
                Circle()
                    .trim(from: 0, to: max(0.05, fraction))
                    .stroke(Color.ptOnAccent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down").font(.system(size: width * 0.42, weight: .heavy))
            }
            .frame(width: size, height: size)
        } else {
            ProgressView().controlSize(.mini).tint(Color.ptOnAccent)
        }
    }
}

private struct VineCurve {
    let start: CGPoint
    let control1: CGPoint
    let control2: CGPoint
    let end: CGPoint
}

/// The vine's stem: two shallow bends across the foot of the cover, never a straight progress track.
struct BookVineStem: Shape {
    func path(in rect: CGRect) -> Path {
        let curves = Self.curves(in: rect)
        var path = Path()
        path.move(to: curves[0].start)
        for curve in curves {
            path.addCurve(to: curve.end, control1: curve.control1, control2: curve.control2)
        }
        return path
    }

    /// A point on the stem and its direction, for attaching a leaf by the foot of its stalk.
    static func frame(at progress: Double, in rect: CGRect) -> (point: CGPoint, tangent: CGPoint) {
        let curves = Self.curves(in: rect)
        let first = progress <= 0.5
        let curve = curves[first ? 0 : 1]
        let t = CGFloat(first ? progress * 2 : (progress - 0.5) * 2)
        let u = 1 - t
        func value(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d
        }
        func slope(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            3 * u * u * (b - a) + 6 * u * t * (c - b) + 3 * t * t * (d - c)
        }
        return (
            CGPoint(x: value(curve.start.x, curve.control1.x, curve.control2.x, curve.end.x),
                    y: value(curve.start.y, curve.control1.y, curve.control2.y, curve.end.y)),
            CGPoint(x: slope(curve.start.x, curve.control1.x, curve.control2.x, curve.end.x),
                    y: slope(curve.start.y, curve.control1.y, curve.control2.y, curve.end.y))
        )
    }

    private static func curves(in rect: CGRect) -> [VineCurve] {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        return [
            VineCurve(start: point(0, 0.64), control1: point(0.18, 0.12),
                      control2: point(0.34, 0.98), end: point(0.52, 0.53)),
            VineCurve(start: point(0.52, 0.53), control1: point(0.69, 0.08),
                      control2: point(0.82, 0.82), end: point(1, 0.30)),
        ]
    }
}

private struct VineShoot: Identifiable {
    let at: Double
    let side: Double
    var id: Double { at }
}

/// How far a book has been read, grown as a vine along the foot of its cover: the stem follows two shallow bends
/// from the spine and small alternating leaves open as it reaches them; a finished book ends in a white bloom.
/// Organic rather than a filled bar, and low enough to leave the cover's title and art alone.
struct BookVine: View {
    let progress: Double
    let width: CGFloat
    let height: CGFloat
    /// Read or heard through: the stem is at its end and wears the bloom.
    var finished = false

    var body: some View {
        let progress = min(max(self.progress, 0), 1)
        let bandHeight = max(14, width * 0.13)
        let rect = CGRect(x: width * 0.10, y: height - max(5, width * 0.05) - bandHeight,
                          width: width * 0.82, height: bandHeight)
        let stem = BookVineStem().path(in: rect)
        let stemWidth = max(1.2, width * 0.012)
        let shoots = [
            VineShoot(at: 0.17, side: -1), VineShoot(at: 0.38, side: 1),
            VineShoot(at: 0.61, side: -1), VineShoot(at: 0.83, side: 1),
        ]
        ZStack {
            // A dark edge keeps the fine stem legible over pale and busy jackets alike.
            stem.trim(from: 0, to: progress)
                .stroke(Color.black.opacity(0.3),
                        style: StrokeStyle(lineWidth: stemWidth + 1.4, lineCap: .round, lineJoin: .round))
            stem.trim(from: 0, to: progress)
                .stroke(LinearGradient.ptGem,
                        style: StrokeStyle(lineWidth: stemWidth, lineCap: .round, lineJoin: .round))
            ForEach(shoots) { shoot in
                if progress > shoot.at - 0.05 {
                    leaf(shoot, in: rect, progress: progress)
                }
            }
            if finished { bloom(in: rect) }
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.34), radius: 1.5, x: 0.5, y: 1)
        .accessibilityLabel(finished ? "Finished" : "\(Int((progress * 100).rounded())) percent read")
    }

    private func leaf(_ shoot: VineShoot, in rect: CGRect, progress: Double) -> some View {
        let growth = min(max((progress - shoot.at) / 0.05 + 1, 0), 1)
        let leafWidth = max(5, width * 0.045) * CGFloat(growth)
        let leafHeight = leafWidth * 1.45
        let attachment = BookVineStem.frame(at: shoot.at, in: rect)
        let lean = atan2(attachment.tangent.y, attachment.tangent.x) * 0.25
        let angle = CGFloat(shoot.side * 0.82) + lean
        // BookmarkLeaf's stalk is at the bottom centre; put that point on the vine after turning the leaf.
        let centre = CGPoint(x: attachment.point.x + sin(angle) * leafHeight / 2,
                             y: attachment.point.y - cos(angle) * leafHeight / 2)
        return VineLeaf(width: leafWidth, height: leafHeight)
            .rotationEffect(.radians(Double(angle)))
            .opacity(growth)
            .position(centre)
    }

    /// A white bloom on the stem's end when the book is finished, kept inside the cover's foot.
    private func bloom(in rect: CGRect) -> some View {
        let size = max(10, width * 0.095)
        let tip = BookVineStem.frame(at: 1, in: rect)
        let centre = CGPoint(x: min(tip.point.x - size * 0.35, width - size * 0.55),
                             y: max(size * 0.55, tip.point.y - size * 0.1))
        return VineBloom(size: size).position(centre)
    }
}

/// A petal of the vine's bloom: narrow at the flower's middle and swelling to a soft point at its head.
struct BloomPetal: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.minY),
                      control1: CGPoint(x: rect.minX - w * 0.08, y: rect.maxY - h * 0.62),
                      control2: CGPoint(x: rect.minX + w * 0.12, y: rect.minY + h * 0.06))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX - w * 0.12, y: rect.minY + h * 0.06),
                      control2: CGPoint(x: rect.maxX + w * 0.08, y: rect.maxY - h * 0.62))
        path.closeSubpath()
        return path
    }
}

/// The small white flower a finished book's vine ends in — and the one a finished book's bookcase spine wears at its
/// foot: five white petals rolled as the leaves are, a warm gold heart, and the same shadow that lifts the vine off the
/// cover.
struct VineBloom: View {
    let size: CGFloat

    var body: some View {
        let petals = 5
        let petalWidth = size * 0.42
        let petalHeight = size * 0.5
        ZStack {
            ForEach(0..<petals, id: \.self) { i in
                BloomPetal()
                    .fill(LinearGradient(stops: [
                        .init(color: .white, location: 0),
                        .init(color: Color(rgb: 0xF3F6EE), location: 0.55),
                        .init(color: Color(rgb: 0xCBD8C4), location: 1),
                    ], startPoint: .leading, endPoint: .trailing))
                    .frame(width: petalWidth, height: petalHeight)
                    .frame(width: size, height: size / 2, alignment: .bottom)
                    .frame(width: size, height: size, alignment: .top)
                    .rotationEffect(.degrees(Double(i) * 360 / Double(petals)))
            }
            Circle()
                .fill(LinearGradient(colors: [Color(rgb: 0xF0D27D), Color(rgb: 0xB98F2F)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size * 0.28, height: size * 0.28)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.34), radius: 1.6, x: 0.5, y: 1)
    }
}

/// A leaf's shape: its stalk at the foot and its blade swelling out either side to a point at the head.
struct BookmarkLeaf: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let stem = h * 0.14
        let stalk = w * 0.12
        let base = rect.maxY - stem
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - stalk / 2, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX - stalk / 2, y: base))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.minY),
                      control1: CGPoint(x: rect.midX - w * 0.66, y: rect.maxY - h * 0.34),
                      control2: CGPoint(x: rect.midX - w * 0.5, y: rect.minY + h * 0.2))
        path.addCurve(to: CGPoint(x: rect.midX + stalk / 2, y: base),
                      control1: CGPoint(x: rect.midX + w * 0.5, y: rect.minY + h * 0.2),
                      control2: CGPoint(x: rect.midX + w * 0.66, y: rect.maxY - h * 0.34))
        path.addLine(to: CGPoint(x: rect.midX + stalk / 2, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// One small leaf on the vine, with the same poured green and rolled light as the cover's ribbons.
private struct VineLeaf: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let shape = BookmarkLeaf()
        ZStack {
            shape.fill(LinearGradient.ptGem)
            shape.fill(LinearGradient(stops: [
                .init(color: .black.opacity(0.26), location: 0),
                .init(color: .white.opacity(0.18), location: 0.3),
                .init(color: .clear, location: 0.58),
                .init(color: .black.opacity(0.22), location: 1),
            ], startPoint: .leading, endPoint: .trailing))
            Path { path in
                path.move(to: CGPoint(x: width / 2, y: height * 0.92))
                path.addQuadCurve(to: CGPoint(x: width / 2, y: height * 0.14),
                                  control: CGPoint(x: width * 0.56, y: height * 0.5))
            }
            .stroke(Color.ptOnAccent.opacity(0.5),
                    style: StrokeStyle(lineWidth: max(0.55, width * 0.07), lineCap: .round))
        }
        .frame(width: width, height: height)
    }
}

/// The cover grid shared by the library and search — a wall of covers, one book per line, or a bookcase of spines.
/// The tap, the menu and the confirms are the same whichever shape the layout takes.
struct BookGrid: View {
    let books: [Book]
    /// Set in select mode: taps tick books instead of opening them.
    var selection: Binding<Set<UUID>>?
    /// Covers, list rows or bookcase spines.
    var layout: LibraryLayout = .covers
    /// True on the library's wall, where a cover can be lifted off and dropped on a shelf chip to file it.
    var dragsToShelves = false
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    private let downloads = DriveDownloads.shared
    /// Starting over throws the place away, so it asks first.
    @State private var restarting: Book?
    /// Back to "want to read" forgets the place too, so it asks first.
    @State private var wantToRead: Book?
    /// The book whose removal is being asked about — over its own cover (`BookCellDialogs`).
    @State private var removing: Book?
    /// Where each cover on screen sits, in screen points, kept as the shelf scrolls. A plain class held in `@State`: it is
    /// written as covers move and read only when one is tapped, so nothing is drawn again for it.
    @State private var covers = CoverFrames()
    /// The book pulled out of the bookcase, lying face up under its shelf.
    @State private var pulledOut: UUID?
    /// How wide the bookcase is, so it can cut the books into shelves that fit.
    @State private var shelfWidth: CGFloat = 0

    /// Wider cells at accessibility sizes, so titles under the covers have room. Every cell is aligned to the top of
    /// its row: the covers on a row sit on one line, however long each book's name is — centred, a one-line title
    /// lifted its whole cell and the shelf came out ragged.
    private var columns: [GridItem] {
        typeSize.isAccessibilitySize
            ? [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14, alignment: .top)]
            : [GridItem(.adaptive(minimum: 108, maximum: 168), spacing: 14, alignment: .top)]
    }

    var body: some View {
        let textVersions = library.pdfsWithTextVersions
        return Group {
            switch layout {
            case .list:
                LazyVStack(spacing: 0) {
                    ForEach(books) { bookCell($0, hasTextVersion: textVersions.contains($0.id)) }
                }
            case .bookcase:
                bookcase(books)
            case .covers:
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(books) { bookCell($0, hasTextVersion: textVersions.contains($0.id)) }
                }
            }
        }
        // filtering, sorting, adding and removing glide; ticking a book in select mode eases
        .ptAnimation(.smooth(duration: 0.35), value: books.map(\.id))
        .ptAnimation(.snappy(duration: 0.2), value: selection?.wrappedValue)
        .sensoryFeedback(.selection, trigger: selection?.wrappedValue)
        .onChange(of: selection != nil) { _, selecting in
            if selecting { pulledOut = nil }
        }
    }

    /// One book, whichever shape the list takes — the tap, the menu and what it
    /// says to VoiceOver are the same either way.
    private func bookCell(_ book: Book, hasTextVersion: Bool) -> some View {
        let cloud = downloads.badge(for: book.id, inCloud: library.inCloud.contains(book.id))
        return Button {
            if let selection {
                toggle(book.id, in: selection)
            } else {
                // tapping a book opens its page, where Read… opens it
                router.detail = book
            }
        } label: {
            if layout == .list {
                listRow(book, cloud: cloud, hasTextVersion: hasTextVersion)
            } else {
                gridCell(book, cloud: cloud, hasTextVersion: hasTextVersion)
            }
        }
        .buttonStyle(CoverPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(for: book))
        .accessibilityAddTraits(selection?.wrappedValue.contains(book.id) == true ? .isSelected : [])
        .accessibilityHint(selection == nil ? (library.inCloud.contains(book.id) ? "Shows the book’s page, where it can be downloaded" : "Shows the book’s page, where it can be opened")
            : (selection?.wrappedValue.contains(book.id) == true ? "Double tap to deselect" : "Double tap to select"))
        .contextMenu { bookMenu(book) }
        // lifted off the wall and dropped on a shelf chip: the book's id is what travels (LibraryView files it)
        .modifier(BookDrag(book: book, enabled: dragsToShelves && selection == nil))
        // its dialogs over this cover, not the middle of the screen
        .modifier(BookCellDialogs(book: book, restarting: $restarting, wantToRead: $wantToRead, removing: $removing))
    }

    // MARK: Bookcase

    /// The books standing as spines on paper shelves. A tap pulls a spine out under its shelf with its cover, title
    /// and Read; a tap on the pulled book, or on its spine again, opens it. Taps tick while selecting.
    private func bookcase(_ books: [Book]) -> some View {
        let rows = shelfWidth > 0 ? bookcaseRows(books, width: shelfWidth) : []
        return VStack(alignment: .leading, spacing: 26) {
            if rows.isEmpty {
                Color.clear.frame(height: 120)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(row) { book in bookcaseSpine(book) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        BookcaseShelf()
                        if selection == nil, let pulled = row.first(where: { $0.id == pulledOut }) {
                            bookcasePullout(pulled)
                                .padding(.top, 12)
                                .transition(.asymmetric(
                                    insertion: .move(edge: .top).combined(with: .opacity),
                                    removal: .opacity))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if width > 0, abs(width - shelfWidth) > 0.5 { shelfWidth = width }
        }
        .ptAnimation(.spring(duration: 0.4, bounce: 0.12), value: pulledOut)
    }

    /// One spine on a bookcase shelf: a tap pulls it out, a second tap opens it, and select mode ticks it.
    private func bookcaseSpine(_ book: Book) -> some View {
        let open = pulledOut == book.id && selection == nil
        return Button {
            if let selection {
                toggle(book.id, in: selection)
            } else if open {
                // tapping a book opens its page, where its Read button opens it
                router.detail = book
            } else {
                pulledOut = book.id
            }
        } label: {
            BookSpine(book: book, tone: bookSpineTone(book), width: spineWidth(book), height: 148,
                      inCloud: library.inCloud.contains(book.id),
                      removed: library.hasNoFile(book) && book.fileRemoved,
                      selected: selection?.wrappedValue.contains(book.id) == true)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: book))
        .accessibilityAddTraits(selection?.wrappedValue.contains(book.id) == true ? .isSelected : [])
        .accessibilityHint(selection == nil ? (open ? "Shows the book’s page" : "Shows the book’s cover")
            : (selection?.wrappedValue.contains(book.id) == true ? "Double tap to deselect" : "Double tap to select"))
        .contextMenu { bookMenu(book) }
        .modifier(BookDrag(book: book, enabled: dragsToShelves && selection == nil))
        .modifier(BookCellDialogs(book: book, restarting: $restarting, wantToRead: $wantToRead, removing: $removing))
    }

    /// The pulled-out book under its shelf.
    private func bookcasePullout(_ book: Book) -> some View {
        let act = pulloutAction(book)
        return BookcasePullout(book: book, cover: library.coverThumbnail(for: book, maxPixels: 320),
                               action: act.label, symbol: act.symbol,
                               info: { router.detail = book },
                               open: { router.open(book, library: library) })
        .contextMenu { bookMenu(book) }
    }

    /// The colour a book's spine is bound in: its cover's most prominent colour, or its jacket's cloth.
    private func bookSpineTone(_ book: Book) -> Int {
        if let cover = library.coverThumbnail(for: book, maxPixels: 160),
           let tone = SpineTone.prominent(of: cover) { return tone }
        return BookJacket.colour(title: book.title, author: book.author)
    }

    /// How thick a spine is: more pages make a thicker book; a book without print pages gets a steady small girth
    /// from its title so a shelf of audiobooks is not a row of identical strips.
    private func spineWidth(_ book: Book) -> CGFloat {
        let pages = book.pages ?? 0
        let girth = pages > 0 ? min(10, CGFloat(pages) / 60) : CGFloat(Self.stableHash(book.title) % 5)
        return 26 + girth
    }

    /// The books, in order, cut into the shelves that fit the width: each spine and a small gap between them.
    private func bookcaseRows(_ books: [Book], width: CGFloat) -> [[Book]] {
        let gap: CGFloat = 3
        let room = max(0, width - 8)
        var rows: [[Book]] = []
        var row: [Book] = []
        var used: CGFloat = 0
        for book in books {
            let w = spineWidth(book)
            if !row.isEmpty, used + gap + w > room {
                rows.append(row)
                row = [book]
                used = w
            } else {
                if !row.isEmpty { used += gap }
                row.append(book)
                used += w
            }
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    private static func stableHash(_ text: String) -> Int {
        text.utf16.reduce(0) { ($0 &* 31 &+ Int($1)) & 0x7FFF_FFFF }
    }

    /// What the pullout's one button says and shows: Read, Listen for an audiobook, or Download for a book still
    /// in Google Drive.
    private func pulloutAction(_ book: Book) -> (label: String, symbol: String) {
        if library.inCloud.contains(book.id) { return ("Download", "icloud.and.arrow.down") }
        if book.isAudio { return ("Listen", "headphones") }
        return ("Read", "book")
    }

    private func toggle(_ id: UUID, in selection: Binding<Set<UUID>>) {
        if selection.wrappedValue.contains(id) { selection.wrappedValue.remove(id) }
        else { selection.wrappedValue.insert(id) }
    }

    private var ticked: Bool { selection != nil }

    private func gridCell(_ book: Book, cloud: DriveDownloads.Badge?, hasTextVersion: Bool) -> some View {
        // the art on disk, if this book has any: a generated jacket is not art
        let cover = library.coverThumbnail(for: book, maxPixels: 640)
        return VStack(alignment: .leading, spacing: 6) {
            BookCoverView(
                book: book, cover: cover,
                selected: selection.map { $0.wrappedValue.contains(book.id) },
                cloud: cloud,
                missing: library.hasNoFile(book),
                hasTextVersion: hasTextVersion)
                // the book's page grows out of this cover, and goes back into it (iOS 18)
                .ptZoomSource(book.id)
                // and the book itself opens from it — off the shelf while it does (`BookOpeningLayer` draws it)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { covers[book.id] = $0 }
                .opacity(router.opening?.book.id == book.id ? 0 : 1)
            // a real jacket has no name printed on it, so the name goes under the cover where it always reads; a
            // generated jacket already names its book, and is not made to say it twice
            if cover != nil { coverName(book) }
            // the ribbon on the cover says it is coming; this says how far
            switch cloud {
            case let .downloading(fraction)?:
                Text(fraction.map { "Downloading \(Int(($0 * 100).rounded()))%" } ?? "Downloading…")
                    .font(.ptFolio(.caption2))
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(1)
            case .failed?:
                Text("Download failed")
                    .font(.caption2)
                    .foregroundStyle(Color.ptDanger)
                    .lineLimit(1)
            case .waiting?:
                Text("Waiting…")
                    .font(.ptFolio(.caption2))
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(1)
            default:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // the shelf comes up to meet the reader as it scrolls into view
        .ptScrollReveal()
    }

    /// The book's name under its own art, in quiet type — where it always reads, on light jackets and dark alike.
    /// (Over the picture it was unreadable: white type on a pale jacket is no title at all.)
    private func coverName(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(book.title)
                .font(.ptSerif(.footnote))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
            Text(book.author.isEmpty ? (book.series ?? "") : book.author)
                .font(.caption2)
                .lineLimit(1, reservesSpace: true)
                .foregroundStyle(Color.ptMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The row for list style: a small cover, the title, and the facts the grid keeps
    /// as cover marks — progress, audio, cloud — as marks beside it.
    private func listRow(_ book: Book, cloud: DriveDownloads.Badge?, hasTextVersion: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .topTrailing) {
                BookCoverView(
                    book: book, cover: library.coverThumbnail(for: book, maxPixels: 128), showsRibbons: false)
                    .ptZoomSource(book.id)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { covers[book.id] = $0 }
                    .opacity(router.opening?.book.id == book.id ? 0 : 1)
                if let selection {
                    Image(systemName: selection.wrappedValue.contains(book.id) ? "checkmark.circle.fill" : "circle")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(selection.wrappedValue.contains(book.id) ? Color.ptAccent : Color.white)
                        .background(Circle().fill(Color.black.opacity(selection.wrappedValue.contains(book.id) ? 0 : 0.3)))
                        .padding(3)
                }
            }
            .frame(width: 40, height: 60)

            VStack(alignment: .leading, spacing: 3) {
                Text(book.title)
                    .font(.ptSerif(.subheadline))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                Text(book.author.isEmpty ? (book.series ?? "") : book.author)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if book.isAudio {
                        Image(systemName: "headphones").foregroundStyle(Color.ptMuted)
                    }
                    if book.setAside {
                        Image(systemName: "book.closed").foregroundStyle(Color.ptMuted)
                    }
                    if library.hasNoFile(book) {
                        Image(systemName: book.fileRemoved ? "archivebox" : "exclamationmark.triangle.fill")
                            .foregroundStyle(book.fileRemoved ? Color.ptMuted : Color.ptWarning)
                    }
                    switch cloud {
                    case let .downloading(fraction)?:
                        Text(fraction.map { "Downloading \(Int(($0 * 100).rounded()))%" } ?? "Downloading…")
                            .monospacedDigit()
                    case .failed?:
                        Text("Download failed").foregroundStyle(Color.ptDanger)
                    case .waiting?:
                        Text("Waiting…").foregroundStyle(Color.ptMuted)
                    case .available?:
                        Image(systemName: "icloud.and.arrow.down").foregroundStyle(Color.ptMuted)
                    default:
                        EmptyView()
                    }
                    if hasTextVersion {
                        Image(systemName: "doc.plaintext").foregroundStyle(Color.ptMuted)
                    }
                }
                .font(.caption2)
            }
            Spacer(minLength: 4)
            if let p = book.progression, p > 0 {
                Text("\(Int((p * 100).rounded()))%")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.ptMuted)
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Divider().padding(.leading, 52)
        }
    }

    /// The hold-menu on a book — shelved while ticking. Five things: open it, where it stands, its shelves, its
    /// page, and removing it (one item: the root's dialog offers what removing can mean for this book).
    @ViewBuilder
    private func bookMenu(_ book: Book) -> some View {
        if !ticked {
            if library.inCloud.contains(book.id) {
                // on its way or waiting its turn: called off from here
                if downloads.isRunning(book.id) || downloads.isWaiting(book.id) {
                    Button { downloads.cancel(book.id) } label: {
                        Label("Cancel Download", systemImage: "xmark.circle")
                    }
                } else {
                    Button { downloads.start(book, library: library) } label: {
                        Label("Download", systemImage: "icloud.and.arrow.down")
                    }
                }
            } else {
                Button { router.open(book, library: library) } label: {
                    Label(book.isAudio ? "Play" : "Read", systemImage: book.isAudio ? "play.fill" : "book.fill")
                }
            }
            if book.isAudio, !library.inCloud.contains(book.id) {
                // line it up: played next, or at the end of the queue
                Button { AudioQueue.shared.add(book.id, next: true) } label: {
                    Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Button { AudioQueue.shared.add(book.id, next: false) } label: {
                    Label("Add to Queue", systemImage: "text.badge.plus")
                }
            }
            Menu {
                statusChoices(book)
            } label: {
                Label("Status", systemImage: "checkmark.circle")
            }
            Button { router.openShelves([book.id]) } label: {
                Label("Shelves…", systemImage: "books.vertical")
            }
            Button { router.detail = book } label: {
                Label("Book Info", systemImage: "info.circle")
            }
            // the title, author, cover, series… — straight from the shelf, not only from Book Info
            Button { router.editing = book } label: {
                Label("Edit Details", systemImage: "pencil")
            }
            Divider()
            Button(role: .destructive) { removing = book } label: {
                Label("Remove…", systemImage: "trash")
            }
        }
    }

    /// Where the book stands: finished, back to the start, set aside — or picked up again — and, with BookMaster, want
    /// to read or abandoned.
    @ViewBuilder
    private func statusChoices(_ book: Book) -> some View {
        if (book.progression ?? 0) < 0.995 {
            Button { router.markFinished(book, library: library) } label: {
                Label(book.isAudio ? "Mark as Listened" : "Mark as Finished", systemImage: "checkmark.circle")
            }
        }
        if (book.progression ?? 0) > 0 {
            Button { restarting = book } label: {
                Label(book.isAudio ? "Listen from the Beginning" : "Start from the Beginning", systemImage: "arrow.counterclockwise")
            }
        }
        if SetAside.canSet(book) {
            Button { library.setAside(book.id) } label: {
                Label("Set Aside", systemImage: "book.closed")
            }
        }
        if book.setAside {
            Button { library.pickUp(book.id) } label: {
                Label("Pick It Up Again", systemImage: "book")
            }
        }
        if BookMaster.shared.isLinked {
            if book.bmStatus != BMShelfStatus.wantToRead.rawValue {
                Button {
                    if (book.progression ?? 0) > 0.001 { wantToRead = book }
                    else { BookMaster.shared.moveToShelf(.wantToRead, bookID: book.id, library: library) }
                } label: {
                    Label("Want to Read", systemImage: "bookmark")
                }
            }
            if book.bmStatus != BMShelfStatus.abandoned.rawValue {
                Button { BookMaster.shared.moveToShelf(.abandoned, bookID: book.id, library: library) } label: {
                    Label("Abandoned", systemImage: "pause.circle")
                }
            }
        }
    }

    private func accessibilityLabel(for book: Book) -> String {
        var parts = [book.title]
        if !book.author.isEmpty { parts.append("by \(book.author)") }
        if book.isAudio { parts.append("audiobook") }
        if book.setAside { parts.append("set aside") }
        if let p = book.progression, p > 0 {
            parts.append(p >= BulkStatus.finishedMargin ? "finished" : "\(Int((p * 100).rounded())) percent")
        }
        if library.hasNoFile(book) { parts.append(book.fileRemoved ? "file removed" : "file missing") }
        if library.inCloud.contains(book.id) { parts.append("in Google Drive, not downloaded") }
        return parts.joined(separator: ", ")
    }
}


/// A cover under a finger: it gives a little, lifts off the shelf and throws a deeper shadow, and settles back on
/// release. `configuration.isPressed` is the exact touch state — true while held, false on lift — so a drag that
/// starts a shelf drop ends it too, which a long-press gesture cannot say.
struct CoverPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !reduceMotion
        return configuration.label
            .scaleEffect(pressed ? 0.94 : 1)
            .offset(y: pressed ? -8 : 0)
            .shadow(color: .black.opacity(pressed ? 0.25 : 0.14), radius: pressed ? 12 : 2, y: pressed ? 8 : 2)
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.3), value: pressed)
    }
}

/// Where each cover on screen sits, in screen points, kept as the shelf scrolls. A plain class held in `@State`: it is
/// written as covers move and read only when one is tapped, so nothing is drawn again for it.
final class CoverFrames {
    private var frames: [UUID: CGRect] = [:]

    subscript(id: UUID) -> CGRect? {
        get { frames[id] }
        set { frames[id] = newValue }
    }
}

/// A cover lifted off the wall: the book's id travels, and its jacket comes up under the finger rather than a blank card
/// with a number on it. Only the library's wall offers it (`BookGrid.dragsToShelves`); a book ticked in select mode or a
/// list of search results is not something to pick up.
private struct BookDrag: ViewModifier {
    let book: Book
    let enabled: Bool
    @EnvironmentObject private var library: LibraryStore

    func body(content: Content) -> some View {
        if enabled {
            content.draggable(book.id.uuidString) {
                Group {
                    if let cover = library.coverThumbnail(for: book, maxPixels: 480) {
                        Image(uiImage: cover).resizable().scaledToFill()
                    } else {
                        JacketView(title: book.title, author: book.author)
                    }
                }
                .frame(width: 132, height: 198)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
            }
        } else {
            content
        }
    }
}
