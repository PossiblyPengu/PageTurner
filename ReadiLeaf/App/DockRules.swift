import Foundation

/// When the dock folds to one row and when it opens again, from how the page under it is scrolled — the rule the
/// system's own tab bar follows on iOS 26 (it shrinks on the way down, comes back on the way up), written down here
/// because the dock is the app's own. Pure, so `Checks` runs it.
enum DockScroll {
    /// How far a scroll has to go one way before the dock answers: a flick that wobbles does not make it flutter.
    static let travel = 28.0
    /// Within this of the top of the page the dock is always open.
    static let top = 16.0

    /// What is known between one reading and the next.
    struct State: Equatable {
        var minimised = false
        /// A reading has been made: the first one only says where the page is.
        var seen = false
        /// Where the page was at the last reading, and where the run in the present direction began.
        var last = 0.0
        var anchor = 0.0
        var down = false
    }

    /// Where the page is: `offset` from its top (0 at rest, negative while it is pulled down), and `limit`, the offset
    /// its end is at (0 or less for a page that fits and does not scroll).
    struct Reading: Equatable {
        var offset: Double
        var limit: Double
    }

    static func next(_ state: State, _ reading: Reading) -> State {
        var s = state
        let y = reading.offset
        guard y.isFinite, reading.limit.isFinite else { return s }
        // at the top (or pulled past it) there is nothing to get out of the way of
        if y <= top {
            s.minimised = false
            s.seen = true
            s.last = y; s.anchor = y; s.down = false
            return s
        }
        // the first sight of a page (a tab just opened, a screen pushed) is where it stands, not a scroll to it
        if !s.seen {
            s.seen = true
            s.last = y; s.anchor = y
            return s
        }
        // the bounce past the end of a page says nothing about which way the reader is going
        if reading.limit > 0, y >= reading.limit {
            s.last = y
            return s
        }
        let delta = y - s.last
        guard delta != 0 else { return s }
        let down = delta > 0
        if down != s.down { s.down = down; s.anchor = s.last }
        s.last = y
        if down, !s.minimised, y - s.anchor >= travel { s.minimised = true }
        if !down, s.minimised, s.anchor - y >= travel { s.minimised = false }
        return s
    }
}

/// The unread count on the BookMaster tab: nothing for none, "99+" past two figures.
enum DockBadge {
    static func text(_ count: Int) -> String? {
        count <= 0 ? nil : count > 99 ? "99+" : "\(count)"
    }
}
