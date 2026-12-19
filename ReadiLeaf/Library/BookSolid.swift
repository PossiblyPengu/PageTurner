import Foundation

/// A book standing on a table, turned on its spine and seen from a little above: the solid BookMaster's big covers
/// are (`.book-solid` in its src/styles/app.css — a front board, the page block set in from the boards, the back board
/// behind them (the whole back), the spine, and the case's edge along the head — front board, spine and back board in
/// one piece, wrapped round the pages as a real cover is; two loose boards' edges read as boards propped beside them). The CSS hands that to the browser's 3D; here each
/// face is projected by hand and drawn as a flat view mapped onto its place (`homography` → SwiftUI's
/// `projectionEffect`), in back-to-front order. Pure, so the Linux checks hold it to its shape.
struct BookSolid: Equatable {
    struct Point: Equatable {
        var x: Double
        var y: Double
    }

    struct Point3: Equatable {
        var x: Double
        var y: Double
        var z: Double
    }

    /// The faces, in the order they are drawn: what is further back first.
    enum Face: String, CaseIterable {
        /// The inside of the back board: the whole back, showing past the pages and above their head.
        case backBoard
        case spine
        /// The page block seen from above.
        case head
        /// The case's edge along the head, seen from above: the front board's, round the spine, and back along the
        /// back board's — a U round the head of the pages (`caseTopOutline`).
        case caseTop
        /// The edges of the back and the front board along the fore-edge.
        case backEdge
        /// The page block's fore-edge.
        case pages
        case frontEdge
        /// The first page inside the book: under the front board until that board begins to swing open.
        case page
        /// The inside of the front board (its endpaper): behind the board until it has swung past edge-on.
        case innerFront
        /// The front board: the cover itself.
        case front
    }

    /// A face as it is drawn flat (`width` × `height`, its leading edge first) and where its corners land on screen:
    /// top-leading, top-trailing, bottom-trailing, bottom-leading.
    struct Projected: Equatable {
        var face: Face
        var width: Double
        var height: Double
        var corners: [Point]
        var visible: Bool
        /// How brightly the light falls on it, 0…1 (`BookSolid.lit`): faces turn toward the light and away from it as
        /// the book turns.
        var light: Double = 1
    }

    /// The book's face, as laid out (points).
    var width: Double
    var height: Double
    /// Degrees it is turned on its spine: negative brings the fore-edge toward the viewer (BookMaster's -30°).
    var spin: Double = -30
    /// Degrees it leans on the horizontal axis (BookMaster's -3°).
    var lean: Double = -3
    /// Degrees the front board has swung open on its hinge at the spine's front edge: 0 shut, 90 straight out
    /// toward the viewer, 180 lying open to the left of the spine.
    var open: Double = 0
    /// The whole book's thickness, one board's, and how far the boards stand proud of the pages — fractions of the
    /// width, as BookMaster's `--t`, `--b` and `--sq`.
    var thickness = 0.15
    var board = 0.012
    var square = 0.01
    /// How far away the viewer stands, in widths (BookMaster's 1100px perspective, over a hero about 220px wide), and
    /// how high, as a fraction of the height measured down from the head (BookMaster's `perspective-origin: 50% -25%`).
    var distance = 5.0
    var eyeHeight = -0.25

    /// Which way the light is, as a unit vector from the book toward it, in the viewer's space (x right, y down, z toward
    /// the viewer): above, to the left, and in front — a window beside a table.
    static let lightDirection: Point3 = {
        let (x, y, z) = (-0.628, -0.523, 0.576)
        let length = (x * x + y * y + z * z).squareRoot()
        return Point3(x: x / length, y: y / length, z: z / length)
    }()

    /// How brightly a face whose outward normal is `normal` (turned, unit) is lit: half-Lambert, so a face turned from
    /// the light is dim and not black, over an ambient floor — 0.35 (away) to 1 (square to the light).
    static func lit(normal: Point3) -> Double {
        let l = lightDirection
        let cosine = max(-1, min(1, normal.x * l.x + normal.y * l.y + normal.z * l.z))
        return 0.35 + 0.65 * (cosine * 0.5 + 0.5)
    }

    /// The shade laid over a face drawn flat to show how its light has changed from where the book rests: a face the
    /// turn has brought toward the light is brightened, one it has turned from is darkened, and one that is as it was is
    /// left as drawn (the faces' own gradients are their light at rest).
    static func relit(now: Double, rest: Double) -> (white: Double, black: Double) {
        let change = now - rest
        return (min(0.35, max(0, change) * 0.9), min(0.5, max(0, -change) * 1.2))
    }

