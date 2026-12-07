import SwiftUI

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
