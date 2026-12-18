import Foundation

// The dock folds on the way down and opens on the way up, and never flutters.
func runDockChecks() {
    section("Dock: folding with the scroll")
    func run(_ offsets: [Double], limit: Double = 5000, from start: DockScroll.State = .init()) -> DockScroll.State {
        offsets.reduce(start) { DockScroll.next($0, DockScroll.Reading(offset: $1, limit: limit)) }
    }
    func ramp(_ from: Double, _ to: Double, by step: Double = 4) -> [Double] {
        stride(from: from, through: to, by: from <= to ? step : -step).map { $0 }
    }

    check("a page at rest has the dock open", !run([0]).minimised)
    check("scrolling down past the travel folds it", run(ramp(20, 120)).minimised)
    check("a short scroll down does not", !run(ramp(20, 40)).minimised)
    let folded = run(ramp(20, 300))
    check("scrolling back up opens it once it has gone the travel", !run(ramp(300, 260), from: folded).minimised)
    check("a short pull back leaves it folded", run(ramp(300, 285), from: folded).minimised)
    check("the top of the page opens it whatever the direction", !run([300, 200, 10], from: folded).minimised)
    check("a pull past the top opens it", !run([-30], from: folded).minimised)
    check("a wobble of a few points does not flutter it", !run([100, 104, 99, 105, 98, 104, 97]).minimised)

    // the end of the page: the bounce there is not the reader turning round
    let atEnd = run(ramp(20, 400, by: 20), limit: 400)
    check("reaching the end leaves it folded", atEnd.minimised)
    check("the bounce back from the end does not open it", run([400, 420, 440, 420, 400, 395], limit: 400, from: atEnd).minimised)
    check("but scrolling up from the end does", !run(ramp(395, 300), limit: 400, from: atEnd).minimised)
    check("the first sight of a page folds nothing, however far down it already is", !run([600]).minimised)
    check("and the run is measured from there", !run(ramp(600, 620)).minimised && run(ramp(600, 640)).minimised)

    // each direction's run is measured from where it began
    var state = run(ramp(20, 200))
    check("down, folded", state.minimised)
    state = run(ramp(200, 190), from: state)
    state = run(ramp(190, 260), from: state)
    check("a small step back up before going on down stays folded", state.minimised)
    state = run(ramp(260, 200), from: state)
    check("and a real run back up opens it", !state.minimised)

    check("a reading that is not a number changes nothing", run([.nan, .infinity], from: folded) == folded)

    section("Dock: the unread badge")
    check("none says nothing", DockBadge.text(0) == nil && DockBadge.text(-3) == nil)
    check("a count is the count", DockBadge.text(1) == "1" && DockBadge.text(99) == "99")
    check("more than two figures is 99+", DockBadge.text(100) == "99+" && DockBadge.text(4000) == "99+")
}
