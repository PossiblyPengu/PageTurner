import Foundation

// Every cover is the physical book's. Square art (an audiobook's) is looked past for a jacket — never one the reader
// picked, and never the same book on every launch.
func runPortraitCoverChecks() {
    section("Portrait covers")
    let now = 1_800_000_000.0
    func state(_ source: CoverSource?, square: Bool) -> CoverState { CoverState(source: source, at: 1, square: square) }
    check("a square file cover wants a jacket", PortraitCover.wants(state(.file, square: true), lastTried: nil, now: now))
    check("a square lookup's cover wants one too", PortraitCover.wants(state(.found, square: true), lastTried: nil, now: now))
    check("a square cover the reader picked stays", !PortraitCover.wants(state(.pick, square: true), lastTried: nil, now: now))
    check("a jacket-shaped cover wants nothing", !PortraitCover.wants(state(.file, square: false), lastTried: nil, now: now))
    check("a book with no cover is the finder's, not this", !PortraitCover.wants(.none, lastTried: nil, now: now))
    check("a book asked about yesterday waits",
          !PortraitCover.wants(state(.file, square: true), lastTried: now - 86_400, now: now))
    check("a book asked about last week is asked again",
          PortraitCover.wants(state(.file, square: true), lastTried: now - PortraitCover.retryAfter - 1, now: now))
    for (name, w, h) in [("a trade paperback", 0.67, 1.0), ("a mass-market", 0.62, 1.0), ("a tall hardback", 0.72, 1.0),
                         ("a 2:3 scan", 2.0, 3.0)] {
        check("\(name) is a jacket", PortraitCover.isJacket(width: w, height: h))
    }
    for (name, w, h) in [("audiobook art", 1.0, 1.0), ("a nearly square one", 0.95, 1.0), ("a banner", 3.0, 1.0),
                         ("a sliver", 0.2, 1.0), ("no size", 0.0, 0.0)] {
        check("\(name) is not a jacket", !PortraitCover.isJacket(width: w, height: h))
    }
    check("what the rule calls square is never a jacket",
          !PortraitCover.isJacket(width: 1.08, height: 1.0) && CoverRule.isSquare(width: 1.08, height: 1.0))
}
