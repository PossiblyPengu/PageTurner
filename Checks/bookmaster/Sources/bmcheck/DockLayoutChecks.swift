import Foundation

/// The dock's fold as a move: the strip and the tabs swap places continuously (`DockLayout`).
func runDockLayoutChecks() {
    section("The dock's fold")

    func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool { abs(a - b) <= tolerance * max(1, abs(a), abs(b)) }
    func same(_ a: DockLayout.Rect, _ b: DockLayout.Rect) -> Bool {
        near(a.x, b.x) && near(a.y, b.y) && near(a.width, b.width) && near(a.height, b.height)
    }
    func inside(_ r: DockLayout.Rect, _ s: DockLayout.Rect, slack: Double = 1e-6) -> Bool {
        r.x >= s.x - slack && r.y >= s.y - slack && r.x + r.width <= s.x + s.width + slack && r.y + r.height <= s.y + s.height + slack
    }
    func overlap(_ a: DockLayout.Rect, _ b: DockLayout.Rect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    let open = DockLayout(width: 345, selection: 1)
    var folded = open
    folded.fold = 1

    // open: the strip stands above the tab row, both on one surface
    check("open, the surface is the strip's block over the tabs' block", near(open.surface.height, 128) && near(open.surface.width, 345),
          "\(open.surface)")
    check("…the strip above the tabs, clear of them", !overlap(open.strip, open.tab(0)) && open.strip.y >= open.tab(0).y + open.tab(0).height)
    check("…every tab and the strip inside the surface", (0..<3).allSatisfy { inside(open.tab($0), open.surface) } && inside(open.strip, open.surface))
    check("…the three tabs side by side, the same width, in the tab row", (0..<2).allSatisfy {
        near(open.tab($0).x + open.tab($0).width, open.tab($0 + 1).x) && open.tab($0).y == open.tab($0 + 1).y
    } && near(open.tab(0).width, (345 - 12) / 3))
    check("…the lozenge is the tab you are on", same(open.lozenge, open.tab(1)))
    check("…the names show, and every tab", open.labelOpacity == 1 && (0..<3).allSatisfy { open.opacity(ofTab: $0) == 1 })

    // folded: one row, the round button of the tab you are on, the strip beside it
    check("folded, the surface is one row", near(folded.surface.height, 56) && near(folded.surface.width, 345), "\(folded.surface)")
    check("…the strip beside the round button, not over it, and inside the row", !overlap(folded.strip, folded.tab(1))
          && inside(folded.strip, folded.surface) && inside(folded.tab(1), folded.surface), "\(folded.strip) \(folded.tab(1))")
    check("…the strip in the row's middle, the round button too", near(folded.strip.y + folded.strip.height / 2, 28)
          && near(folded.tab(1).y + folded.tab(1).height / 2, 28))
    check("…every tab has drawn in to the round button; the others gone, the one you are on stays",
          (0..<3).allSatisfy { same(folded.tab($0), folded.round) } && folded.opacity(ofTab: 1) == 1
              && folded.opacity(ofTab: 0) == 0 && folded.opacity(ofTab: 2) == 0 && folded.labelOpacity == 0)
    check("…the lozenge is a circle behind the icon", near(folded.lozenge.width, folded.lozenge.height)
          && near(folded.lozenge.width, 44) && inside(folded.lozenge, folded.round))
    check("…the icon stands in the middle, no name under it", folded.iconLift == 0 && folded.labelDrop == 0)

    // the swap: the strip goes down into the tab row's place, and the tab row draws in — both by degrees
    var lastStrip = open.strip.y, lastSurface = open.surface.height, lastTab = open.tab(1).width, lastLabel = 1.0
    var steady = true
    for step in 1...20 {
        var l = open
        l.fold = Double(step) / 20
        if l.strip.y > lastStrip + 1e-9 || l.surface.height > lastSurface + 1e-9 || l.tab(1).width > lastTab + 1e-9
            || l.labelOpacity > lastLabel + 1e-9 { steady = false }
        (lastStrip, lastSurface, lastTab, lastLabel) = (l.strip.y, l.surface.height, l.tab(1).width, l.labelOpacity)
    }
    check("folding the strip only ever goes down, the surface and the tab only narrow, the names only fade", steady)
    var half = open
    half.fold = 0.5
    check("half folded, the strip is half way between its two places",
          near(half.strip.y, (open.strip.y + folded.strip.y) / 2) && near(half.strip.x, (open.strip.x + folded.strip.x) / 2))
    check("…every part is inside the surface at every step", (0...20).allSatisfy { step in
        var l = open
        l.fold = Double(step) / 20
        return inside(l.strip, l.surface) && (0..<3).allSatisfy { inside(l.tab($0), l.surface) } && inside(l.lozenge, l.surface)
    })

    // nothing playing: no strip, just the tabs; folded, a pill of the round button
    let bare = DockLayout(width: 345, presence: 0, selection: 0)
    var barePill = bare
    barePill.fold = 1
    check("with nothing playing the surface is the tab row alone", near(bare.surface.height, 62) && bare.stripOpacity == 0,
          "\(bare.surface)")
    check("…folded, it is the round button's pill, not a bar across", near(barePill.surface.width, 56) && near(barePill.surface.height, 56),
          "\(barePill.surface)")
    check("…and the round button is inside it", inside(barePill.round, barePill.surface))

    // the strip arrives by growing out of the tabs: the surface grows, the strip rises into place and fades up
    var rising: [DockLayout] = []
    for step in 0...10 { rising.append(DockLayout(width: 345, presence: Double(step) / 10)) }
    check("the strip's arrival grows the surface from the tabs' block to the whole", near(rising.first!.surface.height, 62)
          && near(rising.last!.surface.height, 128) && zip(rising, rising.dropFirst()).allSatisfy { $0.surface.height <= $1.surface.height })
    check("…the strip rising into its place and fading up, whole once there", rising.last!.stripOpacity == 1
          && zip(rising, rising.dropFirst()).allSatisfy { $0.strip.y <= $1.strip.y && $0.stripOpacity <= $1.stripOpacity })
    check("…the tab row never moves for it", rising.allSatisfy { same($0.tab(0), rising.first!.tab(0)) })
    // the strip arrives inside the glass: it never pokes out above the surface while it grows
    check("…and the strip stays inside the glass as it arrives", rising.allSatisfy { inside($0.strip, $0.surface) })
    let risingFolded = rising.dropFirst().map { presence -> DockLayout in
        var l = DockLayout(width: 345, presence: presence.presence)
        l.fold = 1
        return l
    }
    check("…folded too, beside the round button", risingFolded.allSatisfy { inside($0.strip, $0.surface) })

    // the lozenge slides as the selection does
    var sliding = DockLayout(width: 345, selection: 0.5)
    check("between two tabs the lozenge is between them", near(sliding.lozenge.x, (open.openTab(0).x + open.openTab(1).x) / 2))
    sliding.selection = 2
    check("on the last tab it stands over the last tab", same(sliding.lozenge, sliding.openTab(2)))

    // what a tab's content leaves room for
    check("settled, the dock's height is the strip and tabs, the tabs, or the folded row",
          DockLayout.settledHeight(hasStrip: true, folded: false) == 128 && DockLayout.settledHeight(hasStrip: false, folded: false) == 62
              && DockLayout.settledHeight(hasStrip: true, folded: true) == 56 && DockLayout.settledHeight(hasStrip: false, folded: true) == 56)
    check("…none of them taller than the tallest", DockLayout.tallest == 128)

    // a spring overshoots 0…1: nothing comes out negative or breaks
    var over = open
    over.fold = 1.08
    var under = open
    under.fold = -0.08
    check("a spring's overshoot past either end is held, not extrapolated", same(over.strip, folded.strip) && same(under.strip, open.strip)
          && over.labelOpacity == 0 && under.labelOpacity == 1)
    var odd = DockLayout(width: 40, presence: 1)
    odd.fold = 0.5
    check("a dock too narrow for its strip gives it no negative width", odd.strip.width >= 0 && odd.slot > 0)
}