    private var t: Double { thickness * width }
    private var b: Double { board * width }
    private var sq: Double { square * width }

    /// Each face in its own place in the book, before it is turned: its four corners (top-leading, top-trailing,
    /// bottom-trailing, bottom-leading as the face is drawn flat), flat size, and outward normal. x runs right, y down,
    /// z toward the viewer; the front board is at z = +t/2.
    private func layout(_ face: Face) -> (corners: [Point3], width: Double, height: Double, normal: Point3) {
        let w = width, h = height, front = t / 2, inner = t / 2 - b
        switch face {
        case .front:
            return ([.init(x: 0, y: 0, z: front), .init(x: w, y: 0, z: front),
                     .init(x: w, y: h, z: front), .init(x: 0, y: h, z: front)].map(hinged),
                    w, h, hingedNormal(.init(x: 0, y: 0, z: 1)))
        case .innerFront:
            // the back of the front board: the same board, facing the other way (seen once it swings past edge-on)
            return ([.init(x: 0, y: 0, z: front), .init(x: w, y: 0, z: front),
                     .init(x: w, y: h, z: front), .init(x: 0, y: h, z: front)].map(hinged),
                    w, h, hingedNormal(.init(x: 0, y: 0, z: -1)))
        case .page:
            // the first page of the page block, inside the boards: seen once the front board has begun to swing
            let left = b, right = w - sq
            return ([.init(x: left, y: sq, z: inner), .init(x: right, y: sq, z: inner),
                     .init(x: right, y: h - sq, z: inner), .init(x: left, y: h - sq, z: inner)],
                    right - left, h - 2 * sq, .init(x: 0, y: 0, z: 1))
        case .pages:
            // flat, its leading edge is the front of the block: the leaves run top to bottom across it
            let x = w - sq
            return ([.init(x: x, y: sq, z: inner), .init(x: x, y: sq, z: -inner),
                     .init(x: x, y: h - sq, z: -inner), .init(x: x, y: h - sq, z: inner)],
                    2 * inner, h - 2 * sq, .init(x: 1, y: 0, z: 0))
        case .frontEdge:
            let edge = 0.003 * w
            return ([.init(x: w, y: edge, z: front), .init(x: w, y: edge, z: front - b),
                     .init(x: w, y: h - edge, z: front - b), .init(x: w, y: h - edge, z: front)].map(hinged),
                    b, h - 2 * edge, hingedNormal(.init(x: 1, y: 0, z: 0)))
        case .backEdge:
            let edge = 0.003 * w
            let near = -front + b
            return ([.init(x: w, y: edge, z: near), .init(x: w, y: edge, z: near - b),
                     .init(x: w, y: h - edge, z: near - b), .init(x: w, y: h - edge, z: near)],
                    b, h - 2 * edge, .init(x: 1, y: 0, z: 0))
        case .head:
            // flat, its top edge is the back of the block and its bottom the front, under the front board's head; it runs
            // in to the spine
            let left = b, right = w - sq
            return ([.init(x: left, y: sq, z: -inner), .init(x: right, y: sq, z: -inner),
                     .init(x: right, y: sq, z: inner), .init(x: left, y: sq, z: inner)],
                    right - left, 2 * inner, .init(x: 0, y: -1, z: 0))
        case .backBoard:
            return ([.init(x: 0, y: 0, z: -front), .init(x: w, y: 0, z: -front),
                     .init(x: w, y: h, z: -front), .init(x: 0, y: h, z: -front)], w, h, .init(x: 0, y: 0, z: 1))
        case .caseTop:
            // flat, its top edge is the back of the book and its bottom the front, as the head's
            return ([.init(x: 0, y: 0, z: -front), .init(x: w, y: 0, z: -front),
                     .init(x: w, y: 0, z: front), .init(x: 0, y: 0, z: front)], w, t, .init(x: 0, y: -1, z: 0))
        case .spine:
            return ([.init(x: 0, y: 0, z: -front), .init(x: 0, y: 0, z: front),
                     .init(x: 0, y: h, z: front), .init(x: 0, y: h, z: -front)], t, h, .init(x: -1, y: 0, z: 0))
        }
    }

