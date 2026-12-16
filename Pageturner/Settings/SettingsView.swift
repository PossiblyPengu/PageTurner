import SwiftUI

/// Where each row of the Settings list leads.
enum SettingsDestination: String, Hashable {
    // the suite
    case bookmaster, notifications, chat
    // reading and listening
    case reading, bookmarks, playback, readaloud
    // the library
    case library, drive, backup
    // about
    case updates, diagnostics
}

/// The app's settings, reachable from every tab, in five groups: the BookMaster suite, reading, listening, the
/// library, and about — each a short page of its own.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore
    @State private var path: [SettingsDestination] = []
    /// Where the screen under this sheet said it was — handed back on the way out.
    @State private var prevPlace = "library"
    @State private var query = ""
    private let bookMaster = BookMaster.shared
    private let notifier = Notifier.shared
    private let watcher = FolderWatcher.shared
    /// The last update check, for the Updates row's detail — the page itself does the checking.
    @ObservedObject private var updater = Updater.shared

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack(path: $path) {
            debugHooks(list)
                .navigationDestination(for: SettingsDestination.self) { destination($0) }
        }
    }

    #if DEBUG
    @State private var debugVoices = false

    /// CI simulator run: open the voice list, or a settings page, without a tap (Debug/DebugScenario.swift).
    private func debugHooks<V: View>(_ content: V) -> some View {
        content
            .navigationDestination(isPresented: $debugVoices) {
                VoiceListView(selection: .constant(nil), rate: 1)
            }
            .task {
                guard let name = DebugScenario.settingsPush else { return }
                try? await Task.sleep(nanoseconds: 700_000_000)
                if name == "voices" {
                    debugVoices = true
                } else if let page = SettingsDestination(rawValue: name) {
                    path = [page]
                }
            }
    }
    #else
    private func debugHooks<V: View>(_ content: V) -> some View { content }
    #endif

    // MARK: The list

    /// Every destination the list can show — what the search field matches on.
    /// Keep in step with the sections below.
    private var searchableRows: [(page: SettingsDestination, title: String, symbol: String, tint: Color)] {
        var rows: [(SettingsDestination, String, String, Color)] = [
            (.bookmaster, "BookMaster", "link", .ptAccent),
            // the app's own notifications are the reader's whether or not BookMaster is linked
            (.notifications, "Notifications", "bell.badge.fill", .ptBrick),
            (.reading, "Reading", "book.fill", .ptDenim),
            (.bookmarks, "Bookmarks", "bookmark.fill", .ptSage),
            (.playback, "Audiobooks", "headphones", .ptAccent),
            (.readaloud, "Read aloud", "speaker.wave.2.fill", .ptPlum),
            (.library, "Library & import", "books.vertical.fill", .ptSage),
            (.drive, "Google Drive", "icloud.and.arrow.down.fill", .ptDenim),
            (.backup, "Backup", "externaldrive.fill", .ptPlum),
            (.updates, "Updates", "arrow.down.circle", .ptSage),
            (.diagnostics, "Diagnostics", "stethoscope", .secondary),
        ]
        if bookMaster.isLinked {
            rows.insert((.chat, "Chat & web apps", "bubble.left.and.bubble.right.fill", .ptDenim), at: 2)
        }
        return rows
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var list: some View {
        PTForm {
            if searching {
                // a flat list while searching — sections would only crowd it
                Section {
                    ForEach(Array(searchableRows.filter {
                        $0.title.localizedCaseInsensitiveContains(query)
                    }.enumerated()), id: \.offset) { _, match in
                        row(match.page, match.title, match.symbol, match.tint)
                    }
                }
            } else {
            suite
            Section("Reading") {
                row(.reading, "Reading", "book.fill", .ptDenim)
                row(.bookmarks, "Bookmarks", "bookmark.fill", .ptSage)
                // linked, it is with BookMaster's rows above; unlinked, the reminder, the plans, the downloads and the
                // day's goal still have their switches, and this is where they are
                if !bookMaster.isLinked {
                    row(.notifications, "Notifications", "bell.badge.fill", .ptBrick)
                }
            }
            Section("Listening") {
                row(.playback, "Audiobooks", "headphones", .ptAccent)
                row(.readaloud, "Read aloud", "speaker.wave.2.fill", .ptPlum)
            }
            Section("Your library") {
                row(.library, "Library & import", "books.vertical.fill", .ptSage,
                    detail: libraryDetail)
                row(.drive, "Google Drive", "icloud.and.arrow.down.fill", .ptDenim,
                    detail: driveDetail)
                row(.backup, "Backup", "externaldrive.fill", .ptPlum,
                    detail: AutoBackup.shared.enabled ? "Automatic" : nil)
            }
            Section {
                row(.updates, "Updates", "arrow.down.circle", .ptSage, detail: updaterDetail)
                row(.diagnostics, "Diagnostics", "stethoscope", .secondary)
            } header: {
                Text("About")
            } footer: {
                Text("Pageturner \(version) · built on Readium")
            }
            }
        }
        .navigationTitle("Settings")
        .searchable(text: $query, prompt: "Search settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .onAppear { prevPlace = BookMaster.shared.place; BookMaster.shared.place = "settings" }
        .onDisappear { BookMaster.shared.place = prevPlace }
    }

    /// BookMaster and everything that rides on it. Unlinked, it is the one row that leads to linking.
    @ViewBuilder
    private var suite: some View {
        Section {
            row(.bookmaster, "BookMaster", "link", .ptAccent, detail: accountDetail)
            if bookMaster.isLinked {
                row(.notifications, "Notifications", "bell.badge.fill", .ptBrick, detail: notificationsDetail)
                row(.chat, "Chat & web apps", "bubble.left.and.bubble.right.fill", .ptDenim)
            }
        } header: {
            Text("BookMaster suite")
        } footer: {
            if !bookMaster.isLinked {
                Text("Link BookMaster to chat and follow the other reader.")
            }
        }
    }

    private var accountDetail: String {
        guard let user = bookMaster.user else { return "Not linked" }
        return user.displayName ?? user.username
    }

    /// "9 books", or "9 books · watching a folder" while one is watched.
    private var libraryDetail: String {
        let count = library.books.count
        let books = "\(count) \(count == 1 ? "book" : "books")"
        return watcher.isWatching ? "\(books) · watching a folder" : books
    }

    private var driveDetail: String? {
        let auth = GoogleAuth.shared
        if auth.signedIn { return DriveSync.shared.isWatching ? "Watching a folder" : "Signed in" }
        return nil
    }

    private var notificationsDetail: String {
        notifier.enabled ? "On" : "Off"
    }

    /// What the last check found — nothing until the Updates page has read the feeds.
    private var updaterDetail: String? {
        guard updater.checked != nil, updater.problem == nil else { return nil }
        return updater.newest == nil ? "Up to date" : "A newer build is published"
    }

    private func row(
        _ page: SettingsDestination, _ title: String, _ symbol: String, _ tint: Color, detail: String? = nil
    ) -> some View {
        NavigationLink(value: page) {
            SettingsRow(title: title, symbol: symbol, tint: tint, detail: detail)
        }
    }

    // MARK: The pages

    @ViewBuilder
    private func destination(_ page: SettingsDestination) -> some View {
        switch page {
        case .bookmaster: BookMasterAccountPage()
        case .notifications: NotificationsSettingsPage()
        case .chat: ChatAppsSettingsPage()
        case .reading: SettingsPageForm("Reading") { ReadingSection(); AppearanceSection(); StoryServerSection() }
        case .bookmarks: BookmarksView()
        case .readaloud: SettingsPageForm("Read Aloud") { ReadAloudSection() }
        case .playback: SettingsPageForm("Audiobooks") { PlaybackSection() }
        case .library: LibrarySettingsPage()
        case .backup: BackupSettingsPage()
        case .drive: GoogleDriveSettingsPage()
        case .updates: UpdatesSettingsPage()
        case .diagnostics: DiagnosticsSettingsPage()
        }
    }
}
