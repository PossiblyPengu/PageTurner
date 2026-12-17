import SwiftUI

/// A backup made by hand, and one put back: the same on Settings → Backup and on Settings → Updates' "Before you
/// update", so it is written once. A backup picked in Files is read first — the sheet says what it holds, and only its
/// Restore puts it back (`RestorePreviewSheet`). The page shows the buttons; `.backupByHand(_:library:)` on the page
/// (not on a section, which SwiftUI would repeat on each of its rows) puts up the share sheet, that sheet and the alert.
@MainActor
final class BackupByHand: ObservableObject {
    @Published private(set) var busy = false
    @Published var message: String?
    /// What the last backup taken holds, said under the button that made it.
    @Published private(set) var exportLine: String?
    @Published var shareItem: ShareItem?
    /// The backup picked in Files, and what it holds — put back only by the sheet that says so.
    @Published private(set) var picked: URL?
    @Published var contents: BackupStore.Contents?

    /// A backup of everything, handed to the share sheet to keep in Files or iCloud Drive — and what it holds said in
    /// one line under the button.
    func export(_ library: LibraryStore) {
        message = nil
        exportLine = nil
        busy = true
        Task {
            defer { busy = false }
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

    /// Restore a Backup…: the picker, then the sheet saying what the backup picked holds.
    func pick(_ library: LibraryStore) {
        BackupFilePicker.present { [weak self] url in
            guard let self else { BackupFilePicker.discard(url); return }   // the page went while the picker was up
            look(inside: url, library)
        }
    }

    private func look(inside url: URL, _ library: LibraryStore) {
        message = nil
        busy = true
        if picked != url { BackupFilePicker.discard(picked) }   // a sheet swiped away leaves its copy behind
        Task {
            defer { busy = false }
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

    /// The sheet's Restore: the backup from Files put back — books that are not here are added, and the settings take.
    fileprivate func restorePicked(_ library: LibraryStore) {
        contents = nil
        guard let url = picked else { return }
        picked = nil
        message = nil
        busy = true
        Task {
            defer { busy = false; BackupFilePicker.discard(url) }
            do {
                say(try await BackupStore(library: library).importBackup(url))
            } catch {
                message = error.localizedDescription
                Log.error("backup", "restore failed: \(error.localizedDescription)")
            }
        }
    }

    /// The sheet's Cancel: nothing is put back, and the copy the picker made goes.
    fileprivate func cancelPicked() {
        contents = nil
        BackupFilePicker.discard(picked)
        picked = nil
    }

    /// A backup from the Drive: downloaded, then restored the way a file from Files is.
    func restoreFromDrive(_ file: GoogleDrive.File, _ library: LibraryStore) {
        message = nil
        busy = true
        Task {
            defer { busy = false }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("drive-restore-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: directory) }
            do {
                let url = try await DriveClient.shared.download(file, into: directory)
                say(try await BackupStore(library: library).importBackup(url))
            } catch {
                message = (error as? DriveError)?.message ?? error.localizedDescription
                Log.error("backup", "restore from Drive failed: \(error.localizedDescription)")
            }
        }
    }

    private func say(_ r: BackupStore.RestoreResult) {
        message = "Restored \(r.restored) book\(r.restored == 1 ? "" : "s")"
            + (r.skipped > 0 ? " · skipped \(r.skipped)" : "")
            + (r.settings ? " · the settings are back too." : ".")
    }
}

private struct BackupByHandSheets: ViewModifier {
    @ObservedObject var backup: BackupByHand
    let library: LibraryStore

    func body(content: Content) -> some View {
        content
            .sheet(item: $backup.shareItem) { ShareSheet(items: [$0.url]) }
            // what the archive holds, before it replaces anything
            .sheet(item: $backup.contents) { contents in
                RestorePreviewSheet(name: backup.picked?.lastPathComponent ?? "Backup", contents: contents) {
                    backup.restorePicked(library)
                } onCancel: {
                    backup.cancelPicked()
                }
            }
            .alert("Backup", isPresented: Binding(
                get: { backup.message != nil },
                set: { if !$0 { backup.message = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(backup.message ?? "")
            }
    }
}

extension View {
    /// The share sheet, the restore's sheet and the alert of `backup`, put up over this page.
    func backupByHand(_ backup: BackupByHand, library: LibraryStore) -> some View {
        modifier(BackupByHandSheets(backup: backup, library: library))
    }
}
