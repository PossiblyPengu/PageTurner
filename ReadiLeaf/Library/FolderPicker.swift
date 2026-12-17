import UIKit
import UniformTypeIdentifiers

/// Picking a folder in Files — the one Auto-import watches, the one automatic backups go to (`DocumentPicker`). A folder
/// is the one thing still picked in place: it can't be handed over as a copy, and a folder watched or backed up into
/// has to be the real one. That is the way the books' picker failed on the FlareStore install, so if this one does too,
/// the log says so: a picker put up with nothing after it is a pick iOS never handed back.
@MainActor
enum FolderPicker {
    private static let picker = DocumentPicker(log: "folders")

    /// Puts the picker up — `purpose` names it in the log ("watch", "backup"). `picked` gets the folder chosen, opened
    /// where it is (security-scoped), once the picker has gone; it is not called if the picker is cancelled.
    static func present(for purpose: String, _ picked: @escaping (URL) -> Void) {
        picker.present("\(purpose) folder picker", types: [.folder], asCopy: false) { urls in
            if let url = urls.first { picked(url) }
        }
    }
}
