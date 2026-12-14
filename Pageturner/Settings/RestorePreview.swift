import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A backup picked in Files, said before it replaces anything: how many books the archive holds, whether they come back
/// with their files, and whether the settings come with them. Restore is this sheet's own button, so picking a file is
/// never half a restore already — Settings → Backup and Settings → Updates both put it up (`BackupStore.contents(of:)`).
struct RestorePreviewSheet: View {
    let name: String
    let contents: BackupStore.Contents
    let onRestore: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    LabeledContent("Archive", value: name)
                    LabeledContent("Books", value: "\(contents.books)")
                    LabeledContent("Book files", value: contents.files ? "Included" : "Left out")
                    LabeledContent("Settings", value: contents.preferences ? "Included" : "Not in it")
                    if let made = contents.exportedAt {
                        LabeledContent("Made", value: made.formatted(date: .abbreviated, time: .shortened))
                    }
                } footer: {
                    Text(contents.files
                         ? "Books already here are skipped, and nothing is removed."
                         : "A book comes back without its file: open it to download or give it its file again.")
                }
            }
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Restore") { onRestore() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

/// Picking a backup in Files for either page's Restore: iOS's own document picker, put up over whatever is on screen,
/// one zip at a time — a tap on a backup picks it. It was SwiftUI's `.fileImporter`, and on iOS 26 a tapped backup never
/// came back: the picker stayed up with nothing to confirm with (on Settings → Backup it hung off a form section, which
/// SwiftUI repeats on each of the section's rows, beside the automatic backup's own folder picker). The backup comes
/// back as a copy in the app's temporary folder — fetched first if it is only in iCloud — so reading it twice (what it
/// holds, then the restore) needs no security scope, and `discard` removes the copy once that is done.
@MainActor
final class BackupFilePicker: NSObject, UIDocumentPickerDelegate {
    static let shared = BackupFilePicker()
    private var picked: ((URL) -> Void)?

    /// Puts the picker up. `picked` gets the copy of the backup chosen once the picker has gone — so the sheet saying
    /// what it holds has the screen to come up on — and is not called if the picker is cancelled.
    func present(_ picked: @escaping (URL) -> Void) {
        guard let top = Self.top() else {
            Log.error("backup", "no screen to put the backup picker up over")
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        self.picked = picked
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let done = picked
        picked = nil
        guard let url = urls.first, let done else { return }
        Task { @MainActor in
            // the picker takes itself down after a pick; a sheet asked for before it has gone is not shown
            for _ in 0 ..< 40 where controller.presentingViewController != nil {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            done(url)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        picked = nil
    }

    /// Removes the copy the picker made, once its restore or the sheet before it is done with it — only ever a file
    /// in the app's own temporary folder, never the backup picked in Files.
    static func discard(_ url: URL?) {
        guard let url else { return }
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        guard url.resolvingSymlinksInPath().path.hasPrefix(temporary) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The screen showing now: the window's root, or whatever it has put up over itself (the Settings sheet).
    private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var controller = scene?.keyWindow?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
        return controller
    }
}