    /// The point swung `open` degrees about the hinge at the spine's front edge (`x = 0`, `z = front`): the front
    /// board's fore-edge comes toward the viewer and round to the left of the spine.
    private func hinged(_ p: Point3) -> Point3 {
        guard open != 0 else { return p }
        let a = open * .pi / 180, f = t / 2, dz = p.z - f
        return Point3(x: p.x * cos(a) - dz * sin(a), y: p.y, z: f + p.x * sin(a) + dz * cos(a))
    }

    /// A direction turned with the front board (no hinge offset).
    private func hingedNormal(_ n: Point3) -> Point3 {
        guard open != 0 else { return n }
        let a = open * .pi / 180
        return Point3(x: n.x * cos(a) - n.z * sin(a), y: n.y, z: n.x * sin(a) + n.z * cos(a))
    }

    /// Turn a point about the book's middle: on the spine's axis first, then the lean — the CSS's
    /// `rotateX(lean) rotateY(spin)`, which applies right to left.
    private func turned(_ p: Point3, about c: Point3 = Point3(x: 0, y: 0, z: 0)) -> Point3 {
        let s = spin * .pi / 180, a = lean * .pi / 180
        let rx = p.x - c.x, ry = p.y - c.y, rz = p.z - c.z
        let x1 = rx * cos(s) + rz * sin(s)
        let z1 = -rx * sin(s) + rz * cos(s)
        let y2 = ry * cos(a) - z1 * sin(a)
        let z2 = ry * sin(a) + z1 * cos(a)
        return Point3(x: x1 + c.x, y: y2 + c.y, z: z2 + c.z)
    }

    private var middle: Point3 { Point3(x: width / 2, y: height / 2, z: 0) }
    private var eye: Point3 { Point3(x: width / 2, y: eyeHeight * height, z: distance * width) }

    /// Where a point of the turned book lands on the screen: the CSS perspective, seen from `eye`.
    private func projected(_ p: Point3) -> Point {
        let d = distance * width
        let k = d / (d - p.z)
        return Point(x: eye.x + (p.x - eye.x) * k, y: eye.y + (p.y - eye.y) * k)
    }

    func project(_ face: Face) -> Projected {
        let laid = layout(face)
        let corners3 = laid.corners.map { turned($0, about: middle) }
        let normal = turned(laid.normal)
        // seen when it faces the eye: from any of its corners, the eye is on its outer side
        let p = corners3[0]
        let toEye = Point3(x: eye.x - p.x, y: eye.y - p.y, z: eye.z - p.z)
        let facing = normal.x * toEye.x + normal.y * toEye.y + normal.z * toEye.z
        return Projected(face: face, width: laid.width, height: laid.height,
                         corners: corners3.map(projected),
                         // the front page is under the front board until that board begins to swing
                         visible: facing > 1e-9 && (face != .page || open > 0),
                         light: Self.lit(normal: normal))
    }

    /// Where the book's base meets the table, on screen: back-leading, back-trailing, front-trailing, front-leading.
    /// The ground shadow is drawn from it, so it turns with the book and is wider the more the book is turned.
    var footprint: [Point] {
        let front = t / 2
        return [Point3(x: 0, y: height, z: -front), Point3(x: width, y: height, z: -front),
                Point3(x: width, y: height, z: front), Point3(x: 0, y: height, z: front)]
            .map { projected(turned($0, about: middle)) }
    }

    /// The faces to draw, back to front.
    var faces: [Projected] { Face.allCases.map(project).filter(\.visible) }

    /// The case's edge along the head as it is drawn flat (`caseTop`, `width` × the book's thickness, the back at the
    /// top): a U open toward the fore-edge — the back board's edge along the top, the spine's down the leading side,
    /// the front board's along the bottom, each a board thick — with the head of the pages showing inside it.
    var caseTopOutline: [Point] {
        let w = width, t = thickness * width, b = board * width
        return [.init(x: 0, y: 0), .init(x: w, y: 0), .init(x: w, y: b), .init(x: b, y: b),
                .init(x: b, y: t - b), .init(x: w, y: t - b), .init(x: w, y: t), .init(x: 0, y: t)]
    }

