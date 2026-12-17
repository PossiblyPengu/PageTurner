import SwiftUI

/// Settings → BookMaster: the account this iPhone is linked to (or the way to link one), and what ReadiLeaf
/// sends to it. Notifications, chat and the web apps have their own pages.
struct BookMasterAccountPage: View {
    @EnvironmentObject private var library: LibraryStore
    @AppStorage("bm-share-place") private var sharePlace = true
    @AppStorage("bm-covers") private var sendCovers = true
    @AppStorage("bm-resume-ask") private var resumeAsk = true
    @AppStorage("bm-quotes-auto") private var quotesAuto = false
    @State private var working = false
    @State private var error: String?
    @State private var showLink = false
    @State private var confirmUnlink = false
    private let bookMaster = BookMaster.shared
    private let notifier = Notifier.shared

    var body: some View {
        PTForm {
            if let user = bookMaster.user {
                accountSection(user)
                sendingSection
                readingSection
                unlinkSection
            } else {
                linkSection
            }
            if let error {
                Section { Text(error).foregroundStyle(Color.ptDanger) }
            }
        }
        .navigationTitle("BookMaster")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLink) {
            BookMasterLinkSheet(
                onCode: { code in
                    showLink = false
                    Task { await finishLink(code) }
                },
                onCancel: { showLink = false })
        }
    }

    // MARK: Linked

    private func accountSection(_ user: BMUser) -> some View {
        Section {
            SettingsAccountRow(name: user.displayName ?? user.username, syncing: bookMaster.syncEnabled)
        }
    }

    /// The way out, last on the page, on its own.
    private var unlinkSection: some View {
        Section {
            Button("Unlink BookMaster", role: .destructive) { confirmUnlink = true }
                .alert("Unlink BookMaster?", isPresented: $confirmUnlink) {
                    Button("Unlink", role: .destructive) {
                        bookMaster.unlink()
                        library.clearBookMasterFields()
                        notifier.reset()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The link and queued pushes are forgotten.")
                }
        } footer: {
            Text("Your books and places stay on this iPhone.")
        }
    }

    /// What goes up to BookMaster as you read.
    private var sendingSection: some View {
        Section {
            Toggle("Send progress and sessions", isOn: Binding(
                get: { bookMaster.syncEnabled },
                set: { bookMaster.syncEnabled = $0 }
            ))
            Text(bookMaster.syncEnabled
                ? "Your reading progress and finished sessions go to BookMaster as you read and listen."
                : "Paused. Nothing is sent while you read; comments, suggestions and quotes still work.")
                .font(.footnote)
                .foregroundStyle(Color.ptMuted)
            Toggle("Tell the other reader where I am", isOn: $sharePlace)
            Toggle("Send my covers", isOn: $sendCovers)
            Toggle("Send new highlights as quotes", isOn: $quotesAuto)
            if quotesAuto {
                Text("Each highlight is also saved to BookMaster as a quote, once.")
                    .font(.footnote)
                    .foregroundStyle(Color.ptMuted)
            }
        } header: {
            PTRunningHead(title: "What ReadiLeaf sends")
        }
    }

    private var readingSection: some View {
        Section {
            Toggle("Ask to jump to BookMaster’s place", isOn: $resumeAsk)
        } header: {
            PTRunningHead(title: "Opening books")
        } footer: {
            Text("When BookMaster has you further on than this iPhone does.")
        }
    }

    // MARK: Not linked

    private var linkSection: some View {
        Section {
            SettingsAccountRow(name: nil)
            Button {
                showLink = true
            } label: {
                if working { ProgressView() } else { Text("Link BookMaster") }
            }
            .disabled(working)
        } footer: {
            Text("Your place syncs between ReadiLeaf and BookMaster, and the chat, the other reader, your shelf, goals and badges come with it.")
        }
    }

    /// The sheet gave back a code: spend it, then let the app know who it is now.
    private func finishLink(_ code: String) async {
        working = true
        error = nil
        defer { working = false }
        if let message = await BookMasterLinker.shared.finish(code: code) {
            error = "Couldn’t link BookMaster: \(message)"
        } else {
            await bookMaster.pullShelf(into: library)
            await bookMaster.beat()
        }
    }
}

