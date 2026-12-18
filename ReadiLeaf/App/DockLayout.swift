import Foundation

/// Where everything in the dock is, as the dock folds and opens — worked out by hand so the strip and the tabs *swap
/// places* in one continuous move and not as one picture replaced by another:
///
///   open     [ strip ]              the strip stands above the tab row, on one surface
///            [ Read  Library  BookMaster ]
///   folded   [ ◉ ][ strip ]         the tabs have drawn in to the one you are on, and the strip has dropped into their row
///
/// `fold` runs from 0 (open) to 1 (folded) and every position here is a straight line between the two ends, so the dock
/// is drawn at any value between and a spring can carry it past either. Rects are measured in points from the dock's
/// bottom-leading corner (`y` goes up). Pure, so the Linux checks hold it to its shape.
struct DockLayout: Equatable {
    struct Rect: Equatable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        func inset(by amount: Double) -> Rect {
            Rect(x: x + amount, y: y + amount, width: max(0, width - 2 * amount), height: max(0, height - 2 * amount))
        }

        static func mix(_ a: Rect, _ b: Rect, _ t: Double) -> Rect {
            Rect(x: DockLayout.mix(a.x, b.x, t), y: DockLayout.mix(a.y, b.y, t),
                 width: DockLayout.mix(a.width, b.width, t), height: DockLayout.mix(a.height, b.height, t))
        }
    }

    /// How wide the dock is when open.
    var width: Double
    /// 0 with no strip (nothing playing) to 1 with it: the strip comes and goes by growing out of the tabs.
    var presence = 1.0
    /// 0 open, 1 folded.
    var fold = 0.0
    /// The tab you are on, as its index; between two while the lozenge slides.
    var selection = 0.0
    var tabCount = 3

    // MARK: Measures

    /// The tab row's block, its buttons and the room round them; the strip's block, with its room.
    nonisolated static let tabsBlock = 62.0
    nonisolated static let stripBlock = 66.0
    nonisolated static let tabHeight = 50.0
    nonisolated static let tabsInset = 6.0
    nonisolated static let stripHeight = 54.0
    /// The folded row, the round button of the tab you are on, and the room beside it.
    nonisolated static let foldedHeight = 56.0
    nonisolated static let circle = 52.0
    nonisolated static let circleInset = 2.0
    /// What the strip keeps clear of at its sides when open, and beside the round button when folded.
    nonisolated static let stripSide = 12.0
    nonisolated static let stripBesideCircle = 58.0

    /// The tallest the dock stands: the strip and the tabs.
    nonisolated static let tallest = tabsBlock + stripBlock

    /// How tall the dock stands once it has settled open or folded — what a tab's content leaves room for.
    static func settledHeight(hasStrip: Bool, folded: Bool) -> Double {
        folded ? foldedHeight : tabsBlock + (hasStrip ? stripBlock : 0)
    }

    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    private var open: Double { 1 - min(max(fold, 0), 1) }
    private var folding: Double { min(max(fold, 0), 1) }
    private var here: Double { min(max(presence, 0), 1) }

    // MARK: The surface

    /// The height the surface stands open at the strip's presence: the tabs, and as much of the strip as is there.
    var openHeight: Double { Self.tabsBlock + Self.stripBlock * here }

    /// Folded, the surface is the whole row with a strip beside the round button, or just the round button's pill.
    var foldedWidth: Double { Self.mix(Self.foldedHeight, width, here) }

    var surface: Rect {
        Rect(x: 0, y: 0, width: Self.mix(width, foldedWidth, folding), height: Self.mix(openHeight, Self.foldedHeight, folding))
    }

    // MARK: The strip

    /// The strip's rect: above the tabs open, in the tab row's place folded. Rising into place as it arrives, and
    /// never past the surface it grows out of — open, its top starts at the tabs' top as the surface grows from
    /// their block; folded, its width is what the folded surface leaves beside the round button.
    var strip: Rect {
        let open = Rect(x: Self.stripSide, y: Self.tabsBlock - Self.stripHeight + (Self.stripHeight + 4) * here,
                        width: width - 2 * Self.stripSide, height: Self.stripHeight)
        let folded = Rect(x: Self.stripBesideCircle, y: (Self.foldedHeight - Self.stripHeight) / 2,
                          width: max(0, Self.mix(Self.foldedHeight, width, here) - Self.stripBesideCircle - Self.stripSide),
                          height: Self.stripHeight)
        return Rect.mix(open, folded, folding)
    }

    /// How much of the strip shows: it fades up as it arrives, and is whole once there.
    var stripOpacity: Double { min(1, max(0, (here - 0.3) / 0.7)) }

    // MARK: The tabs

    /// The width of one tab open.
    var slot: Double { (width - 2 * Self.tabsInset) / Double(max(tabCount, 1)) }

    /// The round button the tab you are on draws in to.
    var round: Rect { Rect(x: Self.circleInset, y: 2, width: Self.circle, height: Self.circle) }

    func openTab(_ index: Int) -> Rect {
        Rect(x: Self.tabsInset + Double(index) * slot, y: Self.tabsInset, width: slot, height: Self.tabHeight)
    }

    /// Tab `index`'s rect: its place in the row open, the round button's folded — every tab draws in to it.
    func tab(_ index: Int) -> Rect { Rect.mix(openTab(index), round, folding) }

    /// The lozenge behind the tab you are on, which slides as `selection` does and draws in to a circle folded.
    var lozenge: Rect {
        let open = Rect(x: Self.tabsInset + selection * slot, y: Self.tabsInset, width: slot, height: Self.tabHeight)
        return Rect.mix(open, round, folding).inset(by: 4 * folding)
    }

    /// The tab you are on stays; the others fade as the row draws in.
    func opacity(ofTab index: Int) -> Double {
        isSelected(index) ? 1 : 1 - min(1, folding * 2.5)
    }

    /// The names fade first.
    var labelOpacity: Double { 1 - min(1, folding * 2.2) }

    func isSelected(_ index: Int) -> Bool { index == Int(selection.rounded()) }

    /// How far above and below the middle of a tab's rect the icon and the name stand while open (they meet in the
    /// middle, the icon alone, folded).
    var iconLift: Double { 7 * open }
    var labelDrop: Double { 14 * open }
}
