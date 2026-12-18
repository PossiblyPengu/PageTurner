import SwiftUI

// The dock: the app's tab bar and its mini player as ONE glass surface. The system's tab bar cannot be joined to anything
// drawn beside it (the two were separate capsules of different widths, one stacked on the other, and the strip's
// progress bar ran through its own words), so the tab bar is the app's own — the `TabView` still holds every tab's
// state, its bar is only hidden (`systemTabBarHidden`) — and the strip is a row of the same surface, above the tabs:
//
//   expanded   [ mini player ]      one rounded surface that grows up out of the tabs when something plays
//              [ Read  Library  BookMaster ]
//   folded     [ ◉ ][ mini player ] one row, once the page under it has been scrolled down — the tabs shrink to the tab
//                                   you are on, which opens the dock again, as does scrolling back up
//
// What the reader sees move: the surface rises (and falls) as the strip comes and goes, the strip's cover and words rise
// into it a beat later; the selected tab's lozenge slides to the tab tapped; the surface folds and opens with the scroll;
// and it takes a breath of the playing book's colour. Reader and select bar ask it to step aside (`ptDockHidden`).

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

private struct DockHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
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

    @Namespace private var lozenge
    /// How many times each tab has been tapped: its icon bounces for each.
    @State private var taps: [AppTab: Int] = [:]

    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 30, style: .continuous) }
    /// The dock is never wider than this, however wide the screen (an iPad).
    private static var widest: CGFloat { 520 }

    /// Folded to the tab you are on, with nothing playing: a pill at the leading edge, not a bar across the screen.
    private var pill: Bool { dock.minimised && !hasMini }

    var body: some View {
        HStack(spacing: 0) {
            surface
            if pill { Spacer(minLength: 0) }
        }
        .frame(maxWidth: Self.widest)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background {
            GeometryReader { Color.clear.preference(key: DockHeightKey.self, value: $0.size.height) }
        }
        .onPreferenceChange(DockHeightKey.self) { dock.height = $0 }
        // stepping aside: down and out of sight, and out of reach
        .offset(y: dock.hidden ? 180 : 0)
        .opacity(dock.hidden ? 0 : 1)
        .allowsHitTesting(!dock.hidden)
        .accessibilityHidden(dock.hidden)
        .ptAnimation(.smooth(duration: 0.32), value: dock.hidden)
        // it comes and goes with the strip; folds and opens with the scroll; the lozenge follows the tab
        .ptAnimation(.spring(duration: 0.5, bounce: 0.14), value: hasMini)
        .ptAnimation(.spring(duration: 0.42, bounce: 0.12), value: dock.minimised)
        .ptAnimation(.spring(duration: 0.4, bounce: 0.18), value: router.tab)
        // a tab chosen is felt; and a tab reached any way (a book opened, the player) starts with the dock open
        .sensoryFeedback(.selection, trigger: router.tab)
        .onChange(of: router.tab) { dock.open() }
        // the keyboard goes over it, as it goes over the system's bar: it does not ride up on the keys
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    // MARK: The surface

    /// Both rows on one piece of glass, which takes a breath of the playing book's colour.
    private var surface: some View {
        VStack(spacing: 0) {
            if dock.minimised {
                folded
            } else {
                if hasMini { strip.transition(Self.stripTransition) }
                tabs.transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }
        }
        .frame(maxWidth: pill ? nil : .infinity)
        .backgroundPreferenceValue(DockTintKey.self) { rgb in
            Color.clear.ptGlass(in: Self.shape, tint: rgb.map { Color(rgb: $0).opacity(0.3) })
        }
        .contentShape(Self.shape)
        // the glass settles its own edge a hair brighter than the page: a keyline keeps it a shape on a pale page
        .overlay { Self.shape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5).allowsHitTesting(false) }
        // the tint belongs to the strip: it is read from the strip even when the dock is folded
        .accessibilityElement(children: .contain)
    }

    /// The strip rises into the surface out of the tabs, a beat after the surface itself has begun to grow.
    private static var stripTransition: AnyTransition {
        .asymmetric(
            insertion: .offset(y: 18).combined(with: .scale(scale: 0.94, anchor: .bottom)).combined(with: .opacity)
                .animation(.spring(duration: 0.5, bounce: 0.2).delay(0.06)),
            removal: .scale(scale: 0.96, anchor: .bottom).combined(with: .opacity)
                .animation(.smooth(duration: 0.22)))
    }

    private var strip: some View {
        mini()
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }

    // MARK: The tab row

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.order, id: \.self) { tab in tabButton(tab) }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
    }

    private func tabButton(_ tab: AppTab) -> some View {
        let selected = router.tab == tab
        return Button {
            taps[tab, default: 0] += 1
            router.tab = tab
        } label: {
            VStack(spacing: 2) {
                icon(tab, selected: selected)
                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.ptAccent : Color.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background {
                // one lozenge, slid from tab to tab
                if selected {
                    Capsule()
                        .fill(Color.primary.opacity(0.1))
                        .matchedGeometryEffect(id: "lozenge", in: lozenge)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(tab == .bookmaster && unread > 0 ? "\(tab.title), \(unread) unread" : tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func icon(_ tab: AppTab, selected: Bool) -> some View {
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

    // MARK: Folded

    /// One row: the tab you are on (tap it to open the dock), and the strip beside it when something plays.
    private var folded: some View {
        HStack(spacing: 0) {
            Button {
                dock.open()
            } label: {
                Image(systemName: router.tab.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.ptAccent)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Color.primary.opacity(0.1)).padding(4))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("\(router.tab.title), tabs")
            .accessibilityHint("Shows the tabs")
            if hasMini {
                mini()
                    .padding(.leading, 4)
                    .padding(.trailing, 12)
                    .padding(.vertical, 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }
        }
        .padding(.leading, 2)
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
    }
}
