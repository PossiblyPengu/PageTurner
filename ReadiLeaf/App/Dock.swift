import SwiftUI

// The dock: the app's tab bar and its mini player as ONE glass surface. The system's tab bar cannot be joined to anything
// drawn beside it (the two were separate capsules of different widths, one stacked on the other, and the strip's
// progress bar ran through its own words), so the tab bar is the app's own — the `TabView` still holds every tab's
// state, its bar is only hidden (`systemTabBarHidden`) — and the strip is a row of the same surface, above the tabs:
//
//   open     [ mini player ]       one rounded surface that grows up out of the tabs when something plays
//            [ Read  Library  BookMaster ]
//   folded   [ ◉ ][ mini player ]  one row, once the page under it has been scrolled down: the tabs draw in to the tab
//                                  you are on, which opens the dock again, as does scrolling back up
//
// The two swap places in ONE move: the strip drops from above the tabs into their row as the tabs draw in to the round
// button, and back up again as it opens. It is not one picture replaced by another — every part's place is a line
// between its two ends (`DockLayout`, pure and Linux-checked), `DockSurface` is `Animatable` over how far folded it is, so
// a spring carries every part together and the surface, the strip, the lozenge and the icons are always where they should
// be. The same drives the strip's arrival (it grows out of the tabs and rises into place) and the lozenge's slide from
// tab to tab. It takes a breath of the playing book's colour, and the reader and the select bar ask it to step aside
// (`ptDockHidden`).

// MARK: - State

/// What the dock is doing, shared by the dock itself and every screen that gives way to it.
@MainActor
@Observable
final class DockState {
    /// Folded to its one row by scrolling down.
    var minimised = false
    /// How tall the dock stands (what the tabs leave room for), as it was last drawn.
    var height: CGFloat = 0
    /// Screens that have asked for the dock to step aside, by who asked.
    private var hiders: [UUID: Bool] = [:]
    @ObservationIgnored private var scroll = DockScroll.State()

    var hidden: Bool { hiders.values.contains(true) }
    /// The room the content of a tab leaves at its bottom: the dock, while it is there.
    var reserved: CGFloat { hidden ? 0 : height }

    func hide(_ asker: UUID, _ hidden: Bool) {
        if hiders[asker] != hidden { hiders[asker] = hidden }
    }

    func forget(_ asker: UUID) {
        if hiders[asker] != nil { hiders[asker] = nil }
    }

    /// The page under the dock moved.
    func scrolled(_ reading: DockScroll.Reading) {
        let next = DockScroll.next(scroll, reading)
        scroll = next
        if next.minimised != minimised { minimised = next.minimised }
    }

    /// A tab or screen of its own starts open: what was folded on the last page says nothing of this one.
    func open() {
        scroll = DockScroll.State()
        if minimised { minimised = false }
    }
}

// MARK: - What the screens say to it

extension View {
    /// The dock steps aside while this is on screen and `hidden` is true — the reader with its chrome down, the select
    /// bar that takes the bottom edge, a web page.
    func ptDockHidden(_ hidden: Bool = true) -> some View { modifier(DockHider(hidden: hidden)) }

    /// This scroll view folds the dock on the way down and opens it on the way up (iOS 18; before that the dock stays open).
    @ViewBuilder
    func ptDockScroll() -> some View {
        if #available(iOS 18.0, *) { modifier(DockScrollWatch()) } else { self }
    }

    /// A tab's content leaves the dock its room at the bottom.
    func ptDockRoom() -> some View { modifier(DockRoom()) }

    /// The system's own tab bar, which the dock replaces: hidden on every tab (iOS 18 renamed the modifier).
    @ViewBuilder
    fileprivate func systemTabBarHidden() -> some View {
        if #available(iOS 18, *) {
            toolbarVisibility(.hidden, for: .tabBar)
        } else {
            toolbar(.hidden, for: .tabBar)
        }
    }

    /// A tab's content, bound to the dock: the system's bar hidden, the dock's room kept clear.
    func ptDocked() -> some View { systemTabBarHidden().ptDockRoom() }
}

private struct DockHider: ViewModifier {
    @Environment(DockState.self) private var dock: DockState?
    let hidden: Bool
    @State private var asker = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { dock?.hide(asker, hidden) }
            .onChange(of: hidden) { _, now in dock?.hide(asker, now) }
            .onDisappear { dock?.forget(asker) }
    }
}

@available(iOS 18.0, *)
private struct DockScrollWatch: ViewModifier {
    @Environment(DockState.self) private var dock: DockState?

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: DockScroll.Reading.self) { geometry in
            let insets = geometry.contentInsets
            return DockScroll.Reading(
                offset: Double(geometry.contentOffset.y + insets.top),
                limit: Double(geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height))
        } action: { _, reading in
            dock?.scrolled(reading)
        }
    }
}

