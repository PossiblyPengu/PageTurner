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

/// Picking a backup in Files for either page's Restore, one zip at a time — a tap on a backup picks it
/// (`DocumentPicker`). It comes back as a copy in the app's temporary folder — fetched first if it is only in iCloud —
/// so reading it twice (what it holds, then the restore) needs no security scope, and `discard` removes the copy once
/// that is done.
@MainActor
enum BackupFilePicker {
    private static let picker = DocumentPicker(log: "backup")

    /// Puts the picker up. `picked` gets the copy of the backup chosen once the picker has gone — so the sheet saying
    /// what it holds has the screen to come up on — and is not called if the picker is cancelled.
    static func present(_ picked: @escaping (URL) -> Void) {
        picker.present("backup picker", types: [.zip]) { urls in
            if let url = urls.first { picked(url) }
        }
    }

    /// Removes the copy the picker made, once its restore or the sheet before it is done with it.
    static func discard(_ url: URL?) { DocumentPicker.discard(url) }
}
