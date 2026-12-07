import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A build of Pageturner from one of the AltStore / SideStore feeds — newer than the one that is running.
struct AppUpdate: Identifiable, Hashable {
    /// "stable" or "nightly": the feed it came from.
    let channel: String
    let version: String
    let build: Int
    let date: String
    let notes: String
    let feed: URL

    var id: String { "\(channel)-\(build)" }

    /// "2.8.1 (412)" for a stable build, "Nightly build 412" for a nightly one.
    var title: String {
        channel == "stable" ? "\(version) (\(build))" : "Nightly build \(build)"
    }
}

/// Checks the AltStore / SideStore feeds the project publishes — `.github/workflows/ios.yml` rolls the nightly one onto
/// every green build on `main`, `ios-release.yml` the stable one onto every `v*` tag — for a build newer than this one.
/// A sideloaded app can't update itself: AltStore or SideStore does, from a source added once. It can say a newer build
/// is there, though, and which — and every build number rises over the one before it, which is what the apps compare.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// Where a source is added — the nightly feed, which also has every stable build's history in it.
    static let source = "https://pageturner.pages.dev/altstore-nightly.json"

    /// The feeds, each with the channel it publishes. `docs/_redirects` points both at their rolling releases.
    private static let feeds: [(channel: String, url: String)] = [
        ("stable", "https://pageturner.pages.dev/altstore.json"),
        ("nightly", "https://pageturner.pages.dev/altstore-nightly.json"),
    ]

    @Published private(set) var checking = false
    /// When the feeds were last read — nil until they have been.
    @Published private(set) var checked: Date?
    /// The newest build that is newer than this one, from whichever channel has it.
    @Published private(set) var newest: AppUpdate?
    /// Why the check could not read a feed — a feed that answered leaves this nil.
    @Published private(set) var problem: String?

    /// The version and build of the app that is running.
    var installed: (version: String, build: Int) {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleShortVersionString"] as? String ?? "—",
                Self.integer(info?["CFBundleVersion"]) ?? 0)
    }

    var installedLabel: String { "\(installed.version) (\(installed.build))" }

    /// Reads both feeds and keeps the newest build that is newer than this one. One channel not answering says nothing
    /// about the other: only a check where neither answered is a failure.
    func check() async {
        guard !checking else { return }
        checking = true
        problem = nil
        defer { checking = false }
        let here = installed.build
        var found: [AppUpdate] = []
        var failure: String?
        var read = 0
        for feed in Self.feeds {
            guard let url = URL(string: feed.url) else { continue }
            do {
                let update = try await Self.latest(in: url, channel: feed.channel)
                read += 1
                if update.build > here { found.append(update) }
            } catch {
                if failure == nil { failure = error.localizedDescription }
            }
        }
        newest = found.max { $0.build < $1.build }
        checked = Date()
        problem = read == 0 ? (failure ?? UpdateError.feed.localizedDescription) : nil
    }

    /// The newest build a feed lists: the first row of its `versions`, which is written newest first.
    private static func latest(in url: URL, channel: String) async throws -> AppUpdate {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        request.setValue("Pageturner/\(version) updater", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw UpdateError.feed
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let app = (root["apps"] as? [[String: Any]])?.first,
              let entry = (app["versions"] as? [[String: Any]])?.first,
              let build = integer(entry["buildVersion"])
        else { throw UpdateError.feed }
        // the app-level fields are SideStore's, the `versions` rows AltStore's: either names a build
        let rowVersion = (entry["version"] as? String) ?? (app["version"] as? String) ?? "—"
        let rowDate = (entry["date"] as? String) ?? (app["versionDate"] as? String) ?? ""
        let rowNotes = (entry["localizedDescription"] as? String) ?? (app["versionDescription"] as? String) ?? ""
        return AppUpdate(channel: channel, version: rowVersion, build: build,
                         date: rowDate, notes: rowNotes, feed: url)
    }

    /// A number a feed writes as a number or as text.
    private static func integer(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let s = value as? String { return Int(s) }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }
}

private enum UpdateError: LocalizedError {
    case feed

    var errorDescription: String? { "The source answered with something it can’t read." }
}

