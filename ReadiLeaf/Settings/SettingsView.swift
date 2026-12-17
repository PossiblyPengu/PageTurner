import SwiftUI

/// Where each row of the Settings list leads.
enum SettingsDestination: String, Hashable {
    // the suite
    case bookmaster, chat
    // the app
    case notifications
    // reading and listening
    case reading, goals, bookmarks, readaloud, playback
    // the library
    case library, drive, backup
    // about
    case updates, diagnostics
}

/// The app's settings, reachable from every tab. The account sits at the top as a card; under it the rest in four
/// groups that never move — General (how the app looks and what it tells you), Reading, Listening, and Your library —
/// and About. Each row says where it stands, so most visits end on this screen; each page is a short form of its own.
/// Search finds a page by the settings on it as well as by its name.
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

    // What the rows say: each read where its page keeps it, so a change there shows here on the way back.
    @AppStorage("app-appearance") private var appearance = "system"
    @AppStorage("read-remind") private var readReminder = false
    @AppStorage("read-remind-at") private var reminderMinutes = ReadingReminder.defaultMinutes
    @AppStorage("daily-goal-min") private var dailyGoal = 20
    @AppStorage("audioPlaybackRate") private var audioRate = 1.0
    @AppStorage("backup-auto") private var autoBackup = false
    @AppStorage("backup-auto-interval") private var backupInterval = AutoBackupPlan.Interval.weekly.rawValue
    @AppStorage(ReaderSettings.key) private var readerData = Data()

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

    private var list: some View {
        PTForm {
            if searching {
                results
            } else {
                account
                Section(head: "General") {
                    appearanceRow
                    row(.notifications, "Notifications", "bell.badge.fill", .ptBrick, detail: notificationsDetail)
                }
                Section(head: "Reading") {
                    row(.reading, "Reading", "book.fill", .ptDenim, detail: reader.pageTurn.label)
                    row(.goals, "Goals & stats", "target", .ptAccent, detail: "\(dailyGoal) min a day")
                    row(.bookmarks, "Bookmarks", "bookmark.fill", .ptSage)
                }
                Section(head: "Listening") {
                    row(.readaloud, "Read aloud", "speaker.wave.2.fill", .ptPlum,
                        detail: SpeechRateMap.label(reader.speechRate))
                    row(.playback, "Audiobooks", "headphones", .ptAccent, detail: PlaybackSection.speed(audioRate))
                }
                Section(head: "Your library") {
                    row(.library, "Library & import", "books.vertical.fill", .ptSage, detail: libraryDetail)
                    row(.drive, "Google Drive", "icloud.and.arrow.down.fill", .ptDenim, detail: driveDetail)
                    row(.backup, "Backup", "externaldrive.fill", .ptPlum, detail: backupDetail)
                }
                Section {
                    row(.updates, "Updates", "arrow.down.circle", .ptSage, detail: updaterDetail)
                    row(.diagnostics, "Diagnostics", "stethoscope", .ptMuted)
                } header: {
                    PTRunningHead(title: "About")
                } footer: {
                    Text("ReadiLeaf \(version) · built on Readium")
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

    /// The account, as a card: who this iPhone is linked to — or the way to link one — and, linked, the chat and the
    /// web apps that ride on it.
    private var account: some View {
        Section {
            NavigationLink(value: SettingsDestination.bookmaster) {
                SettingsAccountRow(name: bookMaster.user.map { $0.displayName ?? $0.username },
                                   syncing: bookMaster.syncEnabled)
            }
            if bookMaster.isLinked {
                row(.chat, "Chat & web apps", "bubble.left.and.bubble.right.fill", .ptDenim)
            }
        } footer: {
            if !bookMaster.isLinked {
                Text("Link BookMaster to sync your place, chat, and follow the other reader.")
            }
        }
    }

    /// Light, dark or the iPhone's own, chosen right here: a page for three choices would be a tap too many. The reader
    /// keeps its own page colours either way.
    private var appearanceRow: some View {
        Picker(selection: $appearance) {
            Text("Match iPhone").tag("system")
            Text("Light").tag("light")
            Text("Dark").tag("dark")
        } label: {
            SettingsRow(title: "Appearance", symbol: "circle.lefthalf.filled", tint: .ptPlum)
        }
        .pickerStyle(.menu)
    }

    private func row(
        _ page: SettingsDestination, _ title: String, _ symbol: String, _ tint: Color, detail: String? = nil
    ) -> some View {
        NavigationLink(value: page) {
            SettingsRow(title: title, symbol: symbol, tint: tint, detail: detail)
        }
    }

    // MARK: What the rows say

    /// The reader's defaults, read again whenever they are saved (`readerData` is the same key).
    private var reader: ReaderSettings {
        _ = readerData
        return ReaderSettings.load()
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

    private var backupDetail: String {
        guard autoBackup else { return "By hand" }
        return AutoBackupPlan.Interval(rawValue: backupInterval)?.label ?? "Automatic"
    }

    /// The reminder's hour when there is one — the notification most people come here for — else whether
    /// BookMaster's reach the phone while ReadiLeaf is closed.
    private var notificationsDetail: String? {
        if readReminder, let at = ReadingReminder.moment(on: Date(), minutes: reminderMinutes) {
            return "Reminder at \(at.formatted(date: .omitted, time: .shortened))"
        }
        guard bookMaster.isLinked else { return nil }
        return notifier.enabled ? "On" : "Off"
    }

    /// What the last check found — nothing until the Updates page has read the feeds.
    private var updaterDetail: String? {
        guard updater.checked != nil, updater.problem == nil else { return nil }
        return updater.newest == nil ? "Up to date" : "A newer build is published"
    }

    // MARK: Search

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Every row, with the words of the settings on its page — so "speed" finds Read aloud and Audiobooks, "dark"
    /// finds Appearance and "token" finds Library & import. Keep in step with the pages.
    private var entries: [SettingsEntry] {
        var all: [SettingsEntry] = [
            SettingsEntry(page: .bookmaster, title: "BookMaster", symbol: "link", tint: .ptAccent,
                          words: ["Account", "Link", "Unlink", "Sync", "Progress", "Sessions", "Covers", "Quotes",
                                  "Other reader"]),
            SettingsEntry(page: nil, title: "Appearance", symbol: "circle.lefthalf.filled", tint: .ptPlum,
                          words: ["Dark mode", "Light mode", "Theme", "Match iPhone"]),
            SettingsEntry(page: .notifications, title: "Notifications", symbol: "bell.badge.fill", tint: .ptBrick,
                          words: ["Reminder", "Remind me", "Banners", "Badge", "Alerts", "Plans", "Downloads",
                                  "Daily goal reached", "Background"]),
            SettingsEntry(page: .reading, title: "Reading", symbol: "book.fill", tint: .ptDenim,
                          words: ["Page turn", "Page curl", "Book flip", "Keep screen awake", "Time left", "Fonts",
                                  "Add a font", "The Story So Far", "Summaries"]),
            SettingsEntry(page: .goals, title: "Goals & stats", symbol: "target", tint: .ptAccent,
                          words: ["Daily goal", "Weekly goal", "Year goal", "Minutes", "Hours", "Books a year",
                                  "Reading stats", "Reset stats", "Streak"]),
            SettingsEntry(page: .bookmarks, title: "Bookmarks", symbol: "bookmark.fill", tint: .ptSage, words: []),
            SettingsEntry(page: .readaloud, title: "Read aloud", symbol: "speaker.wave.2.fill", tint: .ptPlum,
                          words: ["Voice", "Speed", "Neural voices", "Saved voices", "Pronunciations", "Highlight",
                                  "Page numbers"]),
            SettingsEntry(page: .playback, title: "Audiobooks", symbol: "headphones", tint: .ptAccent,
                          words: ["Skip back", "Skip forward", "Speed", "Voice boost", "Trim silence"]),
            SettingsEntry(page: .library, title: "Library & import", symbol: "books.vertical.fill", tint: .ptSage,
                          words: ["Watch a folder", "Import", "Duplicates", "Finished books", "Storage", "Hardcover",
                                  "API token", "Spotlight"]),
            SettingsEntry(page: .drive, title: "Google Drive", symbol: "icloud.and.arrow.down.fill", tint: .ptDenim,
                          words: ["Sign in", "Sign out", "Browse", "Mobile data", "Cellular", "Watch a Drive folder"]),
            SettingsEntry(page: .backup, title: "Backup", symbol: "externaldrive.fill", tint: .ptPlum,
                          words: ["Back up", "Restore", "Export", "Automatic backup", "Book files"]),
            SettingsEntry(page: .updates, title: "Updates", symbol: "arrow.down.circle", tint: .ptSage,
                          words: ["Version", "Install", "FlareStore", "Sideloadly", "What’s new", "Check for updates"]),
            SettingsEntry(page: .diagnostics, title: "Diagnostics", symbol: "stethoscope", tint: .ptMuted,
                          words: ["Log", "Crash", "Push", "Share diagnostics"]),
        ]
        if bookMaster.isLinked {
            all.insert(SettingsEntry(page: .chat, title: "Chat & web apps", symbol: "bubble.left.and.bubble.right.fill",
                                     tint: .ptDenim, words: ["Chat button", "Web apps", "Sign out", "Kindred",
                                                             "Quest Log"]),
                       at: 1)
        }
        return all
    }

    /// The rows the query finds, flat — sections would only crowd them — each saying, when it was a setting on the
    /// page that matched rather than the page's name, which one.
    @ViewBuilder
    private var results: some View {
        let found = entries.compactMap { entry in entry.match(query).map { (entry, $0) } }
        if found.isEmpty {
            PTEmpty.search(text: query)
                .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(found.indices, id: \.self) { index in
                    let entry = found[index].0
                    if let page = entry.page {
                        row(page, entry.title, entry.symbol, entry.tint, detail: found[index].1)
                    } else {
                        appearanceRow
                    }
                }
            }
        }
    }

    // MARK: The pages

    @ViewBuilder
    private func destination(_ page: SettingsDestination) -> some View {
        switch page {
        case .bookmaster: BookMasterAccountPage()
        case .notifications: NotificationsSettingsPage()
        case .chat: ChatAppsSettingsPage()
        case .reading: SettingsPageForm("Reading") { ReadingSection(); StoryServerSection() }
        case .goals: GoalsSettingsPage()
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

/// One row of the list as search sees it: the page it opens (nil for Appearance, which is a menu in the list itself),
/// how it is drawn, and the names of the settings on its page.
private struct SettingsEntry {
    let page: SettingsDestination?
    let title: String
    let symbol: String
    let tint: Color
    let words: [String]

    /// nil when the query finds nothing here; `.some(nil)` when it finds the page's own name; `.some(setting)` when it
    /// finds a setting on the page, to say under the name.
    func match(_ query: String) -> String?? {
        let q = query.trimmingCharacters(in: .whitespaces)
        if title.localizedCaseInsensitiveContains(q) { return .some(nil) }
        if let word = words.first(where: { $0.localizedCaseInsensitiveContains(q) }) { return .some(word) }
        return nil
    }
}

/// The account at the top of Settings: who this iPhone is linked to, on a poured tile with their initial, or the way
/// to link one.
struct SettingsAccountRow: View {
    /// nil while BookMaster isn't linked.
    let name: String?
    var syncing = true

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let name, let initial = name.trimmingCharacters(in: .whitespaces).first {
                    Text(String(initial).uppercased())
                        .font(.ptDisplay(.title2))
                } else {
                    Image(systemName: "link")
                        .font(.system(size: 22, weight: .semibold))
                }
            }
            .ptTile(size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(name ?? "Link BookMaster")
                    .font(.ptDisplay(.title3))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(name == nil ? "Your shelf, goals and the other reader" : syncing ? "BookMaster · syncing your reading"
                                                                                         : "BookMaster · sync paused")
                    .font(.subheadline)
                    .foregroundStyle(Color.ptMuted)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
