import SwiftUI
import UniformTypeIdentifiers

/// The pages Settings opens onto — each a topic, so the first screen is a list of them rather than one
/// long form. (`SettingsView` is the list.)

/// A row in the list: a poured tile with a symbol, the topic, and — where it helps — where it stands.
struct SettingsRow: View {
    let title: String
    let symbol: String
    let tint: Color
    var detail: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The row's colour poured on a tile; a row in the seal's colour takes the suite's own terracotta pour.
    private var icon: some View {
        PTIconTile(systemImage: symbol, tint: tint == .ptAccent ? nil : tint, size: 30)
    }

    var body: some View {
        if typeSize.isAccessibilitySize, let detail {
            // title and value cannot share a line at these sizes: the title broke mid-word ("Book-/Master") and the
            // value was cut to "Not l…". The value goes under the title, in full.
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    icon
                    Text(title)
                }
                Text(detail)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 42)
            }
        } else {
            HStack(spacing: 12) {
                icon
                Text(title)
                Spacer(minLength: 8)
                if let detail {
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

/// A page that is a form of sections someone else already wrote.
struct SettingsPageForm<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        PTForm { content }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Settings → Library & import: what is added on its own, and what is searched and counted.
struct LibrarySettingsPage: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @State private var showFolderPicker = false
    @State private var message: String?
    @State private var confirmResetStats = false
    @State private var confirmClearFinished = false
    @State private var clearedMessage: String?
    @State private var hardcoverToken = ""
    @State private var hardcoverSaved = HardcoverClient.hasOwnToken
    @State private var hardcoverBusy = false
    @State private var hardcoverResult: String?
    @State private var showDuplicates = false
    @AppStorage(SpotlightIndexer.enabledKey) private var spotlight = true
    @AppStorage("stats-tracking") private var statsTracking = true
    @AppStorage("auto-clear-finished") private var autoClearFinished = false
    private let watcher = FolderWatcher.shared

    var body: some View {
        PTForm {
            autoImport
            finishedBooks
            // was in the library's sort menu, with nothing to do with sorting
            Section {
                Button("Find Duplicates…") { showDuplicates = true }
            } footer: {
                Text("Two copies of one book, side by side, to keep one.")
            }
            hardcover
            searchAndStats
        }
        .sheet(isPresented: $showDuplicates) { DuplicatesSheet() }
        .navigationTitle("Library & import")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: spotlight) { _, on in
            SpotlightIndexer.shared.setEnabled(on, library: library)
        }
        .confirmationDialog(
            "Reset reading stats?", isPresented: $confirmResetStats, titleVisibility: .visible
        ) {
            Button("Reset Stats", role: .destructive) { ReadingLog.shared.clear() }
        } message: {
            Text("Clears the reading time and streaks on this phone.")
        }
        .alert("Auto-import", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .alert("Finished books", isPresented: Binding(
            get: { clearedMessage != nil },
            set: { if !$0 { clearedMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(clearedMessage ?? "")
        }
        .confirmationDialog(
            "Clear finished books' files?", isPresented: $confirmClearFinished, titleVisibility: .visible
        ) {
            Button("Clear Files", role: .destructive, action: sweepFinished)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(clearConfirmText)
        }
    }

    /// Finished books still holding files, and the byte count they would free.
    private var clearable: (count: Int, freed: Int64) {
        let targets = library.clearableFinished()
        return (targets.count, targets.reduce(Int64(0)) { $0 + $1.bytes })
    }

    private var clearConfirmText: String {
        "Frees about \(GoogleDrive.sizeText(clearable.freed)). The books stay in your library with your places, highlights and notes; a Google Drive book can be downloaded again. Your BookMaster shelf isn’t touched."
    }

    private func sweepFinished() {
        let result = router.clearFinishedBooks(library: library)
        clearedMessage = "Freed \(GoogleDrive.sizeText(result.freed)). \(result.cleared == 1 ? "The book stays" : "The \(result.cleared) books stay") in your library without \(result.cleared == 1 ? "its file" : "their files")."
    }

    private var finishedBooks: some View {
        let c = clearable
        return Section {
            Toggle("Clear files without asking", isOn: $autoClearFinished)
            Button("Clear Finished Books’ Files…", role: .destructive) { confirmClearFinished = true }
                .disabled(c.count == 0)
        } header: {
            Text("Finished books")
        } footer: {
            Text(c.count == 0
                 ? "No finished book holds a file now."
                 : "Finished books hold \(GoogleDrive.sizeText(c.freed)) across \(c.count) \(c.count == 1 ? "book" : "books").")
        }
    }

    private var autoImport: some View {
        Section {
            if watcher.isWatching {
                LabeledContent("Watching", value: watcher.folderName ?? "")
                Button("Stop Watching", role: .destructive) { watcher.stop() }
            } else {
                Button { showFolderPicker = true } label: {
                    Label("Watch a Folder…", systemImage: "folder.badge.plus")
                }
            }
        } header: {
            Text("Auto-import")
        } footer: {
            Text("New files in the folder are added whenever Pageturner opens.")
        }
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            switch result {
            case let .success(url): Task { await watcher.watch(url, library: library) }
            case let .failure(error): message = error.localizedDescription
            }
        }
    }

    private var hardcover: some View {
        Section {
            SecureField("API token", text: $hardcoverToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !hardcoverToken.isEmpty {
                Button("Save and Test") { saveHardcover() }
                    .disabled(hardcoverBusy)
            }
            if hardcoverSaved {
                Button("Remove My Token", role: .destructive) {
                    HardcoverVault.remove()
                    hardcoverToken = ""
                    hardcoverSaved = false
                    hardcoverResult = nil
                }
            }
            if let hardcoverResult { Text(hardcoverResult).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Hardcover")
        } footer: {
            Text("Find Details and Find a Book ask Hardcover first. A token is built in — or use your own, kept in the Keychain.")
        }
    }

    private func saveHardcover() {
        hardcoverBusy = true
        hardcoverResult = "Testing…"
        // the token in use stays put until the new one has passed its test
        let previous = HardcoverVault.read()
        HardcoverVault.write(hardcoverToken)
        Task {
            let problem = await HardcoverClient.test()
            hardcoverBusy = false
            if let problem {
                if let previous { HardcoverVault.write(previous) } else { HardcoverVault.remove() }
                hardcoverSaved = previous != nil
                hardcoverResult = problem
            } else {
                hardcoverSaved = true
                hardcoverToken = ""
                hardcoverResult = "Connected. Hardcover is on."
            }
        }
    }

    private var searchAndStats: some View {
        Section {
            Toggle("Show books in Spotlight", isOn: $spotlight)
            Toggle("Track reading stats on this iPhone", isOn: $statsTracking)
            Button("Reset Reading Stats…", role: .destructive) { confirmResetStats = true }
        } header: {
            Text("Search & stats")
        } footer: {
            Text("Spotlight uses iOS’s index; reading stats stay on this phone.")
        }
    }
}

/// Settings → Backup: scheduled backups, and a backup made or restored by hand.
struct BackupSettingsPage: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var shareItem: ShareItem?
    @State private var message: String?
    @State private var showDriveBackups = false
    @State private var driveRestore: GoogleDrive.File?
    @State private var backupBusy = false
    /// What the last backup taken holds, said under the button that made it.
    @State private var exportLine: String?
    /// The backup picked in Files, and what it holds — put back only by the sheet that says so.
    @State private var picked: URL?
    @State private var contents: BackupStore.Contents?
    /// Off: a backup is small and quick — the books, covers, places, notes and settings, without their files.
    @AppStorage(BackupStore.includeFilesKey) private var includeFiles = false

    var body: some View {
        PTForm {
            Section {
                Toggle("Include book files", isOn: $includeFiles)
            } header: {
                Text("What a backup holds")
            } footer: {
                Text("Off, the book files stay in Files or Google Drive.")
            }
            AutoBackupSection()
            byHand
        }
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareItem) { ShareSheet(items: [$0.url]) }
        .sheet(isPresented: $showDriveBackups) { DriveBackupsView { driveRestore = $0 } }
        // what the archive holds, before it replaces anything — on the page, not the section, which SwiftUI would
        // repeat on each of its rows
        .sheet(item: $contents) { contents in
            RestorePreviewSheet(name: picked?.lastPathComponent ?? "Backup", contents: contents) {
                self.contents = nil
                if let url = picked { restoreBackup(url) }
                picked = nil
            } onCancel: {
                self.contents = nil
                BackupFilePicker.discard(picked)
                picked = nil
            }
        }
        .confirmationDialog(
            "Restore from Google Drive?", isPresented: Binding(get: { driveRestore != nil }, set: { if !$0 { driveRestore = nil } }),
            titleVisibility: .visible
        ) {
            Button("Restore") { if let file = driveRestore { restoreFromDrive(file) } }
        } message: {
            Text("Books in “\(driveRestore?.name ?? "")” that are not already here are added. Nothing is removed.")
        }
        .alert("Backup", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private var byHand: some View {
        Section("By hand") {
            Button { exportBackup() } label: {
                Label {
                    HStack {
                        Text("Export Library Backup")
                        if backupBusy { Spacer(); ProgressView() }
                    }
                } icon: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
            .disabled(backupBusy)
            Button { BackupFilePicker.shared.present { look(inside: $0) } } label: {
                Label("Restore Backup…", systemImage: "square.and.arrow.down")
            }
            .disabled(backupBusy)
            if GoogleAuth.shared.signedIn {
                Button { showDriveBackups = true } label: {
                    Label("Restore from Google Drive…", systemImage: "icloud.and.arrow.down")
                }
                .disabled(backupBusy)
            }
            if let exportLine {
                Text(exportLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A backup picked in Files is read first: the sheet says what it holds, and only its Restore puts it back.
    private func look(inside url: URL) {
        message = nil
        backupBusy = true
        if picked != url { BackupFilePicker.discard(picked) }   // a sheet swiped away leaves its copy behind
        Task {
            defer { backupBusy = false }
            do {
                picked = url
                contents = try await BackupStore(library: library).contents(of: url)
            } catch {
                picked = nil
                BackupFilePicker.discard(url)
                message = error.localizedDescription
            }
        }
    }

    private func exportBackup() {
        message = nil
        exportLine = nil
        backupBusy = true
        Task {
            defer { backupBusy = false }
            do {
                let export = try await BackupStore(library: library).exportBackup()
                shareItem = ShareItem(url: export.url)
                exportLine = "\(export.books) book\(export.books == 1 ? "" : "s")"
                    + (export.files ? " with their files" : " without the book files")
                    + ", \(export.bytes.formatted(.byteCount(style: .file)))."
            } catch {
                message = error.localizedDescription
                Log.error("backup", "export failed: \(error.localizedDescription)")
            }
        }
    }

    /// A backup from the Drive: downloaded, then restored the way a file from Files is.
    private func restoreFromDrive(_ file: GoogleDrive.File) {
        message = nil
        backupBusy = true
        Task {
            defer { backupBusy = false }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("drive-restore-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: directory) }
            do {
                let url = try await DriveClient.shared.download(file, into: directory)
                let r = try await BackupStore(library: library).importBackup(url)
                message = "Restored \(r.restored) book\(r.restored == 1 ? "" : "s")"
                    + (r.skipped > 0 ? " · skipped \(r.skipped)" : "")
                    + (r.settings ? " · the settings are back too." : ".")
            } catch {
                message = (error as? DriveError)?.message ?? error.localizedDescription
                Log.error("backup", "restore from Drive failed: \(error.localizedDescription)")
            }
        }
    }

    private func restoreBackup(_ url: URL) {
        message = nil
        backupBusy = true
        Task {
            defer { backupBusy = false; BackupFilePicker.discard(url) }
            do {
                let r = try await BackupStore(library: library).importBackup(url)
                message = "Restored \(r.restored) book\(r.restored == 1 ? "" : "s")"
                    + (r.skipped > 0 ? " · skipped \(r.skipped)" : "")
                    + (r.settings ? " · the settings are back too." : ".")
            } catch {
                message = error.localizedDescription
                Log.error("backup", "restore failed: \(error.localizedDescription)")
            }
        }
    }
}

/// Settings → Diagnostics: the log, and the one file that carries it.
struct DiagnosticsSettingsPage: View {
    @State private var shareItem: ShareItem?
    private let push = Push.shared

    var body: some View {
        PTForm {
            Section {
                NavigationLink("View Log") { LogView() }
                Button { shareItem = ShareItem(url: Log.shareURL()) } label: {
                    Label("Share Diagnostics…", systemImage: "doc.text.magnifyingglass")
                }
                if Log.lastRunEndedUncleanly {
                    Label("Last run didn’t shut down cleanly — its crash log is in the diagnostics.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("This run’s log, the previous, and any crash record.")
            }
            pushSection
        }
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareItem) { ShareSheet(items: [$0.url]) }
    }

    /// The push token this install was handed, which the signing profile's entitlement decides (`Push`). Nothing
    /// sends to it yet, so it sits here to hand to whoever does — and the test hands the app the wake-up a push would.
    private var pushSection: some View {
        Section {
            if let token = push.token {
                Text(token)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            } else {
                LabeledContent("Push token", value: push.refused == nil ? "Not asked for" : "Not available")
            }
            Button { Task { await push.test() } } label: {
                Label("Test a Push", systemImage: "paperplane")
            }
            if let tested = push.tested {
                Text(tested)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Push Notifications")
        } footer: {
            Text(push.refused
                ?? "A token needs an install signed by a certificate with the push entitlement — FlareStore’s distribution plans carry it. Nothing sends to a token yet, so Test hands the app both halves: the notification one would put up, and the look it wakes.")
        }
    }
}