private struct DockRoom: ViewModifier {
    @Environment(DockState.self) private var dock: DockState?

    func body(content: Content) -> some View {
        let room = dock?.reserved ?? 0
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: room)
                .allowsHitTesting(false)
                .ptAnimation(.spring(duration: 0.45, bounce: 0.1), value: room)
        }
    }
}

/// The colour (0xRRGGBB) the playing book gives the dock's glass, told by the strip that knows its cover.
struct DockTintKey: PreferenceKey {
    static var defaultValue: Int? { nil }
    static func reduce(value: inout Int?, nextValue: () -> Int?) { value = value ?? nextValue() }
}

// MARK: - The tabs

extension AppTab {
    /// Left to right.
    static let order: [AppTab] = [.reading, .library, .bookmaster]

    var title: String {
        switch self {
        case .reading: "Read"
        case .library: "Library"
        case .bookmaster: "BookMaster"
        }
    }

    var symbol: String {
        switch self {
        case .reading: "book.fill"
        case .library: "square.grid.3x3.fill"
        case .bookmaster: "person.2.fill"
        }
    }
}

// MARK: - The dock

/// The tab bar and the strip above it, as one surface. `mini` is the strip (a `MiniPlayer` or `NarrationMiniPlayer`),
/// drawn only while `hasMini`.
struct DockView<Mini: View>: View {
    @Environment(AppRouter.self) private var router
    let dock: DockState
    /// The unread count on the BookMaster tab; 0 for none.
    let unread: Int
    let hasMini: Bool
    private let mini: () -> Mini

    init(dock: DockState, unread: Int, hasMini: Bool, @ViewBuilder mini: @escaping () -> Mini) {
        self.dock = dock
        self.unread = unread
        self.hasMini = hasMini
        self.mini = mini
    }

    /// How many times each tab has been tapped: its icon bounces for each.
    @State private var taps: [AppTab: Int] = [:]

    /// The dock is never wider than this, however wide the screen (an iPad).
    private static var widest: Double { 520 }
    /// What it keeps clear of the screen's sides and of the bottom.
    private static var side: Double { 12 }
    private static var bottom: Double { 4 }

    private var selection: Double { Double(AppTab.order.firstIndex(of: router.tab) ?? 0) }

    var body: some View {
        GeometryReader { proxy in
            let screen = Double(proxy.size.width)
            let width = max(0, min(screen - 2 * Self.side, Self.widest))
            DockSurface(
                width: width, presence: hasMini ? 1 : 0, fold: dock.minimised ? 1 : 0, selection: selection,
                folded: dock.minimised, unread: unread, taps: taps,
                choose: { tab in
                    taps[tab, default: 0] += 1
                    router.tab = tab
                },
                open: { dock.open() },
                mini: mini)
                // it comes and goes with the strip; folds and opens with the scroll; the lozenge follows the tab
                .ptAnimation(.spring(duration: 0.5, bounce: 0.14), value: hasMini)
                .ptAnimation(.spring(duration: 0.44, bounce: 0.1), value: dock.minimised)
                .ptAnimation(.spring(duration: 0.4, bounce: 0.18), value: router.tab)
                .frame(width: CGFloat(width), height: CGFloat(DockLayout.tallest))
                .padding(.bottom, CGFloat(Self.bottom))
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        // what the tabs' content leaves room for is where the dock settles, not where it is part way
        .onChange(of: DockLayout.settledHeight(hasStrip: hasMini, folded: dock.minimised), initial: true) { _, height in
            dock.height = CGFloat(height + Self.bottom)
        }
        // stepping aside: down and out of sight, and out of reach
        .offset(y: dock.hidden ? 180 : 0)
        .opacity(dock.hidden ? 0 : 1)
        .allowsHitTesting(!dock.hidden)
        .accessibilityHidden(dock.hidden)
        .ptAnimation(.smooth(duration: 0.32), value: dock.hidden)
        // a tab chosen is felt; and a tab reached any way (a book opened, the player) starts with the dock open
        .sensoryFeedback(.selection, trigger: router.tab)
        .onChange(of: router.tab) { dock.open() }
        // a screen of the tab itself — the reader, the audiobook's full player — starts with the dock open too:
        // a book opened from the Reading tab never changes the tab, and a list scrolled down left the dock folded
        .onChange(of: router.readerOpen) { dock.open() }
        .onChange(of: router.playerOpen) { dock.open() }
        // the keyboard goes over it, as it goes over the system's bar: it does not ride up on the keys
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}

/// The dock drawn at one `fold` (0 open … 1 folded), one `presence` of the strip (0 … 1) and one `selection` (the tab's
/// index, fractional while the lozenge slides). `Animatable`, so a change of any of them is drawn at every step between —
/// the strip and the tabs swap places in one move (`DockLayout` says where each part is).
private struct DockSurface<Mini: View>: View, Animatable {
    var width: Double
    var presence: Double
    var fold: Double
    var selection: Double
    /// Folded, once it has settled (what touches and VoiceOver go by), against `fold`, which is where it is part way.
    let folded: Bool
    let unread: Int
    let taps: [AppTab: Int]
    let choose: (AppTab) -> Void
    let open: () -> Void
    let mini: () -> Mini

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(fold, AnimatablePair(presence, selection)) }
        set { fold = newValue.first; presence = newValue.second.first; selection = newValue.second.second }
    }