/// Settings → Notifications: how ReadiLeaf tells you — a banner while it is open, the list to come back
/// to, and a notification (with ReadiLeaf's own icon) when it is not.
struct NotificationsSettingsPage: View {
    @AppStorage("bm-banners") private var banners = true
    @AppStorage("bm-badge") private var showBadge = true
    @AppStorage("bm-stay-connected") private var stayConnected = false
    /// The app's own reminder (`Reminders`): the switch, and the hour in minutes after midnight — 8:00 pm to
    /// start, read the same way by `AppPrefs.readReminderMinutes`.
    @AppStorage("read-remind") private var readReminder = false
    @AppStorage("read-remind-at") private var reminderMinutes = ReadingReminder.defaultMinutes
    /// The rest of the app's own notifications, one switch each (`NoticeKind.listed`, `AppPrefs.noticeOn`).
    @AppStorage("notify-plan") private var planNotices = true
    @AppStorage("notify-download") private var downloadNotices = true
    @AppStorage("notify-download-failed") private var failedNotices = true
    @AppStorage("notify-goal") private var goalNotices = true
    private let notifier = Notifier.shared
    private let inbox = BMInboxStore.shared
    private let bookMaster = BookMaster.shared

    var body: some View {
        PTForm {
            // the app's own come first — the reminder is what most people come here for — and are the reader's whether
            // or not BookMaster is linked: the night the library does not go with the account
            ownSection
            // BookMaster's — the list, the banners, the badge, and what reaches the phone while ReadiLeaf is closed —
            // only while it is linked
            if bookMaster.isLinked {
                insideSection
                outsideSection
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { await notifier.refreshAuthorization() }
        // coming back from iOS Settings: the permission may have changed there
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task {
                await notifier.refreshAuthorization()
                // a permission turned off there, or a book finished meanwhile: the nights and the mornings are made again
                await Reminders.shared.refresh()
            }
        }
        .onChange(of: stayConnected) { _, _ in BackgroundKeepAlive.shared.update(background: false) }
        // the reader asked for one of the app's own: iOS is asked once, and then they are made (`Reminders`). The hour
        // alone is not a reason to ask — it is only touched once the night switch is on
        .onChange(of: readReminder) { _, on in Task { await asked(readReminder: on) } }
        .onChange(of: planNotices) { _, on in Task { await asked(planNotices: on) } }
        .onChange(of: reminderMinutes) { _, _ in Task { await Reminders.shared.refresh() } }
        // a download's switches and the day's goal have nothing lined up ahead of time — they are read as each one is
        // posted (`AppPrefs.noticeOn`)
        .onChange(of: downloadNotices) { _, _ in Task { _ = await NoticePost.ask() } }
        .onChange(of: goalNotices) { _, _ in Task { _ = await NoticePost.ask() } }
    }

    /// A switch was turned on: iOS is asked for permission the first time, and then everything is made again — the
    /// nights and the mornings alike, since a permission granted here is a permission for all of them. Refused, the
    /// switch springs back: `@AppStorage` would keep it on with nothing behind it.
    private func asked(readReminder night: Bool = false, planNotices plan: Bool = false) async {
        guard night || plan else {
            await Reminders.shared.refresh()
            return
        }
        guard await NoticePost.ask() else {
            if night { readReminder = false }
            if plan { planNotices = false }
            return
        }
        await Reminders.shared.refresh()
    }

    /// While ReadiLeaf is open.
    private var insideSection: some View {
        Section {
            NavigationLink {
                BMInboxView()
            } label: {
                LabeledContent("Notification list", value: inbox.unreadCount > 0 ? "\(inbox.unreadCount) unread" : "")
            }
            Toggle("Banners while ReadiLeaf is open", isOn: $banners)
            Toggle("Badge the Together tab and the app icon", isOn: $showBadge)
        } header: {
            PTRunningHead(title: "From BookMaster")
        } footer: {
            Text("Suggestions, chat and news are kept in the list; the badge counts the ones you haven’t looked at.")
        }
    }

    /// While it is closed.
    private var outsideSection: some View {
        Section {
            Toggle("Notify me when ReadiLeaf is closed", isOn: Binding(
                get: { notifier.enabled },
                set: { on in Task { await notifier.setEnabled(on) } }
            ))
            if notifier.blockedBySystem {
                Text("Notifications are turned off for ReadiLeaf in iOS Settings.")
                    .font(.footnote)
                    .foregroundStyle(Color.ptDanger)
                Button("Open iOS Settings") { openIOSSettings() }
            } else {
                if notifier.enabled, notifier.backgroundRefreshOff {
                    Text("Notifications appear when you open the app.")
                        .font(.footnote)
                        .foregroundStyle(Color.ptWarning)
                    Button("Open iOS Settings") { openIOSSettings() }
                }
            }
            if notifier.enabled {
                Toggle("Stay connected in the background", isOn: $stayConnected)
            }
        } header: {
            PTRunningHead(title: "While ReadiLeaf is closed")
        } footer: {
            Text(stayConnected && notifier.enabled
                ? "A notification arrives within about a minute; it uses more battery."
                : "iOS decides when ReadiLeaf may look in the background.")
        }
    }

    /// The app's own notifications, not BookMaster's: a local notification at the hour the reader picks, about the book
    /// they are in (`Reminders`, `ReadingReminder`), and the other things ReadiLeaf says on its own — a plan running
    /// out, a book that has come down, one that stopped. Everything ReadiLeaf makes is one of these; a suggestion
    /// or a chat message is BookMaster's and is only ever shown with the app behind another.
    private var ownSection: some View {
        Section {
            Toggle(NoticeKind.read.switchLabel, isOn: $readReminder)
            if readReminder {
                DatePicker("Remind me at", selection: reminderHour, displayedComponents: .hourAndMinute)
                if notifier.authorization == .denied {
                    Text("Notifications are turned off for ReadiLeaf in iOS Settings.")
                        .font(.footnote)
                        .foregroundStyle(Color.ptDanger)
                    Button("Open iOS Settings") { openIOSSettings() }
                }
            }
            Toggle(NoticeKind.plan.switchLabel, isOn: $planNotices)
            Toggle(NoticeKind.download.switchLabel, isOn: $downloadNotices)
            Toggle(NoticeKind.downloadFailed.switchLabel, isOn: $failedNotices)
            Toggle(NoticeKind.goal.switchLabel, isOn: $goalNotices)
        } header: {
            PTRunningHead(title: "From ReadiLeaf")
        } footer: {
            Text("The reminder names the book you’re in, and never comes on a day you’ve already read or while a "
                + "book is open. A plan is mentioned two mornings before its date.")
        }
    }

    /// The hour picked, as a `Date` on today — the setting is kept in minutes after midnight.
    private var reminderHour: Binding<Date> {
        Binding(
            get: {
                let now = Date()
                return ReadingReminder.moment(on: now, minutes: reminderMinutes) ?? now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                reminderMinutes = (parts.hour ?? 20) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func openIOSSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

/// Settings → Chat & web apps: the floating chat button, and the sign-in the web apps share.
struct ChatAppsSettingsPage: View {
    @AppStorage("bm-chat-button") private var chatButton = true
    @State private var confirmWebSignOut = false

    var body: some View {
        PTForm {
            Section {
                Toggle("Chat button on every screen", isOn: $chatButton)
            } header: {
                PTRunningHead(title: "Chat")
            } footer: {
                Text("Opens the chat, except in the reader. Drag it to move it.")
            }
            Section {
                Button("Sign out of BookMaster, Kindred and Quest Log", role: .destructive) { confirmWebSignOut = true }
                    .alert("Sign out of the web apps?", isPresented: $confirmWebSignOut) {
                        Button("Sign Out", role: .destructive) { Task { await BMWebPages.shared.clearSignIns() } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The apps inside ReadiLeaf forget who you are.")
                    }
            } header: {
                PTRunningHead(title: "Web apps")
            } footer: {
                Text("Shelf, Together and Stats are BookMaster’s pages.")
            }
        }
        .navigationTitle("Chat & web apps")
        .navigationBarTitleDisplayMode(.inline)
    }
}
