import SwiftUI

/// BookMaster's chat as Pageturner's page — the very page the web shows (`BMWebTab.chat`), drawn alone, so there
/// is no second copy of it here to keep in step. Its shelf, Together and the stats are drawn here instead
/// (`BMNativePages.swift`, from the copy of the shelf and the notices the app keeps, and the phone's own reading log);
/// Pageturner draws what is around a page: the tab bar, the notifications bell, the settings button, the banners and
/// the floating chat button.
/// The BookMaster tab: every BookMaster page from one menu, its title at the top (`BMWebNav`) — the chat in a web view
/// of its own (`AppRouter.bmPage`), the shelf, Together and the stats drawn here, and a place over the app. There used
/// to be a switch for three of them, a "BookMaster pages" menu that listed them again, and BookMaster itself in the
/// "Open an app" menu: three ways to the same pages.
struct BookMasterTabView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        BMWebTabView(tab: router.bmPage)
    }
}

struct BMWebTabView: View {
    let tab: BMWebTab
    @Environment(AppRouter.self) private var router
    @State private var showInbox = false
    private let bookMaster = BookMaster.shared
    private let inbox = BMInboxStore.shared

    var body: some View {
        NavigationStack {
            Group {
                if bookMaster.isLinked {
                    // the shelf, Together and the stats are drawn here, from the copy the app keeps; the chat is
                    // still BookMaster's own page
                    switch tab {
                    case .shelf:
                        BMShelfPage().id(tab)
                    case .together:
                        BMTogetherPage().id(tab)
                    case .stats:
                        BMStatsPage().id(tab)
                    case .chat:
                        BMWebTabContent(tab: tab)
                            .id(tab)
                    }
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

    /// The page this tab keeps — made only when a linked reader's toolbar asks for it, and only the chat has one:
    /// asking a native page for its web view made a `WKWebView` that was never shown.
    private var page: BMWebPage { BMWebPages.shared.tab(tab) }

    /// The page on screen, by its address; the tab's own until it has loaded. A page drawn here has no web
    /// history, so it is the tab itself.
    private var current: BMWebNav {
        guard tab == .chat else { return .tab(tab) }
        return page.currentURL.flatMap { BMWebNav.at(path: $0.path) } ?? .tab(tab)
    }

    /// Back through the pages the tab has been sent to; the notifications bell and the other apps; the page menu as
    /// the title; Settings. The same on every page.
    @ToolbarContentBuilder
    private var barItems: some ToolbarContent {
        if bookMaster.isLinked {
            if tab == .chat, page.canGoBack {
                ToolbarItem(placement: .topBarLeading) {
                    Button { page.goBack() } label: { Label("Back", systemImage: "chevron.backward") }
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

    /// A tab is shown where it is drawn: the shelf, Together and the stats natively, the chat in its own page (chosen
    /// again, the chat starts over). A place has no native page, so on a native tab it opens BookMaster's own page over
    /// the app, and in the chat's page while the chat is on screen.
    private func go(_ nav: BMWebNav) {
        switch nav {
        case let .tab(other):
            if other != tab {
                router.bmPage = other
            } else if other == .chat {
                page.open()
            }
        case let .place(place):
            if tab == .chat {
                page.open(place.url)
            } else {
                router.browser = BMWebLaunch(app: .bookmaster, url: place.url)
            }
        }
    }
}

/// A BookMaster page in a web view of its own, kept alive so a tab is where it was left: a progress bar while it
/// loads, and the way to try again when it could not.
struct BMWebTabContent: View {
    let tab: BMWebTab

    var body: some View {
        // grouped, so no one expression is a long chain the compiler has to solve at once
        let page = BMWebPages.shared.tab(tab)
        return ZStack(alignment: .top) {
            BMWebHost(page: page)
            if page.isLoading, page.progress < 1 {
                ProgressView(value: page.progress)
                    .progressViewStyle(.linear)
                    .tint(Color.ptAccent)
            }
            if let failure = page.failure {
                failureView(failure, page: page)
            }
        }
        .onAppear { page.openIfNeeded() }
    }

    private func failureView(_ message: String, page: BMWebPage) -> some View {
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
            BMWebTabContent(tab: .chat)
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
