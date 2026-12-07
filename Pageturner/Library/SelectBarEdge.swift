import Foundation

/// When the select bar's sideways scroll says there is more: the row's trailing edge fades under the glass and a chevron
/// marks the way, and both go as soon as the last entry is in view — nothing should promise entries that are not there.
/// Pure, so the arithmetic can be checked on Linux (`SelectBarEdgeChecks`).
enum SelectBarEdge {
    /// A point of slack: a scroll view that lands a hair short of its end must not keep the affordance up.
    static let slack: Double = 1

    /// `contentMinX` and `contentWidth` are the entries' frame inside the scroll view — `contentMinX` turns negative as
    /// the row is scrolled along — and `viewport` is the glass the row is seen through. A row not measured yet, or a
    /// scroll view not laid out yet, shows nothing rather than flashing a chevron.
    static func more(contentMinX: Double, contentWidth: Double, viewport: Double) -> Bool {
        guard contentWidth > 0, viewport > 0 else { return false }
        return contentMinX + contentWidth > viewport + slack
    }
}