/// Settings → Updates: what is installed, whether a newer build is published, and the source link to keep the app up to
/// date in AltStore or SideStore — which is what installs the update, since a sideloaded app can’t install itself.
struct UpdatesSettingsPage: View {
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var updater = Updater.shared
    @State private var copied = false
    @State private var shareItem: ShareItem?
    @State private var backupBusy = false
    @State private var showRestore = false
    @State private var message: String?

    var body: some View {
        PTForm {
            Section {
                LabeledContent("Installed", value: updater.installedLabel)
                if let update = updater.newest {
                    LabeledContent("Newer", value: update.title)
                    if !update.date.isEmpty { LabeledContent("Published", value: update.date) }
                } else if updater.checked != nil, updater.problem == nil {
                    LabeledContent("Newer", value: "None yet")
                }
            } header: {
                Text("Pageturner")
            } footer: {
                Text("Pageturner can’t update itself: AltStore or SideStore does it, from this source added once (Sources → +) — every newer build then shows up there as an update.")
            }
            if let update = updater.newest {
                Section("What’s new") {
                    if !update.notes.isEmpty {
                        Text(update.notes).font(.footnote).foregroundStyle(.secondary)
                    }
                    Button {
                        UIPasteboard.general.string = Updater.source
                        copied = true
                    } label: {
                        Label(copied ? "Source Link Copied" : "Copy the Source Link",
                              systemImage: copied ? "checkmark" : "link")
                    }
                }
            }
            Section {
                Button { Task { await updater.check() } } label: {
                    if updater.checking {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Checking…")
                        }
                    } else {
                        Label("Check for Updates Now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(updater.checking)
                if let problem = updater.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } footer: {
                if let checked = updater.checked, updater.problem == nil {
                    Text("Checked \(checked.formatted(date: .abbreviated, time: .shortened)).")
                } else {
                    Text("The feeds are the AltStore / SideStore sources this project publishes; a check needs a network.")
                }
            }
            // An update installs over the app and keeps its library; a lapsed signature deletes it, and then only a copy
            // taken out of the app comes back. Made here, it carries the books, the covers, the reading log and the settings.
            Section {
                Button { backUp() } label: {
                    if backupBusy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Making a backup…")
                        }
                    } else {
                        Label("Back Up Everything First", systemImage: "externaldrive.badge.icloud")
                    }
                }
                .disabled(backupBusy)
                Button { showRestore = true } label: {
                    Label("Restore a Backup…", systemImage: "square.and.arrow.down")
                }
                .disabled(backupBusy)
            } header: {
                Text("Before you update")
            } footer: {
                Text("Save the backup to Files or iCloud Drive, then update in AltStore or SideStore. Updating over the app keeps your library; when the signing lapses and iOS deletes it, only that copy comes back — books, covers, reading log, goals and settings. Book files are left out unless Settings → Backup → Include book files is on.")
            }
        }
        .navigationTitle("Updates")
        .navigationBarTitleDisplayMode(.inline)
        // the feeds are read once, as the page opens: a check already made is not repeated
        .task { if updater.checked == nil { await updater.check() } }
        .onDisappear { copied = false }
        .sheet(item: $shareItem) { ShareSheet(items: [$0.url]) }
        .fileImporter(isPresented: $showRestore, allowedContentTypes: [.zip]) { result in
            switch result {
            case let .success(url): restore(url)
            case let .failure(error): message = error.localizedDescription
            }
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

    /// A backup of everything, handed to the share sheet to keep in Files or iCloud Drive.
    private func backUp() {
        message = nil
        backupBusy = true
        Task {
            defer { backupBusy = false }
            do {
                shareItem = ShareItem(url: try await BackupStore(library: library).exportBackup())
            } catch {
                message = error.localizedDescription
                Log.error("backup", "export failed: \(error.localizedDescription)")
            }
        }
    }

    /// A backup from Files put back: books that are not here are added, and the settings take.
    private func restore(_ url: URL) {
        message = nil
        backupBusy = true
        Task {
            defer { backupBusy = false }
            do {
                let result = try await BackupStore(library: library).importBackup(url)
                message = "Restored \(result.restored) book\(result.restored == 1 ? "" : "s")"
                    + (result.skipped > 0 ? " · skipped \(result.skipped)" : "")
                    + " — the settings are back too."
            } catch {
                message = error.localizedDescription
                Log.error("backup", "restore failed: \(error.localizedDescription)")
            }
        }
    }
}
