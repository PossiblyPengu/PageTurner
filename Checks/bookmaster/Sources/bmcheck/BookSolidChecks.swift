import Foundation

/// The standing book on Book Info and the Reading tab (`BookSolidView`) is drawn by hand: each face projected here and
/// mapped onto its place. These hold the geometry to the book BookMaster's CSS draws — which faces show from where, in
/// which order, that each map lands its face's corners where they belong, and that the book stands in its box.
func runBookSolidChecks() {
    section("The standing book")

    func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance * max(1, abs(a), abs(b)) }
    func near(_ p: BookSolid.Point, _ q: BookSolid.Point, _ tolerance: Double = 1e-6) -> Bool {
        near(p.x, q.x, tolerance) && near(p.y, q.y, tolerance)
    }
    func shows(_ solid: BookSolid) -> [BookSolid.Face] { solid.faces.map(\.face) }

    // at rest, as BookMaster stands it: turned -30° on the spine, leaning -3°, seen from above the head
    let book = BookSolid(width: 200, height: 300)
    let rest = shows(book)
    check("at rest the cover, the page block's fore-edge and its head show", [.front, .pages, .head].allSatisfy(rest.contains),
          "\(rest)")
    check("…and both boards' edges along the fore-edge", rest.contains(.frontEdge) && rest.contains(.backEdge), "\(rest)")
    check("…but not the spine, which is turned away", !rest.contains(.spine), "\(rest)")
    check("from above, the case's edge shows along the head", rest.contains(.caseTop), "\(rest)")
    let back = book.project(.backBoard), front0 = book.project(.front)
    check("the back board is the whole back, as wide and tall as the cover (not a strip by the fore-edge)",
          back.visible && back.width == book.width && back.height == book.height, "\(back.width)×\(back.height)")
    check("…and stands above the head behind it, the length of the book", back.corners[0].y < front0.corners[0].y
          && back.corners[1].y < front0.corners[1].y, "\(back.corners) vs \(front0.corners)")

    // the case wraps the pages: along the head, the front board's edge runs round the spine into the back board's
    let top = book.project(.caseTop), u = book.caseTopOutline
    let t = book.thickness * book.width, b = book.board * book.width
    check("the case's edge along the head spans the book: the whole width and the whole thickness",
          top.width == book.width && abs(top.height - t) < 1e-9, "\(top.width)×\(top.height)")
    check("…a U, open only at the fore-edge", u.count == 8 && u.filter { $0.x == book.width }.count == 4
          && u.filter { $0.x == 0 }.count == 2, "\(u)")
    check("…its spine side a board thick, joining the back board's edge to the front board's",
          u.contains(.init(x: 0, y: 0)) && u.contains(.init(x: 0, y: t)) && u.contains(.init(x: b, y: b))
          && u.contains(.init(x: b, y: t - b)), "\(u)")
    // the shoelace area: the three edges, each a board thick, and nothing across the pages
    var area = 0.0
    for i in u.indices { let p = u[i], q = u[(i + 1) % u.count]; area += p.x * q.y - q.x * p.y }
    let expected = 2 * book.width * b + (t - 2 * b) * b
    check("…covering the boards' and the spine's edges and none of the pages'", abs(abs(area) / 2 - expected) < 1e-6,
          "\(abs(area) / 2) vs \(expected)")
    let head = book.project(.head)
    check("the head of the pages runs in to the spine's inside, under the case", head.width == book.width - b - book.square * book.width
          && abs(head.height - (t - 2 * b)) < 1e-9, "\(head.width)")
    check("faces are drawn back to front, the cover last", rest.last == .front
          && rest == BookSolid.Face.allCases.filter(rest.contains), "\(rest)")

    var other = book
    other.spin = 30
    let turned = shows(other)
    check("turned the other way, the spine shows and the fore-edge does not",
          turned.contains(.spine) && !turned.contains(.pages) && turned.contains(.front), "\(turned)")
    var below = book
    below.eyeHeight = 1.4
    check("seen from below the foot, the head is out of sight", !shows(below).contains(.head), "\(shows(below))")

    // the fore-edge is nearer the eye than the spine, so it stands taller
    if let front = book.faces.first(where: { $0.face == .front }) {
        let c = front.corners
        let spineEdge = c[3].y - c[0].y, foreEdge = c[2].y - c[1].y
        check("the cover's fore-edge stands taller than its spine edge (nearer the eye)", foreEdge > spineEdge,
              "\(foreEdge) vs \(spineEdge)")
        check("…and is to the right of it", c[1].x > c[0].x && c[2].x > c[3].x)
        check("the turned cover is narrower than it is flat", c[1].x - c[0].x < book.width, "\(c[1].x - c[0].x)")
    } else {
        check("the cover shows at rest", false)
    }

    // facing the eye square on, the cover is the flat cover, a touch bigger for standing nearer than the page
    var square = BookSolid(width: 200, height: 300, spin: 0, lean: 0)
    square.eyeHeight = 0.5
    if let front = square.faces.first(where: { $0.face == .front }) {
        let k = square.distance * 200 / (square.distance * 200 - square.thickness * 200 / 2)
        check("square on, the cover is the flat cover scaled by its nearness",
              near(front.corners[1].x - front.corners[0].x, 200 * k) && near(front.corners[2].y - front.corners[1].y, 300 * k),
              "\(front.corners)")
        check("…and centred on the eye", near((front.corners[0].x + front.corners[1].x) / 2, 100))
        check("square on, only the cover shows (and the back board behind it)",
              shows(square) == [.backBoard, .front], "\(shows(square))")
    }

    // the front board swings open on its hinge at the spine's front edge (the book's own opening over the page)
    var swung = BookSolid(width: 200, height: 300, spin: 0, lean: 0)
    swung.open = 45
    check("half open, the cover still shows and the inside of the board does not",
          shows(swung).contains(.front) && !shows(swung).contains(.innerFront), "\(shows(swung))")
    let level = BookSolid(width: 200, height: 300, spin: 0, lean: 0)
    let front = swung.project(.front), flat = level.project(.front)
    check("the hinge stays put as the board swings, its fore-edge coming toward the viewer and to the left",
          near(front.corners[0].x, flat.corners[0].x) && near(front.corners[0].y, flat.corners[0].y)
              && near(front.corners[3].x, flat.corners[3].x) && near(front.corners[3].y, flat.corners[3].y)
              && front.corners[1].x < flat.corners[1].x && front.corners[1].x > 0
              && front.corners[2].y - front.corners[1].y > flat.corners[2].y - flat.corners[1].y,
          "\(front.corners) vs \(flat.corners)")
    var opened = BookSolid(width: 200, height: 300, spin: 0, lean: 0)
    opened.open = 180
    check("open flat, the inside of the front board and the first page show, and the cover is turned away",
          shows(opened).contains(.innerFront) && shows(opened).contains(.page)
              && !shows(opened).contains(.front), "\(shows(opened))")
    let inside = opened.project(.innerFront), page = opened.project(.page)
    check("open flat, the board lies to the left of the spine and the first page is set in, inside the cover's width",
          inside.corners.allSatisfy { $0.x < 0 } && inside.corners[1].x < inside.corners[0].x
              && page.corners[0].x > 0 && page.corners[1].x < flat.corners[1].x,
          "\(inside.corners) \(page.corners)")

    // every map lands its flat face's corners on the face's place, at rest, turning in and turned the other way
    var mapped = 0, missed: [String] = []
    for spin in [-80.0, -55, -30, -16, 0, 20, 45] {
        var solid = book
        solid.spin = spin
        for face in solid.faces {
            guard let map = Homography(width: face.width, height: face.height, to: face.corners) else {
                missed.append("\(spin) \(face.face): no map")
                continue
            }
            let flat = [(0.0, 0.0), (face.width, 0), (face.width, face.height), (0, face.height)]
            for (i, p) in flat.enumerated() where !near(map.apply(p.0, p.1), face.corners[i], 1e-7) {
                missed.append("\(spin) \(face.face) corner \(i): \(map.apply(p.0, p.1)) vs \(face.corners[i])")
            }
            // a projective map sends the face's middle to where the diagonals cross
            let c = face.corners
            let d1 = (c[2].x - c[0].x, c[2].y - c[0].y), d2 = (c[3].x - c[1].x, c[3].y - c[1].y)
            let det = d1.0 * d2.1 - d1.1 * d2.0
            if abs(det) > 1e-9 {
                let t = ((c[1].x - c[0].x) * d2.1 - (c[1].y - c[0].y) * d2.0) / det
                let cross = BookSolid.Point(x: c[0].x + t * d1.0, y: c[0].y + t * d1.1)
                if !near(map.apply(face.width / 2, face.height / 2), cross, 1e-6) {
                    missed.append("\(spin) \(face.face) middle")
                }
            }
            mapped += 1
        }
    }
    check("every face's map puts its corners where they belong (\(mapped) faces)", missed.isEmpty && mapped > 30,
          missed.prefix(4).joined(separator: "; "))

    let unit = BookSolid.Point(x: 0, y: 0)
    check("no map for a face with no size", Homography(width: 0, height: 10, to: [unit, unit, unit, unit]) == nil)
    check("no map onto a line", Homography(width: 10, height: 10, to: [
        .init(x: 0, y: 0), .init(x: 1, y: 1), .init(x: 3, y: 3), .init(x: 2, y: 2),
    ]) == nil)
    check("no map from fewer than four corners", Homography(width: 10, height: 10, to: [unit, unit, unit]) == nil)

    // moving and scaling a map is the same as moving and scaling what it gives
    if let front = book.faces.first(where: { $0.face == .front }),
       let map = Homography(width: front.width, height: front.height, to: front.corners) {
        let moved = map.fitted(scale: 0.8, dx: 12, dy: -7)
        let points = [(0.0, 0.0), (front.width, 0), (37, 91), (front.width, front.height), (150, 20)]
        check("a fitted map is the map, scaled and moved", points.allSatisfy { p in
            let a = map.apply(p.0, p.1), b = moved.apply(p.0, p.1)
            return near(b.x, a.x * 0.8 + 12) && near(b.y, a.y * 0.8 - 7)
        })
    }

    // standing in its box: inside it, centred, as big as it can be, and turning in without growing or sliding
    for (w, h) in [(200.0, 300.0), (166.7, 250), (200, 220), (90, 300), (320, 300)] {
        let placed = BookSolid.fitted(boxWidth: w, boxHeight: h, spin: -30)
        let b = placed.solid.bounds
        let left = b.minX + placed.dx, right = w - (b.maxX + placed.dx)
        let top = b.minY + placed.dy, bottom = h - (b.maxY + placed.dy)
        check("in a \(Int(w))×\(Int(h)) box the book stands inside it, centred",
              left >= -1e-6 && right >= -1e-6 && top >= -1e-6 && bottom >= -1e-6 && near(left, right) && near(top, bottom),
              "\(left) \(right) \(top) \(bottom)")
        check("…as big as it can be: touching two sides, or a cover the box's own size",
              min(left, top) < 1e-6 || near(placed.solid.width, min(w, h * 2 / 3)), "\(left) \(top) \(placed.solid.width)")
        check("…a 2:3 cover", near(placed.solid.height, placed.solid.width * 1.5))
        let turning = BookSolid.fitted(boxWidth: w, boxHeight: h, spin: -80)
        check("…the same size and place while it turns in", near(turning.solid.width, placed.solid.width)
              && near(turning.dx, placed.dx) && near(turning.dy, placed.dy) && turning.solid.spin == -80)
    }
    // the player's book faces you (rest 0) and a finger tilts and leans it: it stays where it stands in its box
    for (w, h) in [(200.0, 300.0), (240, 360), (166.7, 250)] {
        let still = BookSolid.fitted(boxWidth: w, boxHeight: h, spin: 0, rest: 0)
        let tilted = BookSolid.fitted(boxWidth: w, boxHeight: h, spin: 28, rest: 0, lean: 12)
        check("a book facing you is a 2:3 cover standing in its \(Int(w))×\(Int(h)) box",
              near(still.solid.height, still.solid.width * 1.5) && still.solid.spin == 0)
        check("…tilting and leaning it does not move it in its box",
              near(tilted.solid.width, still.solid.width) && near(tilted.dx, still.dx) && near(tilted.dy, still.dy)
                  && tilted.solid.spin == 28 && tilted.solid.lean == 12)
        let facing = shows(still.solid)
        check("…facing you it shows its front and the head of its pages, not its spine or fore-edge",
              facing.contains(.front) && !facing.contains(.spine) && !facing.contains(.pages), "\(facing)")
        check("…turned toward the spine shows the spine",
              shows(BookSolid.fitted(boxWidth: w, boxHeight: h, spin: 28, rest: 0).solid).contains(.spine))
        check("…turned toward the fore-edge shows the pages",
              shows(BookSolid.fitted(boxWidth: w, boxHeight: h, spin: -28, rest: 0).solid).contains(.pages))
    }
    let roomy = BookSolid.fitted(boxWidth: 200, boxHeight: 300, spin: -30)
    check("in a cover's own box the book is most of its width", roomy.solid.width > 170 && roomy.solid.width <= 200,
          "\(roomy.solid.width)")
    check("an empty box stands no book", BookSolid.fitted(boxWidth: 0, boxHeight: 300, spin: -30).solid.width == 0)

    // the boards' edges: BookMaster's `color-mix(in srgb, cloth 70%, #000)`
    check("a board's edge is its cloth at 70%", BookJacket.boardEdge(BookJacket.defaultCloth) == 0x29201A,
          String(BookJacket.boardEdge(BookJacket.defaultCloth), radix: 16))
    check("…white goes to 70% grey, black stays black",
          BookJacket.boardEdge(0xFFFFFF) == 0xB3B3B3 && BookJacket.boardEdge(0) == 0,
          String(BookJacket.boardEdge(0xFFFFFF), radix: 16))
}
