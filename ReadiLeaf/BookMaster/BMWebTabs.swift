import SwiftUI

/// The BookMaster tab — the reader's reading year, bound as a book: its contents at the root (the year book's cover
/// and its chapters) and, opened from there, a page for each chapter (`BMPage`), drawn natively from what the bridge
/// answers (`BMNative.swift`, `BookMasterPages.swift`). A book, a series, the notifications, the badges and the quotes
/// open below a chapter (`AppRouter.bmPath` of `BMDestination`). The title names the chapter on screen in a menu of the
/// contents and the chapters; only the chat is still BookMaster's own page (`BMChatScreen`): Quest Log's room in it is
/// Quest Log's encrypted page, and the app holds no keys. ReadiLeaf draws what is around a page: the tab bar, the
/// notifications bell, Kindred and Quest Log, Settings.
struct BookMasterTabView: View {
    @Environment(AppRouter.self) private var router
    private let bookMaster = BookMaster.shared
    private let inbox = BMInboxStore.shared

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.bmPath) {
            Group {
                if bookMaster.isLinked {
                    BMContentsPage()
                } else {
                    ScrollView { BMLinkPrompt().padding(16).ptReadableWidth() }
                        .ptPage()
                }
            }
            .navigationTitle(router.bmPage?.title ?? "Contents")
            .navigationBarTitleDisplayMode(.inline)
            // inline below the chapters too: a pushed page left on the automatic mode drew its large title over its own
            // content (a series' "Series", "Badges"), since BMPageScroll's content starts under the inline bar
            .navigationDestination(for: BMDestination.self) { destination(for: $0).navigationBarTitleDisplayMode(.inline) }
            .toolbar { barItems }
        }
    }

    @ViewBuilder
    private func page(_ page: BMPage) -> some View {
        switch page {
        case .today: BMTodayPage()
        case .shelf: BMShelfPage()
        case .together: BMTogetherPage()
        case .progress: BMProgressPage()
        case .find: BMFindPage()
        case .series: BMSeriesPage()
        case .wrapped: BMWrappedPage()
        case .profile: BMProfilePage()
        }
    }

    @ViewBuilder
    private func destination(for destination: BMDestination) -> some View {
        switch destination {
        case let .chapter(chapter): page(chapter)
        case let .book(key): BMBookScreen(key: key)
        case let .series(id): BMSeriesScreen(id: id)
        case .inbox: BMInboxView()
        case .badges: BMBadgesPage()
        case .phoneStats: BMPhoneStatsPage().navigationTitle("On This iPhone")
        case .kept: BMKeptPage()
        }
    }

    /// The notifications bell and the other apps; the contents and the chapters as the title; Settings. The same on
    /// every page.
    @ToolbarContentBuilder
    private var barItems: some ToolbarContent {
        if bookMaster.isLinked {
            ToolbarItem(placement: .topBarLeading) {
                let unread = inbox.unreadCount
                Button { router.bmPath.append(.inbox) } label: {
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

    /// The reading year's contents and its chapters, once: the title says which is on screen. Choosing one opens it; the
    /// contents goes back to the year book's cover.
    private var pageMenu: some View {
        Menu {
            Button { router.showBookMasterContents() } label: {
                if router.bmPage == nil {
                    Label("Contents", systemImage: "checkmark")
                } else {
                    Label("Contents", systemImage: "book.closed")
                }
            }
            Divider()
            ForEach(BMPage.allCases) { page in
                Button { router.showBookMaster(page) } label: {
                    let chapter = "\(BMChapter.roman(BMChapter.number(of: page))) · \(page.title)"
                    if page == router.bmPage {
                        Label(chapter, systemImage: "checkmark")
                    } else {
                        Label(chapter, systemImage: page.symbol)
                    }
                }
            }
            Divider()
            Button { router.showChat = true; Notifier.shared.noteChatOpened() } label: {
                Label("Chat", systemImage: "bubble.left.and.bubble.right")
            }
        } label: {
            HStack(spacing: 4) {
                Text(router.bmPage?.title ?? "Contents").font(.headline)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel("BookMaster chapter")
        .accessibilityValue(router.bmPage?.title ?? "Contents")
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
        PTEmpty {
            Label("Couldn’t open BookMaster", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { page.reload() }
                .ptButtonStyle(prominent: true)
        }
        .background(PTRoom().ignoresSafeArea())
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
