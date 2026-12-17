import SwiftUI

/// Settings → Google Drive: the sign-in, a folder to watch for new books, and the way into the browser. (Backing up to
/// Drive is chosen under Backup, next to the other places a backup can go.) The client ID is built in: the reader just
/// signs in.
struct GoogleDriveSettingsPage: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var showBrowser = false
    @State private var showFolderPicker = false
    @State private var confirmSignOut = false
    @AppStorage(DriveDownloads.cellularKey) private var cellular = true
    @AppStorage(DriveDownloads.openKey) private var openWhenDownloaded = true
    private let auth = GoogleAuth.shared
    private let sync = DriveSync.shared

    var body: some View {
        PTForm {
            if auth.signedIn {
                account
                watching
                downloads
                backupNote
                Section {
                    Button("Sign Out", role: .destructive) { confirmSignOut = true }
                }
            } else {
                signIn
            }
        }
        .navigationTitle("Google Drive")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showBrowser) { DriveBrowserView(purpose: .importBooks) }
        .sheet(isPresented: $showFolderPicker) {
            DriveBrowserView(purpose: .chooseFolder) { folder in
                Task { await sync.watch(folder, library: library) }
            }
        }
        .confirmationDialog("Sign out of Google Drive?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await auth.signOut() } }
        } message: {
            Text("Backups and the watched folder stop until you sign in again.")
        }
        .task { if auth.signedIn { await auth.loadAccount() } }
    }

    // MARK: Signed out

    private var signIn: some View {
        Section {
            Button { Task { await auth.signIn() } } label: {
                HStack {
                    Label("Sign In with Google", systemImage: "person.crop.circle.badge.checkmark")
                    if auth.busy { Spacer(); ProgressView() }
                }
            }
            .disabled(!auth.isConfigured || auth.busy)
            if let error = auth.error {
                Text(error).font(.footnote).foregroundStyle(Color.ptDanger)
            }
        } footer: {
            Text("ReadiLeaf writes only its own backup folder in your Drive.")
        }
    }

    // MARK: Signed in

    private var account: some View {
        Section {
            LabeledContent("Signed in as", value: auth.account ?? "—")
            Button { showBrowser = true } label: {
                Label("Add Books from Google Drive…", systemImage: "externaldrive")
            }
        } header: {
            PTRunningHead(title: "Account")
        } footer: {
            Text("The same sign-in serves the watched folder and backups.")
        }
    }

    private var downloads: some View {
        Section {
            Toggle("Download over mobile data", isOn: $cellular)
            Toggle("Open a book when it has downloaded", isOn: $openWhenDownloaded)
        } header: {
            PTRunningHead(title: "Downloads")
        } footer: {
            Text("A Drive book arrives without its file: open it and tap Download.")
        }
    }

    private var watching: some View {
        Section {
            if sync.isWatching {
                LabeledContent("Watching", value: sync.folderName ?? "")
                if let status = sync.status {
                    Text(status).font(.footnote).foregroundStyle(Color.ptMuted)
                }
                Button {
                    Task { await sync.scan(library: library) }
                } label: {
                    HStack {
                        Label("Check Now", systemImage: "arrow.triangle.2.circlepath")
                        if sync.scanning { Spacer(); ProgressView() }
                    }
                }
                .disabled(sync.scanning)
                Button("Stop Watching", role: .destructive) { sync.stop() }
            } else {
                Button { showFolderPicker = true } label: {
                    Label("Watch a Drive Folder…", systemImage: "folder.badge.plus")
                }
            }
        } header: {
            PTRunningHead(title: "Watch a folder")
        } footer: {
            Text("New books in the folder are added when ReadiLeaf opens.")
        }
    }

    private var backupNote: some View {
        Section {
            NavigationLink(value: SettingsDestination.backup) {
                Label("Back up to Google Drive", systemImage: "externaldrive.badge.icloud")
            }
        } footer: {
            Text("Choose Google Drive under Backup → Back up to.")
        }
    }
}

/// The backups in Google Drive, newest first, to restore one from.
struct DriveBackupsView: View {
    let onPick: (GoogleDrive.File) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var backups: [GoogleDrive.File] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            PTList {
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Color.ptDanger)
                }
                ForEach(backups) { file in
                    Button { onPick(file); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(for: file)).foregroundStyle(.primary)
                            Text([GoogleDrive.sizeText(file.size), file.name].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(Color.ptMuted)
                        }
                    }
                }
            }
            .overlay {
                if loading { ProgressView() }
                else if backups.isEmpty, error == nil {
                    PTEmpty("No Backups in Google Drive", systemImage: "externaldrive",
                            description: Text("Turn on Back up automatically and choose Google Drive."))
                }
            }
            .ptSoftScrollEdges()
            .navigationTitle("Restore from Drive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task { await load() }
        }
    }

    /// "18 October 2026", from the day the file's name carries.
    private func label(for file: GoogleDrive.File) -> String {
        let stamp = file.name.dropFirst(AutoBackupPlan.filePrefix.count).prefix(10)
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        parser.locale = Locale(identifier: "en_US_POSIX")
        guard let date = parser.date(from: String(stamp)) else { return file.name }
        return date.formatted(date: .long, time: .omitted)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { backups = try await DriveClient.shared.backups() }
        catch { self.error = (error as? DriveError)?.message ?? error.localizedDescription }
    }
}
