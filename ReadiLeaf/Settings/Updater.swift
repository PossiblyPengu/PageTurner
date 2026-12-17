import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A release of ReadiLeaf from the update feed — newer than the one that is running.
struct AppUpdate: Identifiable, Hashable {
    let version: String
    let build: Int
    let date: String
    let notes: String
    let feed: URL
    /// This build's own IPA — what FlareStore signs from a URL, or what goes into Sideloadly.
    let ipa: URL?

    var id: Int { build }

    /// "2.20.495": a release's version ends in its build number; an older build's says it beside it, "2.20.0 (490)".
    var title: String { Updater.label(version: version, build: build) }
}

/// Checks the update feed the project publishes (`Tools/make-update-feed.py`: `.github/workflows/ios.yml` publishes every
/// green build on `main` as a release and rolls the feed onto it) for a build newer than this one. A sideloaded app can't
/// update itself — the source added in FlareStore installs the next release on the phone
/// (`Tools/make-altstore-source.py`), or Sideloadly from a computer — but it can say a newer one is there, which, and
/// hand over its IPA; every build number rises over the one before it.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// The one feed: every release, newest first. `docs/_redirects` points it at the rolling release.
    private nonisolated static let feed = "https://readileaf.pages.dev/update.json"

    /// The last build the reader would rather not hear about again.
    nonisolated static let skippedKey = "updater-skip-build"
    /// The channel an install chose when there were two (stable and nightly): there is one now, so it is forgotten.
    private nonisolated static let retiredChannelKey = "updater-channel"

    /// A build the reader skipped: it stops being offered, and the ones after it do not.
    @Published private(set) var skipped: Int

    @Published private(set) var checking = false
    /// When the feed was last read — nil until it has been.
    @Published private(set) var checked: Date?
    /// The newest release, when it is newer than this one and not skipped.
    @Published private(set) var newest: AppUpdate?
    /// Why the check could not read the feed — a feed that answered leaves this nil.
    @Published private(set) var problem: String?

    /// The build skipped is the reader's own, kept between launches.
    init() {
        UserDefaults.standard.removeObject(forKey: Self.retiredChannelKey)
        skipped = UserDefaults.standard.integer(forKey: Self.skippedKey)
    }

    /// The version and build of the app that is running.
    var installed: (version: String, build: Int) {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleShortVersionString"] as? String ?? "—",
                Self.integer(info?["CFBundleVersion"]) ?? 0)
    }

    var installedLabel: String { Self.label(version: installed.version, build: installed.build) }

    /// A version as the page says it: a release's ends in its build number, which is not said twice ("2.20.495"); an
    /// older build's is said beside it ("2.20.0 (490)").
    nonisolated static func label(version: String, build: Int) -> String {
        version.split(separator: ".").last.map(String.init) == String(build) ? version : "\(version) (\(build))"
    }

    /// Reads the feed and keeps its newest release, if it is newer than this one and not skipped.
    func check() async {
        guard !checking else { return }
        checking = true
        problem = nil
        defer { checking = false }
        guard let url = URL(string: Self.feed) else { return }
        do {
            let latest = try await Self.latest(in: url)
            // which build the page reports is the rule's own, checked on Linux
            let choice = UpdateRule.choose(newest: latest.build, installed: installed.build, skipped: skipped)
            newest = choice == nil ? nil : latest
            checked = Date()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Skip a build: it stops being offered, and the ones after it do not.
    func skip(_ update: AppUpdate) {
        skipped = update.build
        UserDefaults.standard.set(update.build, forKey: Self.skippedKey)
        if newest?.build == update.build { newest = nil }
    }

    /// The newest build the feed lists: the first of its `builds`, which are written newest first.
    private static func latest(in url: URL) async throws -> AppUpdate {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        request.setValue("ReadiLeaf/\(version) updater", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw UpdateError.feed
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = (root["builds"] as? [[String: Any]])?.first,
              let build = integer(entry["build"])
        else { throw UpdateError.feed }
        return AppUpdate(version: entry["version"] as? String ?? "—", build: build,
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

/// Settings → Updates: what is installed, whether a newer build is published, and the way to install it — ReadiLeaf's
/// source opened in FlareStore, which installs it on the phone, or the IPA for Sideloadly on a computer — since a
/// sideloaded app can’t install itself.
struct UpdatesSettingsPage: View {
    /// The one source FlareStore adds (`docs/_redirects`: every release, newest first, ReadiLeaf's own builds only),
    /// and the link that opens it there — the install page's Add to FlareStore. Its icon is the app's own
    /// (`AppIcon.appiconset/AppIcon.png`), the leaf that is an open book.
    static let flareStoreSource = "https://readileaf.pages.dev/flarestore.json"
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
                if let update = updater.newest {
                    LabeledContent("Newer", value: update.title)
                    if !update.date.isEmpty { LabeledContent("Published", value: update.date) }
                } else if updater.checked != nil, updater.problem == nil {
                    LabeledContent("Newer", value: updater.skipped > updater.installed.build
                        ? "Build \(updater.skipped) skipped" : "None yet")
                }
            } header: {
                Text("ReadiLeaf")
            } footer: {
                Text("Every build is a release. FlareStore installs one from ReadiLeaf’s source over this one and keeps your library. Sideloadly on a computer does too.")
            }
            if let update = updater.newest {
                Section("What’s new") {
                    if !update.notes.isEmpty {
                        Text(update.notes).font(.footnote).foregroundStyle(.secondary)
                    }
                    // ReadiLeaf's source in FlareStore lists this release; where FlareStore won't take the link, its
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
                Button { BackupFilePicker.shared.present { look(inside: $0) } } label: {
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
        // what the archive holds, before it replaces anything
        .sheet(item: $contents) { contents in
            RestorePreviewSheet(name: picked?.lastPathComponent ?? "Backup", contents: contents) {
                self.contents = nil
                if let url = picked { restore(url) }
                picked = nil
            } onCancel: {
                self.contents = nil
                BackupFilePicker.discard(picked)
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

    /// A backup from Files put back: books that are not here are added, and the settings take.
    private func restore(_ url: URL) {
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
