import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A build of Pageturner from one of the update feeds — newer than the one that is running.
struct AppUpdate: Identifiable, Hashable {
    /// "stable" or "nightly": the feed it came from.
    let channel: String
    let version: String
    let build: Int
    let date: String
    let notes: String
    let feed: URL
    /// This build's own IPA — what FlareStore signs from a URL, or what goes into Sideloadly.
    let ipa: URL?

    var id: String { "\(channel)-\(build)" }

    /// "2.8.1 (412)" for a stable build, "Nightly build 412" for a nightly one.
    var title: String {
        channel == "stable" ? "\(version) (\(build))" : "Nightly build \(build)"
    }
}

/// Checks the update feeds the project publishes (`Tools/make-update-feed.py`: `.github/workflows/ios.yml` rolls the
/// nightly one onto every green build on `main`, `ios-release.yml` the stable one onto every `v*` tag) for a build newer
/// than this one. A sideloaded app can't update itself — the source added in FlareStore installs the next build on the
/// phone (`Tools/make-altstore-source.py`), or Sideloadly from a computer — but it can say a newer build is there, which,
/// and hand over its IPA; every build number rises over the one before it.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// The feeds, each with the channel it publishes. `docs/_redirects` points both at their rolling releases.
    private static let feeds: [(channel: String, url: String)] = [
        ("stable", "https://pageturner.pages.dev/update.json"),
        ("nightly", "https://pageturner.pages.dev/update-nightly.json"),
    ]

    /// The channel the reader hears about first, and the last build they would rather not hear about again.
    static let channelKey = "updater-channel"
    static let skippedKey = "updater-skip-build"

    /// The channel the reader follows: a build on it is what the Updates row reports, and one on the other only says
    /// that a newer build is there. Changing it reads the feeds again.
    @Published var channel: String {
        didSet {
            UserDefaults.standard.set(channel, forKey: Self.channelKey)
            if oldValue != channel { Task { await check() } }
        }
    }

    /// A build the reader skipped: it stops being offered, and the ones after it do not.
    @Published private(set) var skipped: Int

    /// A newer build published on the channel the reader does not follow.
    @Published private(set) var elsewhere: AppUpdate?

    @Published private(set) var checking = false
    /// When the feeds were last read — nil until they have been.
    @Published private(set) var checked: Date?
    /// The newest build that is newer than this one, on the channel the reader follows.
    @Published private(set) var newest: AppUpdate?
    /// Why the check could not read a feed — a feed that answered leaves this nil.
    @Published private(set) var problem: String?

    /// The channel and the build skipped are the reader's own, kept between launches.
    init() {
        let saved = UserDefaults.standard.string(forKey: Self.channelKey) ?? "stable"
        channel = Self.feeds.contains { $0.channel == saved } ? saved : "stable"
        skipped = UserDefaults.standard.integer(forKey: Self.skippedKey)
    }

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
        // which build the page reports is the rule's own, checked on Linux: a build the reader skipped is not offered
        // again, the channel they follow is what the row reports, and the other only says a newer one is published there
        let choice = UpdateRule.choose(found.map { UpdateRule.Build(channel: $0.channel, build: $0.build) },
                                       channel: channel, skipped: skipped)
        func update(_ build: UpdateRule.Build?) -> AppUpdate? {
            guard let build else { return nil }
            return found.first { $0.channel == build.channel && $0.build == build.build }
        }
        newest = update(choice.newest)
        elsewhere = update(choice.elsewhere)
        checked = Date()
        problem = read == 0 ? (failure ?? UpdateError.feed.localizedDescription) : nil
    }

    /// Skip a build: it stops being offered, and the ones after it do not.
    func skip(_ update: AppUpdate) {
        skipped = update.build
        UserDefaults.standard.set(update.build, forKey: Self.skippedKey)
        if newest?.build == update.build { newest = nil }
        if elsewhere?.build == update.build { elsewhere = nil }
    }

    /// The newest build a feed lists: the first of its `builds`, which are written newest first.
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
              let entry = (root["builds"] as? [[String: Any]])?.first,
              let build = integer(entry["build"])
        else { throw UpdateError.feed }
        return AppUpdate(channel: channel, version: entry["version"] as? String ?? "—", build: build,
                         date: entry["date"] as? String ?? "", notes: entry["notes"] as? String ?? "", feed: url,
                         ipa: (entry["ipa"] as? String).flatMap { URL(string: $0) })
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

    var errorDescription: String? { "The update feed answered with something it can’t read." }
}

