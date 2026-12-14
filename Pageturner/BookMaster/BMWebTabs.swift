import SwiftUI

/// The BookMaster tab: one BookMaster page at a time, behind one bar. The shelf, Together and the stats are drawn
/// here (`BMNativePages.swift`, from the copy of the shelf and the notices the app keeps, and the phone's own reading
/// log); the chat, and BookMaster's other pages — Today, Find a Book, Series, Wrapped, Profile — are BookMaster's own
/// pages, each in a web view of its own (`BMWebPages`), so a page is where it was left. The title at the top is the
/// menu of every page (`BMWebNav`). Pageturner draws what is around a page: the tab bar, the notifications bell, the
/// settings button, the banners and the floating chat button.
///
/// Every page is a state of this tab rather than something put over it: a menu item that presented a screen was
/// refused without a word while the menu was still going away, which left the reader on the page they were on.
struct BookMasterTabView: View {
    @Environment(AppRouter.self) private var router

    /// The page the tab shows, kept here so a choice from the title menu redraws the tab at once. `AppRouter.bmPage`
    /// stays the same page, for whatever opens the tab at one (a notice, a link) and for where the reader is said to
    /// be; this is what the tab itself draws from.
    @State private var page: BMWebNav = .tab(.shelf)

    var body: some View {
        BMWebTabView(page: $page)
            .onAppear { page = router.bmPage }
            .onChange(of: router.bmPage) { _, next in page = next }
    }
}

struct BMWebTabView: View {
    @Binding var page: BMWebNav
    @Environment(AppRouter.self) private var router
    @State private var showInbox = false
    private let bookMaster = BookMaster.shared
    private let inbox = BMInboxStore.shared

