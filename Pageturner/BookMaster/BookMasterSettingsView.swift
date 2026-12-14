import SwiftUI

/// Settings → BookMaster: the account this iPhone is linked to (or the way to link one), and what Pageturner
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
            } else {
                linkSection
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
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
        Section("Account") {
            Label(user.displayName ?? user.username, systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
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
                .foregroundStyle(.secondary)
            Toggle("Tell the other reader where I am", isOn: $sharePlace)
            Toggle("Send my covers", isOn: $sendCovers)
            Toggle("Send new highlights as quotes", isOn: $quotesAuto)
            if quotesAuto {
                Text("Each highlight is also saved to BookMaster as a quote, once.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("What Pageturner sends")
        }
    }

    private var readingSection: some View {
        Section("Opening books") {
            Toggle("Ask to jump to BookMaster’s place", isOn: $resumeAsk)
        }
    }

    // MARK: Not linked

    private var linkSection: some View {
        Section {
            Text("Link BookMaster to sync progress.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                showLink = true
            } label: {
                if working { ProgressView() } else { Text("Link BookMaster") }
            }
            .disabled(working)
        } header: {
            Text("Account")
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

/// Settings → Notifications: how Pageturner tells you — a banner while it is open, the list to come back
/// to, and a notification (with Pageturner's own icon) when it is not.
struct NotificationsSettingsPage: View {
    @AppStorage("bm-banners") private var banners = true
    @AppStorage("bm-badge") private var showBadge = true
    @AppStorage("bm-stay-connected") private var stayConnected = false
    /// The app's own reminder (`ReadReminder`): the switch, and the hour in minutes after midnight — 8:00 pm to
    /// start, read the same way by `AppPrefs.readReminderMinutes`.
    @AppStorage("read-remind") private var readReminder = false
    @AppStorage("read-remind-at") private var reminderMinutes = ReadingReminder.defaultMinutes
    private let notifier = Notifier.shared
    private let inbox = BMInboxStore.shared

    var body: some View {
        PTForm {
            insideSection
            outsideSection
            Section {
                Toggle("Badge the Together tab and the app icon", isOn: $showBadge)
            } footer: {
                Text("The number of notifications you haven’t looked at.")
            }
            reminderSection
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { await notifier.refreshAuthorization() }
        // coming back from iOS Settings: the permission may have changed there
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task {
                await notifier.refreshAuthorization()
                // a permission turned off there, or a book finished meanwhile: the nights are made again
                await ReadReminder.shared.refresh()
            }
        }
        .onChange(of: stayConnected) { _, _ in BackgroundKeepAlive.shared.update(background: false) }
        .onChange(of: readReminder) { _, on in Task { await ReadReminder.shared.setEnabled(on) } }
        .onChange(of: reminderMinutes) { _, _ in
            guard readReminder else { return }
            Task { await ReadReminder.shared.refresh() }
        }
    }

    /// While Pageturner is open.
    private var insideSection: some View {
        Section {
            NavigationLink {
                BMInboxView()
            } label: {
                LabeledContent("Notification list", value: inbox.unreadCount > 0 ? "\(inbox.unreadCount) unread" : "")
            }
            Toggle("Banners while Pageturner is open", isOn: $banners)
        } header: {
            Text("In Pageturner")
        } footer: {
            Text("Suggestions, chat and news are kept in the list.")
        }
    }

    /// While it is closed.
    private var outsideSection: some View {
        Section {
            Toggle("Notify me when Pageturner is closed", isOn: Binding(
                get: { notifier.enabled },
                set: { on in Task { await notifier.setEnabled(on) } }
            ))
            if notifier.blockedBySystem {
                Text("Notifications are turned off for Pageturner in iOS Settings.")
                    .font(.footnote)
                    .foregroundStyle(.red)
                Button("Open iOS Settings") { openIOSSettings() }
            } else {
                if notifier.enabled, notifier.backgroundRefreshOff {
                    Text("Notifications appear when you open the app.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    Button("Open iOS Settings") { openIOSSettings() }
                }
            }
            if notifier.enabled {
                Toggle("Stay connected in the background", isOn: $stayConnected)
            }
        } header: {
            Text("Outside Pageturner")
        } footer: {
            Text(stayConnected && notifier.enabled
                ? "A notification arrives within about a minute; it uses more battery."
                : "iOS decides when Pageturner may look in the background.")
        }
    }

    /// The app's own reminder, not BookMaster's: a local notification at the hour the reader picks, about the book
    /// they are in (`ReadReminder`). The nights are made again whenever the app is opened and a sitting ends, so a day
    /// already read has none.
    private var reminderSection: some View {
        Section {
            Toggle("Remind Me to Read", isOn: $readReminder)
            if readReminder {
                DatePicker("Remind me at", selection: reminderHour, displayedComponents: .hourAndMinute)
                if notifier.authorization == .denied {
                    Text("Notifications are turned off for Pageturner in iOS Settings.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                    Button("Open iOS Settings") { openIOSSettings() }
                }
            }
        } header: {
            Text("Reading Reminder")
        } footer: {
            Text("“Dune” is waiting — the book you are in, or your shelf when nothing is. Never on a day you have already read, or while a book is open.")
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
                Text("Chat")
            } footer: {
                Text("Opens the chat, except in the reader. Drag it to move it.")
            }
            Section {
                Button("Sign out of BookMaster, Kindred and Quest Log", role: .destructive) { confirmWebSignOut = true }
                    .alert("Sign out of the web apps?", isPresented: $confirmWebSignOut) {
                        Button("Sign Out", role: .destructive) { Task { await BMWebPages.shared.clearSignIns() } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The apps inside Pageturner forget who you are.")
                    }
            } header: {
                Text("Web apps")
            } footer: {
                Text("Shelf, Together and Stats are BookMaster’s pages.")
            }
        }
        .navigationTitle("Chat & web apps")
        .navigationBarTitleDisplayMode(.inline)
    }
}
