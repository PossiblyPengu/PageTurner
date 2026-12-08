import Foundation

/// A book opened from its cover (`BookOpening`, drawn by `BookOpeningLayer`): the cover leaves the shelf, grows to the
/// screen and swings open on its spine. These hold the timeline to its shape — where it starts and ends, that it only
/// ever moves one way, when the cover starts to swing — and say when a book opens that way at all. BookMaster's
/// `src/lib/bookOpening.ts` has the same numbers and its own tests.
func runBookOpeningChecks() {
    section("A book opening from its cover")

    typealias Box = BookOpening.Box
    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }
    func near(_ a: Box, _ b: Box) -> Bool {
        near(a.x, b.x) && near(a.y, b.y) && near(a.width, b.width) && near(a.height, b.height)
    }

    let shelf = Box(x: 140, y: 420, width: 108, height: 162)
    let screen = Box(x: 0, y: 0, width: 393, height: 852)
    let start = BookOpening.pose(at: 0, from: shelf, to: screen)
    let end = BookOpening.pose(at: 1, from: shelf, to: screen)
    check("it starts where the cover sits on the shelf, shut, in the light, nothing dimmed",
          near(start.box, shelf) && start.angle == 0 && start.shade == 0 && start.scrim == 0, "\(start)")
    check("it ends filling the screen, the cover edge-on (90°)", near(end.box, screen) && near(end.angle, 90), "\(end)")
    check("…as dark and dimmed as it goes", near(end.shade, BookOpening.shadeMost) && near(end.scrim, BookOpening.scrimMost),
          "\(end)")
    check("before 0 and after 1 it holds its ends",
          BookOpening.pose(at: -0.5, from: shelf, to: screen) == start && BookOpening.pose(at: 1.7, from: shelf, to: screen) == end
          && BookOpening.pose(at: .nan, from: shelf, to: screen) == start, "")

    // one way only: the book grows, the cover opens, never back
    let steps = (0 ... 200).map { BookOpening.pose(at: Double($0) / 200, from: shelf, to: screen) }
    let pairs = zip(steps, steps.dropFirst())
    check("the book only grows", pairs.allSatisfy { $1.box.width >= $0.box.width - 1e-9 && $1.box.height >= $0.box.height - 1e-9 },
          "")
    check("the cover only opens, and never past edge-on", pairs.allSatisfy { $1.angle >= $0.angle - 1e-9 }
          && steps.allSatisfy { $0.angle >= 0 && $0.angle <= 90 + 1e-9 }, "")
    check("it never leaves the line from the shelf to the screen (no overshoot past either)",
          steps.allSatisfy { $0.box.x <= shelf.x + 1e-9 && $0.box.x >= screen.x - 1e-9 && $0.box.y >= screen.y - 1e-9 }, "")

    // first it leaves the shelf, then it swings; it has filled the screen before the cover is gone
    let early = BookOpening.pose(at: BookOpening.swingFrom, from: shelf, to: screen)
    check("the cover has not started to swing while the book leaves the shelf", early.angle == 0 && early.box.width > shelf.width,
          "\(early)")
    let grown = BookOpening.pose(at: BookOpening.grown, from: shelf, to: screen)
    check("the book fills the screen with the cover still part way open", near(grown.box, screen) && grown.angle > 20
          && grown.angle < 70, "\(grown.angle)°")
    let mid = BookOpening.pose(at: 0.5, from: shelf, to: screen)
    check("half way, the book is between the shelf and the screen and the cover is turning",
          mid.box.width > shelf.width && mid.box.width < screen.width && mid.angle > 0 && mid.angle < 90, "\(mid)")
    check("the cover goes dark with its turn", steps.allSatisfy { near($0.shade, BookOpening.shadeMost * $0.angle / 90) }, "")

    // the swing: hinged on the leading edge, the fore-edge narrowing toward the hinge and growing as it comes nearer
    let h = 852.0, w = 393.0
    func at(_ degrees: Double, _ x: Double, _ y: Double) -> (x: Double, y: Double) {
        BookOpening.swung(degrees, height: h, x: x, y: y)
    }
    check("shut, the swing moves nothing", [(0.0, 0.0), (w, 0), (w, h), (0, h), (120, 300)].allSatisfy { p in
        let q = at(0, p.0, p.1); return near(q.x, p.0) && near(q.y, p.1)
    }, "")
    check("the hinge stays where it is at every angle", stride(from: 0.0, through: 90, by: 7.5).allSatisfy { a in
        near(at(a, 0, 0).x, 0) && near(at(a, 0, 0).y, 0) && near(at(a, 0, h).x, 0) && near(at(a, 0, h).y, h)
    }, "")
    let half = (top: at(60, w, 0), foot: at(60, w, h))
    check("half open, the fore-edge is nearer the hinge", half.top.x > 0 && half.top.x < w && near(half.top.x, half.foot.x),
          "\(half)")
    check("…and taller than the book, evenly above and below: it is coming toward the eye",
          half.top.y < 0 && half.foot.y > h && near(-half.top.y, half.foot.y - h), "\(half)")
    // coming nearer, it first stands a little further out than the book's width, and taller all the way…
    check("the fore-edge lifts toward the eye first: a little out, and taller", at(15, w, 0).x > w && at(15, w, 0).x < w * 1.1
          && zip(stride(from: 0.0, through: 85, by: 5), stride(from: 5.0, through: 90, by: 5)).allSatisfy { at($1, w, 0).y < at($0, w, 0).y },
          "\(at(15, w, 0))")
    // …and from a quarter open on it only closes on the hinge
    check("then the fore-edge closes on the hinge as the cover opens",
          zip(stride(from: 20.0, through: 85, by: 5), stride(from: 25.0, through: 90, by: 5)).allSatisfy { at($1, w, 0).x < at($0, w, 0).x },
          "")
    check("edge-on (90°), the cover is a line along the hinge", near(at(90, w, 0).x, 0) && near(at(90, w, h).x, 0), "")
    // the eye stands off in the screen's proportion: an iPad's or a desktop window's cover comes no nearer than a phone's
    check("the eye stands 1,400 points off on a phone, further on a wider screen",
          BookOpening.eye(across: 393) == 1400 && BookOpening.eye(across: 1280) == 1280 * BookOpening.eyeWidths, "")
    for across in [393.0, 820, 1280, 2560] {
        let eye = BookOpening.eye(across: across), tall = across * 1.5
        let reach = stride(from: 0.0, through: 90, by: 1).map { BookOpening.swung($0, height: tall, eye: eye, x: across, y: 0).x }.max() ?? 0
        let rise = stride(from: 0.0, through: 89, by: 1).map { -BookOpening.swung($0, height: tall, eye: eye, x: across, y: 0).y }.max() ?? 0
        check("a cover \(Int(across)) wide lifts out no more than 5% past its width, and stands at most 21% of its height taller",
              reach <= across * 1.05 && rise <= tall * 0.21, "out \(reach / across), up \(rise / tall)")
    }
    let m = BookOpening.swing(40, height: h)
    check("the map is nine numbers, its last row untouched (nothing moves the hinge's corner)",
          m.count == 9 && m[6] == 0 && m[7] == 0 && m[8] == 1, "\(m)")

    // whether a book opens this way
    check("a cover on screen opens", BookOpening.wanted(from: shelf, screen: screen, reduceMotion: false), "")
    check("…a cover half scrolled off the top still does",
          BookOpening.wanted(from: Box(x: 20, y: -100, width: 108, height: 162), screen: screen, reduceMotion: false), "")
    check("not with Reduce Motion", !BookOpening.wanted(from: shelf, screen: screen, reduceMotion: true), "")
    check("not with no cover to start from", !BookOpening.wanted(from: nil, screen: screen, reduceMotion: false), "")
    check("not from a cover gone off the screen",
          !BookOpening.wanted(from: Box(x: 20, y: 900, width: 108, height: 162), screen: screen, reduceMotion: false)
          && !BookOpening.wanted(from: Box(x: -200, y: 100, width: 108, height: 162), screen: screen, reduceMotion: false), "")
    check("not from a speck (a cover not laid out)",
          !BookOpening.wanted(from: Box(x: 20, y: 20, width: 0, height: 0), screen: screen, reduceMotion: false), "")
    check("the timings are the ones BookMaster uses", BookOpening.duration == 0.7 && BookOpening.fade == 0.25
          && BookOpening.grown == 0.7 && BookOpening.swingFrom == 0.12 && BookOpening.perspective == 1400
          && BookOpening.eyeWidths == 3.5, "")
}