    /// The smallest box holding every face that shows.
    var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        let points = faces.flatMap(\.corners)
        return (points.map(\.x).min() ?? 0, points.map(\.y).min() ?? 0,
                points.map(\.x).max() ?? width, points.map(\.y).max() ?? height)
    }

    /// The book that stands in a `boxWidth` × `boxHeight` box, turned `spin` degrees, and how far its faces move to
    /// sit there. The face is a 2:3 cover as big as the box allows, made smaller only as far as the book turned to rest
    /// needs, and that resting book is what is centred — so a book turning in (`spin` away from the rest) turns in
    /// place, neither growing nor sliding as it goes. `lean` is how far it leans on the horizontal axis (the resting
    /// book's is BookMaster's -3°); a finger leaning it does not move it in the box either.
    ///
    /// `distance` and `eyeHeight` are how near and how high the viewer stands (the defaults are BookMaster's): nearer
    /// and higher make the fore-edge loom and show more of the head, a stronger sense of a thing with depth.
    static func fitted(boxWidth: Double, boxHeight: Double, spin: Double, rest: Double = -30, lean: Double = -3,
                       distance: Double = 5, eyeHeight: Double = -0.25) -> (solid: BookSolid, dx: Double, dy: Double) {
        guard boxWidth > 0, boxHeight > 0 else { return (BookSolid(width: 0, height: 0, spin: spin), 0, 0) }
        var w = min(boxWidth, boxHeight * 2 / 3)
        let first = BookSolid(width: w, height: w * 1.5, spin: rest, distance: distance, eyeHeight: eyeHeight).bounds
        w *= min(1, boxWidth / (first.maxX - first.minX), boxHeight / (first.maxY - first.minY))
        let resting = BookSolid(width: w, height: w * 1.5, spin: rest, distance: distance, eyeHeight: eyeHeight)
        let b = resting.bounds
        var solid = resting
        solid.spin = spin
        solid.lean = lean
        return (solid, (boxWidth - (b.maxX - b.minX)) / 2 - b.minX, (boxHeight - (b.maxY - b.minY)) / 2 - b.minY)
    }
}

/// The 3×3 map taking a flat `width` × `height` view onto four corners (top-leading, top-trailing, bottom-trailing,
/// bottom-leading), in the row-vector order SwiftUI's `ProjectionTransform` uses:
/// x' = (m11·x + m21·y + m31) / (m13·x + m23·y + m33), and y' the same with m12, m22, m32.
struct Homography: Equatable {
    var m11, m12, m13, m21, m22, m23, m31, m32, m33: Double

    /// Heckbert's square-to-quad, scaled to the flat size. Nil for a face seen exactly edge-on (no area to map).
    init?(width: Double, height: Double, to q: [BookSolid.Point]) {
        guard q.count == 4, width > 0, height > 0 else { return nil }
        let (x0, y0, x1, y1, x2, y2, x3, y3) = (q[0].x, q[0].y, q[1].x, q[1].y, q[2].x, q[2].y, q[3].x, q[3].y)
        let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
        let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
        var g = 0.0, h = 0.0
        if abs(dx3) > 1e-12 || abs(dy3) > 1e-12 {
            let det = dx1 * dy2 - dx2 * dy1
            guard abs(det) > 1e-12 else { return nil }
            g = (dx3 * dy2 - dx2 * dy3) / det
            h = (dx1 * dy3 - dx3 * dy1) / det
        }
        let a = x1 - x0 + g * x1, bb = x3 - x0 + h * x3, c = x0
        let d = y1 - y0 + g * y1, e = y3 - y0 + h * y3, f = y0
        // corners on one line (a face seen exactly edge-on) map the face onto that line: no map, nothing to draw
        let det = a * (e - h * f) - d * (bb - h * c) + g * (bb * f - e * c)
        let scale = max(1, abs(a), abs(bb), abs(d), abs(e))
        guard abs(det) > 1e-9 * scale * scale else { return nil }
        // u = x / width, v = y / height
        m11 = a / width; m12 = d / width; m13 = g / width
        m21 = bb / height; m22 = e / height; m23 = h / height
        m31 = c; m32 = f; m33 = 1
    }

    func apply(_ x: Double, _ y: Double) -> BookSolid.Point {
        let w = m13 * x + m23 * y + m33
        return BookSolid.Point(x: (m11 * x + m21 * y + m31) / w, y: (m12 * x + m22 * y + m32) / w)
    }

    /// The same map with the result moved by (dx, dy) and scaled by `k` about the origin — fitting the solid into its box.
    func fitted(scale k: Double, dx: Double, dy: Double) -> Homography {
        var out = self
        // x'' = k·x' + dx: fold into the projective rows
        out.m11 = k * m11 + dx * m13; out.m21 = k * m21 + dx * m23; out.m31 = k * m31 + dx * m33
        out.m12 = k * m12 + dy * m13; out.m22 = k * m22 + dy * m23; out.m32 = k * m32 + dy * m33
        return out
    }
}