    var body: some View {
        NavigationStack {
            Group {
                if bookMaster.isLinked {
                    content.id(page)
                } else {
                    ScrollView { BMLinkPrompt().padding(16).ptReadableWidth() }
                        .ptPage()
                }
            }
            .navigationTitle("BookMaster")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showInbox) { BMInboxView() }
            .toolbar { barItems }
        }
    }

    /// The page on screen, drawn where it belongs: the three the app draws itself, the chat, or a place's own page.
    @ViewBuilder
    private var content: some View {
        switch page {
        case .tab(.shelf):
            BMShelfPage()
        case .tab(.together):
            BMTogetherPage()
        case .tab(.stats):
            BMStatsPage()
        case .tab(.chat):
            BMWebTabContent(page: BMWebPages.shared.tab(.chat))
        case let .place(place):
            BMWebTabContent(page: BMWebPages.shared.place(place))
        }
    }

    /// BookMaster's own page behind what is on screen, where it is a web page. Nil for the pages drawn here, which
    /// have none: asking a native page for a web view made a `WKWebView` that was never shown.
    private var webPage: BMWebPage? {
        switch page {
        case .tab(.chat): return BMWebPages.shared.tab(.chat)
        case let .place(place): return BMWebPages.shared.place(place)
        default: return nil
        }
    }

    /// The page the title menu marks: the one on screen, or — in the chat — the page it has been sent to.
    private var current: BMWebNav {
        guard case .tab(.chat) = page else { return page }
        return BMWebPages.shared.tab(.chat).currentURL.flatMap { BMWebNav.at(path: $0.path) } ?? page
    }

    /// Back through the page's own history while it has one; out of a place to the tab page it was opened from; the
    /// notifications bell and the other apps; the page menu as the title; Settings. The same on every page.
    @ToolbarContentBuilder
    private var barItems: some ToolbarContent {
        if bookMaster.isLinked {
            if let back = backAction {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: back) { Label("Back", systemImage: "chevron.backward") }
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                let unread = inbox.unreadCount
                Button { showInbox = true } label: {
                    Image(systemName: unread > 0 ? "bell.badge.fill" : "bell")
                }
                .accessibilityLabel(unread > 0 ? "Notifications, \(unread) unread" : "Notifications")
            }
            ToolbarItem(placement: .topBarLeading) {
                // the other apps: BookMaster is this tab
                Menu {
                    ForEach(BMWebApp.allCases.filter { $0 != .bookmaster }) { app in
                        Button { router.browser = BMWebLaunch(app: app, url: nil) } label: {
                            Label(app.name, systemImage: app.symbol)
                        }
                    }
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
                .accessibilityLabel("Open Kindred or Quest Log")
            }
            ToolbarItem(placement: .principal) { pageMenu }
        }
        SettingsToolbarItem(router: router)
    }

    /// Where Back leads, when it leads anywhere: through the page's own history first, so a book opened in Today can
    /// be left; then out of a place, to the tab page it came from.
    private var backAction: (() -> Void)? {
        if let web = webPage, web.canGoBack { return { web.goBack() } }
        if case .place = page { return { go(router.bmReturn) } }
        return nil
    }

    /// Every BookMaster page, once: the title says which is on screen.
    private var pageMenu: some View {
        Menu {
            ForEach(BMWebNav.all) { nav in
                Button { go(nav) } label: {
                    if nav == current {
                        Label(nav.title, systemImage: "checkmark")
                    } else {
                        Text(nav.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(current.title).font(.headline)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel("BookMaster page")
        .accessibilityValue(current.title)
    }

    /// Every page is a state of this tab: the three drawn here and the chat switch to their page, a place to
    /// BookMaster's own page in the tab's web view, with Back out of it. Chosen again, a page starts over.
    private func go(_ nav: BMWebNav) {
        if nav == page {
            webPage?.open()
            return
        }
        if case .tab = page, case .place = nav { router.bmReturn = page }
        page = nav
        router.bmPage = nav
    }
}

/// A BookMaster page in a web view of its own, kept alive so a page is where it was left: a progress bar while it
/// loads, and the way to try again when it could not.
struct BMWebTabContent: View {
    let page: BMWebPage

    var body: some View {
        ZStack(alignment: .top) {
            BMWebHost(page: page)
            if page.isLoading, page.progress < 1 {
                ProgressView(value: page.progress)
                    .progressViewStyle(.linear)
                    .tint(Color.ptAccent)
            }
            if let failure = page.failure {
                failureView(failure)
            }
        }
        .onAppear { page.openIfNeeded() }
    }

    private func failureView(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Couldn’t open BookMaster", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { page.reload() }
                .ptButtonStyle(prominent: true)
        }
        .background(Color(.systemBackground))
    }
}

/// The chat as a full page over the app, for the floating button: BookMaster's chat page — the shared room, with
/// Quest Log's own beside it. Once the page says it has drawn its own header (who you are talking to, the rooms, an
/// X), that is the only one, as in Kindred and Quest Log; the X leaves for an address caught here, which closes this.
/// Until then — while it loads, when it could not, on a page that never says so, or anywhere else (a sign-in) — the
/// app's own bar is the way back. With the page's header the only one, the strips above and below it (the status bar's
/// and the home indicator's) wear the page's own colour, so it runs to the edges.
struct BMChatScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cameFrom = "library"
    private let notifier = Notifier.shared

    var body: some View {
        let page = BMWebPages.shared.tab(.chat)
        let own = page.hasOwnClose && page.failure == nil && page.currentURL.map(BMWebPolicy.isChat) == true
        return NavigationStack {
            BMWebTabContent(page: page)
                .background { edges(own ? page.pageColor : nil) }
                .navigationTitle("Chat")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: {
                            Label("Back", systemImage: "chevron.left")
                        }
                    }
                }
                .toolbar(own ? .hidden : .visible, for: .navigationBar)
        }
        .onAppear {
            page.onClose = { dismiss() }
            if BookMaster.shared.place != "chat" { cameFrom = BookMaster.shared.place }
            BookMaster.shared.place = "chat"
        }
        .onDisappear {
            page.onClose = nil
            BookMaster.shared.place = cameFrom
        }
        // what comes in while the chat is the one in view is read as it comes: its dot stays away
        .onChange(of: notifier.chatUnread?.id) { _, id in
            if id != nil { notifier.noteChatOpened() }
        }
    }

    /// Behind the page, out to the screen's edges: its own colour, or the app's paper while it names none.
    private func edges(_ colour: UIColor?) -> some View {
        Color(uiColor: colour ?? .systemBackground).ignoresSafeArea()
    }
}

/// One of the suite's web apps, full screen over the app: where a tapped notification, or a link from a page into
/// Kindred or Quest Log, leads.
struct BMWebBrowserScreen: View {
    let launch: BMWebLaunch
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BMWebBrowserView(launch: launch)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

/// What a BookMaster tab shows before an account is linked: the pitch, on the suite's poured hero, and the way in.
struct BMLinkPrompt: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .accessibilityHidden(true)
                PTEyebrow("BookMaster", colour: .white.opacity(0.92))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Your reading life, together")
                    .font(.ptDisplay(.largeTitle))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Link BookMaster to see your shelf, streaks and the other reader.")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                Label("Progress follows you between devices", systemImage: "arrow.triangle.2.circlepath")
                Label("Goals, streaks and your year in books", systemImage: "chart.bar.fill")
                Label("A shared shelf and chat with your reading partner", systemImage: "person.2.fill")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white.opacity(0.92))
            Button { router.showLink = true } label: {
                Label("Link BookMaster", systemImage: "link")
                    .frame(maxWidth: .infinity)
                    // hug the button's edges at giant text instead of breaking mid-title
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75)
            }
            .buttonStyle(PTHeroButtonStyle())
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .ptHero()
    }
}
