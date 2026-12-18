import Foundation

/// What makes the standing book read as a thing in a room: its light (which faces are bright from where), the glare that
/// crosses its cover as it turns, the uneven leaves of its page block, the shadow it stands in, and the sway of the phone.
func runBookLightChecks() {
    section("The standing book's light")

    func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance * max(1, abs(a), abs(b)) }

    // the light is a unit vector, from above, the left and in front
    let l = BookSolid.lightDirection
    check("the light is a unit vector", near((l.x * l.x + l.y * l.y + l.z * l.z).squareRoot(), 1), "\(l)")
    check("…from the upper left, in front of the book", l.x < 0 && l.y < 0 && l.z > 0, "\(l)")

    // a face square to the light is brightest, one turned from it dimmest, and none is black
    let toward = BookSolid.lit(normal: l)
    let away = BookSolid.lit(normal: .init(x: -l.x, y: -l.y, z: -l.z))
    check("a face square to the light is fully lit", near(toward, 1), "\(toward)")
    check("…one turned from it keeps an ambient floor, not black", away > 0.3 && away < 0.4, "\(away)")
    check("…and a face between is between",
          BookSolid.lit(normal: .init(x: 0, y: 0, z: 1)) > away && BookSolid.lit(normal: .init(x: 0, y: 0, z: 1)) < toward)

    // at rest, the cover faces the light more than the fore-edge, which is turned from it; the top is lit from above
    let rest = BookSolid(width: 200, height: 300)
    let front = rest.project(.front).light, pages = rest.project(.pages).light, head = rest.project(.head).light
    check("at rest the cover is brighter than the page block's fore-edge", front > pages, "\(front) vs \(pages)")
    check("…and the head of the pages, lit from above, is brighter than the fore-edge", head > pages, "\(head) vs \(pages)")
    check("every face's light is 0…1", BookSolid.Face.allCases.allSatisfy { (0...1).contains(rest.project($0).light) })

    // the player's book: turned toward the light it brightens, turned from it it dims
    var toLight = BookSolid(width: 200, height: 300, spin: -28, lean: -3), fromLight = toLight
    fromLight.spin = 28
    check("turned toward the light the cover brightens; turned from it, it dims",
          toLight.project(.front).light > fromLight.project(.front).light,
          "\(toLight.project(.front).light) vs \(fromLight.project(.front).light)")
    toLight.spin = -30
    // relighting: unchanged is left as drawn; brighter and darker lay white and black; both are held in check
    let still = BookSolid.relit(now: 0.7, rest: 0.7)
    check("a face lit as at rest is left as drawn", still.white == 0 && still.black == 0)
    let brighter = BookSolid.relit(now: 0.9, rest: 0.7), darker = BookSolid.relit(now: 0.5, rest: 0.7)
    check("…brighter lays only white, darker only black", brighter.white > 0 && brighter.black == 0
          && darker.black > 0 && darker.white == 0)
    let extreme = BookSolid.relit(now: 1, rest: 0.35), reverse = BookSolid.relit(now: 0.35, rest: 1)
    check("…and neither washes the face out", extreme.white <= 0.35 && reverse.black <= 0.5)

    // the base on the table: four corners, under the book, wider the more it is turned
    let foot = rest.footprint
    check("the base has four corners", foot.count == 4)
    let faces = rest.bounds
    check("…inside the book's own bounds, at its foot",
          foot.allSatisfy { $0.x >= faces.minX - 1e-6 && $0.x <= faces.maxX + 1e-6 && $0.y <= faces.maxY + 1e-6 },
          "\(foot) in \(faces)")
    let frontBottom = rest.project(.front).corners
    check("…the front board's foot is on its front edge",
          near(foot[3].x, frontBottom[3].x) && near(foot[3].y, frontBottom[3].y)
              && near(foot[2].x, frontBottom[2].x) && near(foot[2].y, frontBottom[2].y), "\(foot[2...3]) vs \(frontBottom[2...3])")
    check("…and its back corners are farther up the table (higher on the screen), seen from above",
          foot[0].y < foot[3].y && foot[1].y < foot[2].y, "\(foot)")

    // nearer and higher: a stronger perspective, the fore-edge loomier, more of the head to see
    let near5 = BookSolid.fitted(boxWidth: 200, boxHeight: 300, spin: -30)
    let near4 = BookSolid.fitted(boxWidth: 200, boxHeight: 300, spin: -30, distance: 4, eyeHeight: -0.32)
    func looms(_ s: BookSolid) -> Double {
        let c = s.project(.front).corners
        return (c[2].y - c[1].y) / (c[3].y - c[0].y)
    }
    check("a nearer eye makes the fore-edge loom over the spine edge more", looms(near4.solid) > looms(near5.solid),
          "\(looms(near4.solid)) vs \(looms(near5.solid))")
    check("…and the book still stands in its box, centred", {
        let b = near4.solid.bounds
        return near(b.minX + near4.dx, 200 - (b.maxX + near4.dx)) && b.minX + near4.dx >= -1e-6
    }())

    // the glare: it sweeps across the cover as the book turns
    section("The glare, the leaves and the sway")
    let restCentre = BookSheen.centre(spin: -30, lean: -3)
    check("at rest the glare is on the cover, a little past its middle", restCentre > 0.5 && restCentre < 0.8, "\(restCentre)")
    check("turning the book toward its fore-edge sends the glare toward the spine",
          BookSheen.centre(spin: -40, lean: -3) > restCentre && BookSheen.centre(spin: -20, lean: -3) < restCentre)
    check("…at the same rate each way", near(BookSheen.centre(spin: -40, lean: -3) - restCentre,
                                             restCentre - BookSheen.centre(spin: -20, lean: -3)))
    check("leaning the book slides it along", BookSheen.centre(spin: -30, lean: 5) != restCentre)
    check("a book facing you has the glare at its spine edge; tilted away from the light it is gone, toward it, on the board",
          BookSheen.centre(spin: 0, lean: -3) < 0.1 && BookSheen.strength(centre: BookSheen.centre(spin: 28, lean: -3)) == 0
              && BookSheen.centre(spin: -28, lean: -3) > 0.4 && BookSheen.strength(centre: BookSheen.centre(spin: -28, lean: -3)) == 1,
          "\(BookSheen.centre(spin: 0, lean: -3)) \(BookSheen.centre(spin: 28, lean: -3)) \(BookSheen.centre(spin: -28, lean: -3))")
    check("the glare is full on the board and a little past it, and gone well beyond",
          BookSheen.strength(centre: 0.5) == 1 && BookSheen.strength(centre: -0.15) == 1 && BookSheen.strength(centre: 1.15) == 1
              && BookSheen.strength(centre: 1.5) == 0 && BookSheen.strength(centre: -0.6) == 0)
    var fading = true
    var previous = BookSheen.strength(centre: 1.1)
    for step in 1..<20 {
        let now = BookSheen.strength(centre: 1.1 + Double(step) * 0.02)
        if now > previous { fading = false }
        previous = now
    }
    check("…fading between", fading)
    let profile = BookSheen.profile
    check("its profile rises to a peak in the middle and falls away to nothing at both sides",
          profile.first?.opacity == 0 && profile.last?.opacity == 0 && profile.map(\.opacity).max() == 1
              && profile.first(where: { $0.opacity == 1 })?.location == 0.5)
    check("…with its stops in order, within 0…1", zip(profile, profile.dropFirst()).allSatisfy { $0.location < $1.location }
          && profile.allSatisfy { (0...1).contains($0.location) && (0...1).contains($0.opacity) })

    // the leaves: uneven, ordered, inside the edge, the same each time
    let marks = LeafMarks.marks(length: 300, leaf: 1.2)
    check("the leaves have lines down the edge", marks.count > 100, "\(marks.count)")
    check("…in order, inside it", zip(marks, marks.dropFirst()).allSatisfy { $0.at < $1.at }
          && marks.allSatisfy { $0.at >= 0 && $0.at < 300 })
    check("…of different thicknesses and tones, none thicker than a leaf's own width or paler than half",
          Set(marks.map(\.thickness)).count > 20 && marks.allSatisfy { $0.tone >= 0.5 && $0.tone <= 1 && $0.thickness > 0 && $0.thickness <= 1.2 * 0.55 + 1e-9 },
          "\(marks.prefix(3))")
    check("…with a darker line every so often (the signatures)", marks.filter { $0.tone == 1 }.count >= marks.count / 14,
          "\(marks.filter { $0.tone == 1 }.count) of \(marks.count)")
    check("…the same each time", LeafMarks.marks(length: 300, leaf: 1.2) == marks)
    check("…another edge another pattern", LeafMarks.marks(length: 300, leaf: 1.2, seed: 7) != marks)
    check("nothing to draw on no edge, or with no leaf", LeafMarks.marks(length: 0, leaf: 1).isEmpty
          && LeafMarks.marks(length: 10, leaf: 0).isEmpty && LeafMarks.marks(length: .nan, leaf: 1).isEmpty)
    check("…nor millions of lines on a tiny leaf", LeafMarks.marks(length: 1000, leaf: 0.00001).isEmpty)

    // the sway: opposite the phone's turn, settling, kept to a few degrees
    var sway = BookSway()
    sway.turn(rate: 1.0, over: 1 / 30)
    check("turning the phone one way turns the book the other", sway.angle < 0, "\(sway.angle)")
    var opposite = BookSway()
    opposite.turn(rate: -1.0, over: 1 / 30)
    check("…each way the same", near(opposite.angle, -sway.angle))
    var settled = sway
    for _ in 0..<150 { settled.turn(rate: 0, over: 1 / 30) }
    check("and it settles back when the phone is still", abs(settled.angle) < 0.05, "\(settled.angle)")
    var shaken = BookSway()
    for _ in 0..<300 { shaken.turn(rate: 6, over: 1 / 30) }
    check("a hard turn is held to the limit", near(shaken.angle, -BookSway.limit), "\(shaken.angle)")
    var tremor = BookSway()
    for _ in 0..<300 { tremor.turn(rate: 0.02, over: 1 / 30) }
    check("a tremor under the deadband moves nothing", tremor.angle == 0, "\(tremor.angle)")
    var odd = BookSway()
    odd.turn(rate: .nan, over: 1 / 30)
    odd.turn(rate: 1, over: 0)
    odd.turn(rate: 1, over: 2)
    odd.turn(rate: .infinity, over: 1 / 30)
    check("a reading that is no number, no time, or a long gap is let go", odd.angle == 0, "\(odd.angle)")
    var back = shaken
    back.rest()
    check("rest puts it back", back.angle == 0)
}
