import Foundation

// The player is poured in the book's own colour with white words on it: every colour a cover can average to must come
// out deep enough to read white on, keep its hue, and never be a neon or a mud. And its bar spans the chapter.
func runPlayerPourChecks() {
    section("The player's pour")
    let samples: [(String, Int)] = [
        ("a white paperback", 0xF4F1EA), ("a black one", 0x0A0A0A), ("a pale yellow", 0xF2E27A),
        ("a neon green", 0x39FF14), ("a sky blue", 0x7EC8F0), ("a deep navy", 0x1B2A49),
        ("a mid grey", 0x808080), ("a warm orange", 0xE07B39), ("a hot pink", 0xFF3EA5),
        ("the leaf green", 0x8ABF73), ("a brown leather", 0x6B4226),
    ]
    for (name, rgb) in samples {
        let stops = PlayerPour.stops(from: rgb)
        let top = PlayerPour.channels(stops.top)
        let lit = (top.r + (1 - top.r) * PlayerPour.glow, top.g + (1 - top.g) * PlayerPour.glow,
                   top.b + (1 - top.b) * PlayerPour.glow)
        let contrast = PlayerPour.contrastWithWhite(lit.0, lit.1, lit.2)
        check("\(name): white small text keeps 4.5:1 under the glow", contrast >= 4.5, String(format: "%.2f", contrast))
        check("\(name): the bottom is deeper than the top",
              PlayerPour.hsb(stops.bottom).v < PlayerPour.hsb(stops.top).v)
        let s = PlayerPour.hsb(stops.top).s
        check("\(name): neither neon nor mud", s >= 0.1 && s <= 0.63, String(format: "%.2f", s))
    }
    // a coloured cover keeps its hue: a blue book is a blue player
    func hueDegrees(_ rgb: Int) -> Double { PlayerPour.hsb(rgb).h * 360 }
    for rgb in [0x7EC8F0, 0xE07B39, 0x8ABF73, 0xFF3EA5] {
        let moved = abs(hueDegrees(PlayerPour.stops(from: rgb).top) - hueDegrees(rgb))
        check(String(format: "the hue of %06X stays", rgb), min(moved, 360 - moved) < 4, String(format: "%.1f°", moved))
    }
    // a cover already deep enough is not darkened for nothing
    let navy = PlayerPour.stops(from: 0x1B2A49).top
    check("a deep navy keeps its depth", abs(PlayerPour.hsb(navy).v - PlayerPour.hsb(0x1B2A49).v) < 0.02)
    // a bright cover is brought down only as far as it must be
    let sky = PlayerPour.stops(from: 0x7EC8F0).top
    let skyLit = PlayerPour.channels(sky)
    let skyContrast = PlayerPour.contrastWithWhite(skyLit.r + (1 - skyLit.r) * PlayerPour.glow,
                                                   skyLit.g + (1 - skyLit.g) * PlayerPour.glow,
                                                   skyLit.b + (1 - skyLit.b) * PlayerPour.glow)
    check("a bright cover is deepened to just past readable, not to black", skyContrast < 5.2,
          String(format: "%.2f", skyContrast))
    check("a grey cover pours warm", hueDegrees(PlayerPour.stops(from: 0x808080).top) < 60)

    section("The player's bar")
    let chapters = AudioChapters.normalise([("One", 0, nil), ("Two", 600, nil), ("Three", 1800, nil)], duration: 3600)
    let inTwo = PlayerSpan.at(900, duration: 3600, chapters: chapters, wholeBook: false)
    check("with chapters the bar is the chapter played", inTwo.start == 600 && inTwo.end == 1800 && inTwo.chapter == 1)
    check("…a quarter of the way through it", abs(inTwo.fraction(of: 900) - 0.25) < 1e-9)
    check("…its labels are the chapter's", inTwo.played(at: 900) == 300 && inTwo.left(at: 900) == 900)
    check("a finger at the end asks for the chapter's end", inTwo.position(at: 1) == 1800)
    check("a finger past either end stays on the bar", inTwo.position(at: 1.4) == 1800 && inTwo.position(at: -2) == 600)
    let book = PlayerSpan.at(900, duration: 3600, chapters: chapters, wholeBook: true)
    check("asked for, the whole book", book.start == 0 && book.end == 3600 && book.chapter == nil)
    check("a book of one chapter is the book",
          PlayerSpan.at(10, duration: 100, chapters: [AudioChapter(id: 0, title: "All", start: 0, end: 100)],
                        wholeBook: false).chapter == nil)
    check("no chapters: the book", PlayerSpan.at(10, duration: 100, chapters: [], wholeBook: false).end == 100)
    check("a duration not loaded yet is an empty bar, not a NaN",
          PlayerSpan.at(.nan, duration: .nan, chapters: [], wholeBook: false).fraction(of: 5) == 0)
    check("the last instant of a chapter is still its own",
          PlayerSpan.at(1799.9, duration: 3600, chapters: chapters, wholeBook: false).chapter == 1)
    check("a chapter's start is the next chapter",
          PlayerSpan.at(1800, duration: 3600, chapters: chapters, wholeBook: false).chapter == 2)
    check("the whole book's bar marks where chapters start",
          PlayerSpan.ticks(chapters: chapters, duration: 3600) == [600.0 / 3600, 0.5])
    let many = (0..<80).map { AudioChapter(id: $0, title: "", start: Double($0) * 10, end: Double($0 + 1) * 10) }
    check("…but not a fence of them", PlayerSpan.ticks(chapters: many, duration: 800).isEmpty)
}
