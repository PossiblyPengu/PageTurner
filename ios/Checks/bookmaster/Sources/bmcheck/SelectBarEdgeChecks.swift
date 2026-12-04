import Foundation

/// When the select bar's row shows that there is more past its trailing edge (`SelectBarEdge`): a 402 pt phone's 386 pt
/// of glass, and the row's five 84 pt entries with 4 pt gaps — 452 pt with Download, 364 pt without it.
func selectBarEdgeChecks() {
    section("Select bar edge")

    check("a row that fits has no edge", !SelectBarEdge.more(contentMinX: 0, contentWidth: 364, viewport: 386))
    check("a row that runs past the glass does", SelectBarEdge.more(contentMinX: 0, contentWidth: 452, viewport: 386))
    check("part way along", SelectBarEdge.more(contentMinX: -20, contentWidth: 452, viewport: 386))

    // 452 - 66 = 386: the row's end sits exactly on the glass's edge
    check("with a hair to go", SelectBarEdge.more(contentMinX: -64, contentWidth: 452, viewport: 386))
    check("a point short of the end counts as the end", !SelectBarEdge.more(contentMinX: -65, contentWidth: 452, viewport: 386))
    check("scrolled to the end", !SelectBarEdge.more(contentMinX: -66, contentWidth: 452, viewport: 386))
    check("past the end (the bounce) is no edge either", !SelectBarEdge.more(contentMinX: -80, contentWidth: 452, viewport: 386))
    check("the bounce at the start is still an edge", SelectBarEdge.more(contentMinX: 12, contentWidth: 452, viewport: 386))

    check("nothing measured yet is no edge", !SelectBarEdge.more(contentMinX: 0, contentWidth: 0, viewport: 386))
    check("no glass measured yet is no edge", !SelectBarEdge.more(contentMinX: 0, contentWidth: 452, viewport: 0))
    check("half a point wider than the glass is not worth a chevron",
          !SelectBarEdge.more(contentMinX: 0, contentWidth: 386.5, viewport: 386))

    // the same row on a wide screen: the bar is centred and never scrolls, so there is nothing to signpost
    check("a row that fits a wider glass has no edge", !SelectBarEdge.more(contentMinX: 0, contentWidth: 452, viewport: 600))
}