    private var layout: DockLayout { DockLayout(width: width, presence: presence, fold: fold, selection: selection) }

    var body: some View {
        let l = layout
        ZStack(alignment: .bottomLeading) {
            // the lozenge behind the tab you are on
            place(Capsule().fill(Color.primary.opacity(0.1)), l.lozenge)
            if presence > 0.001 {
                place(mini().opacity(l.stripOpacity), l.strip)
            }
            ForEach(Array(AppTab.order.enumerated()), id: \.element) { index, tab in
                place(tabButton(tab, index: index, layout: l), l.tab(index))
                    .opacity(l.opacity(ofTab: index))
                    // folded, the one you are on is the button that opens the dock; the rest are not there
                    .allowsHitTesting(!folded || l.isSelected(index))
                    .accessibilityHidden(folded && !l.isSelected(index))
            }
        }
        .frame(width: CGFloat(width), height: CGFloat(DockLayout.tallest), alignment: .bottomLeading)
        .backgroundPreferenceValue(DockTintKey.self) { rgb in
            // one piece of glass the size of the surface, which takes a breath of the playing book's colour
            Color.clear
                .ptGlass(in: SurfaceShape(rect: l.surface), tint: rgb.map { Color(rgb: $0).opacity(0.3) })
                .frame(width: CGFloat(width), height: CGFloat(DockLayout.tallest))
        }
        // the touch area is the surface, not the whole frame: nothing above a folded dock is blocked
        .contentShape(SurfaceShape(rect: l.surface))
        // the glass settles its own edge a hair brighter than the page: a keyline keeps it a shape on a pale page
        .overlay {
            SurfaceShape(rect: l.surface).stroke(Color.primary.opacity(0.06), lineWidth: 0.5).allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }

    /// `view` at `rect` (points from the bottom-leading corner of the frame).
    private func place<V: View>(_ view: V, _ rect: DockLayout.Rect) -> some View {
        view
            .frame(width: CGFloat(rect.width), height: CGFloat(rect.height))
            .offset(x: CGFloat(rect.x), y: CGFloat(-rect.y))
    }

    private func tabButton(_ tab: AppTab, index: Int, layout l: DockLayout) -> some View {
        let selected = l.isSelected(index)
        return Button {
            if folded { open() } else { choose(tab) }
        } label: {
            ZStack {
                icon(tab).offset(y: CGFloat(-l.iconLift))
                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .offset(y: CGFloat(l.labelDrop))
                    .opacity(l.labelOpacity)
            }
            .foregroundStyle(abs(selection - Double(index)) < 0.5 ? Color.ptAccent : Color.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label(of: tab, selected: selected))
        .accessibilityHint(folded && selected ? "Shows the tabs" : "")
        .accessibilityAddTraits(selected && !folded ? .isSelected : [])
    }

    private func label(of tab: AppTab, selected: Bool) -> String {
        if folded && selected { return "\(tab.title), tabs" }
        return tab == .bookmaster && unread > 0 ? "\(tab.title), \(unread) unread" : tab.title
    }

    private func icon(_ tab: AppTab) -> some View {
        Image(systemName: tab.symbol)
            .font(.system(size: 21, weight: .semibold))
            .symbolEffect(.bounce, value: taps[tab, default: 0])
            .overlay(alignment: .topTrailing) {
                if tab == .bookmaster, let badge = DockBadge.text(unread) {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4.5)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Capsule().fill(Color.ptDanger))
                        .offset(x: 11, y: -6)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }
            .ptAnimation(.spring(duration: 0.35, bounce: 0.3), value: unread > 0)
    }
}

/// The surface as a shape: a rounded rectangle at `rect` (points from the bottom-leading corner of the view it fills), so
/// the glass, its keyline and its touch area are the surface's and not the frame's.
private struct SurfaceShape: Shape {
    var rect: DockLayout.Rect

    func path(in frame: CGRect) -> Path {
        let r = CGRect(x: frame.minX + CGFloat(rect.x), y: frame.maxY - CGFloat(rect.y + rect.height),
                       width: CGFloat(rect.width), height: CGFloat(rect.height))
        return RoundedRectangle(cornerRadius: 30, style: .continuous).path(in: r)
    }
}