/// Settings → Updates: what is installed, whether a newer build is published, and the way to install it — Pageturner's
/// source opened in FlareStore, which installs it on the phone, or the IPA for Sideloadly on a computer — since a
/// sideloaded app can’t install itself.
struct UpdatesSettingsPage: View {
    /// The one source FlareStore adds (`docs/_redirects`: both channels in one list), and the link that opens it there —
    /// the install page's Add to FlareStore.
    static let flareStoreSource = "https://pageturner.pages.dev/flarestore.json"
    static let flareStoreLink = URL(string: "flarestore://viewSource=\(flareStoreSource)")

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.openURL) private var openURL
    @ObservedObject private var updater = Updater.shared
    @State private var copied = false
    /// FlareStore did not take the link (not installed, or it opens sources another way): the source's address was
    /// copied instead, to paste under App Repositories.
    @State private var sourceCopied = false
    @State private var shareItem: ShareItem?
    @State private var backupBusy = false
    @State private var showRestore = false
    @State private var message: String?
    /// What the last backup taken holds, said under the button that made it.
    @State private var exportLine: String?
    /// The backup picked in Files, and what it holds — put back only by the sheet that says so.
    @State private var picked: URL?
    @State private var contents: BackupStore.Contents?

    var body: some View {
        PTForm {
            Section {
                LabeledContent("Installed", value: updater.installedLabel)
                // the channel followed: a build on it is what this page reports
                Picker("Channel", selection: $updater.channel) {
                    Text("Stable").tag("stable")
                    Text("Nightly").tag("nightly")
                }
                if let update = updater.newest {
                    LabeledContent("Newer", value: update.title)
                    if !update.date.isEmpty { LabeledContent("Published", value: update.date) }
                } else if updater.checked != nil, updater.problem == nil {
                    LabeledContent("Newer", value: updater.skipped > updater.installed.build
                        ? "Build \(updater.skipped) skipped" : "None yet")
                }
            } header: {
                Text("Pageturner")
            } footer: {
                Text("FlareStore installs an update from Pageturner’s source over this one and keeps your library. Sideloadly on a computer does too.")
            }
            // a newer build on the channel not followed: said once, so a channel is not a blind spot
            if let other = updater.elsewhere {
                Section {
                    LabeledContent(other.channel == "nightly" ? "Nightly" : "Stable", value: other.title)
                    Button { updater.channel = other.channel } label: {
                        Label("Follow \(other.channel == "nightly" ? "Nightly" : "Stable") Instead",
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                } footer: {
                    Text(other.channel == "nightly"
                         ? "Nightly builds come from every green build on main."
                         : "Stable builds come from the tagged releases.")
                }
            }
            if let update = updater.newest {
                Section("What’s new") {
                    if !update.notes.isEmpty {
                        Text(update.notes).font(.footnote).foregroundStyle(.secondary)
                    }
                    // Pageturner's source in FlareStore lists this build; where FlareStore won't take the link, its
                    // address is copied to paste there
                    if let link = Self.flareStoreLink {
                        Button {
                            openURL(link) { opened in
                                guard !opened else { return }
                                UIPasteboard.general.string = Self.flareStoreSource
                                sourceCopied = true
                            }
                        } label: {
                            Label(sourceCopied ? "Source Link Copied for FlareStore" : "Install with FlareStore",
                                  systemImage: sourceCopied ? "checkmark" : "arrow.down.app")
                        }
                    }
                    if let ipa = update.ipa {
                        // this build's own IPA: FlareStore signs from a URL
                        Button {
                            UIPasteboard.general.url = ipa
                            copied = true
                        } label: {
                            Label(copied ? "Download Link Copied" : "Copy the Download Link",
                                  systemImage: copied ? "checkmark" : "link")
                        }
                        // the IPA goes to the computer Sideloadly runs on: AirDrop, Messages or Mail it there
                        ShareLink(item: ipa) {
                            Label("Send the IPA to Your Computer", systemImage: "square.and.arrow.up")
                        }
                    }
                    // a build the reader won't take is not announced again; the ones after it still are
                    Button { updater.skip(update) } label: {
                        Label("Skip This Build", systemImage: "eye.slash")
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
                    Text("A check needs a network.")
                }
            }
            // An update installs over the app and keeps its library — signed with the same certificate. Signed another way
            // (moving from Sideloadly to FlareStore, say), or after the app was deleted, only a copy taken out of the app
            // comes back. Made here, it carries the books, the covers, the reading log and the settings.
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
                if let exportLine {
                    Text(exportLine)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Before you update")
            } footer: {
                Text("Save it to Files or iCloud Drive before updating, and before moving to FlareStore from Sideloadly: a copy signed another way starts with an empty library, until this is restored in it.")
            }
        }
        .navigationTitle("Updates")
        .navigationBarTitleDisplayMode(.inline)
        // the feeds are read once, as the page opens: a check already made is not repeated
        .task { if updater.checked == nil { await updater.check() } }
        .onDisappear {
            copied = false
            sourceCopied = false
        }
        .sheet(item: $shareItem) { ShareSheet(items: [$0.url]) }
        .fileImporter(isPresented: $showRestore, allowedContentTypes: [.zip]) { result in
            switch result {
            case let .success(url): look(inside: url)
            case let .failure(error): message = error.localizedDescription
            }
        }
        // what the archive holds, before it replaces anything
        .sheet(item: $contents) { contents in
            RestorePreviewSheet(name: picked?.lastPathComponent ?? "Backup", contents: contents) {
                self.contents = nil
                if let url = picked { restore(url) }
                picked = nil
            } onCancel: {
                self.contents = nil
                picked = nil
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

    /// A backup of everything, handed to the share sheet to keep in Files or iCloud Drive — and what it holds said in
    /// one line under the button.
    private func backUp() {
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

    /// A backup picked in Files is read first: the sheet says what it holds, and only its Restore puts it back.
    private func look(inside url: URL) {
        message = nil
        backupBusy = true
        Task {
            defer { backupBusy = false }
            do {
                picked = url
                contents = try await BackupStore(library: library).contents(of: url)
            } catch {
                picked = nil
                message = error.localizedDescription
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
