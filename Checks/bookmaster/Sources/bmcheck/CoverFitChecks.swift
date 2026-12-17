import Foundation

// A cover is shown whole unless filling the board would crop it more than a jacket's own trim: square audiobook art on
// a 2:3 book must not lose its first and last letters.
func runCoverFitChecks() {
    section("Cover fit")
    func fills(_ w: Double, _ h: Double, board: (Double, Double) = (2, 3)) -> Bool {
        CoverFit.fills(artWidth: w, artHeight: h, boardWidth: board.0, boardHeight: board.1)
    }
    func lost(_ w: Double, _ h: Double) -> Double {
        CoverFit.cropped(artWidth: w, artHeight: h, boardWidth: 2, boardHeight: 3)
    }
    check("art of the board's own shape loses nothing", lost(400, 600) == 0)
    check("a trade paperback (0.64) fills a 2:3 book", fills(640, 1000))
    check("a mass-market (0.62) fills", fills(620, 1000))
    check("a thin crop of a tall jacket (0.70) fills", fills(700, 1000))
    check("square audiobook art is shown whole", !fills(1000, 1000))
    check("square art would lose a third", abs(lost(1000, 1000) - 1.0 / 3) < 1e-9, String(format: "%.3f", lost(1000, 1000)))
    check("a letter-size PDF page (0.77) is shown whole", !fills(850, 1100))
    check("an A4 page (0.71) fills", fills(595, 842))
    check("a wide comic spread is shown whole", !fills(1500, 1000))
    check("a very tall strip is shown whole", !fills(400, 1000))
    check("the crop is the same either way round",
          abs(CoverFit.cropped(artWidth: 1, artHeight: 1, boardWidth: 2, boardHeight: 3)
              - CoverFit.cropped(artWidth: 3, artHeight: 2, boardWidth: 1, boardHeight: 1)) < 1e-9)
    check("an unreadable size fills rather than hiding the art", fills(0, 0) && fills(-1, 10))
    check("a square board takes square art", fills(1000, 1000, board: (1, 1)))
    check("a 2:3 jacket on a square board is shown whole", !fills(400, 600, board: (1, 1)))
}
