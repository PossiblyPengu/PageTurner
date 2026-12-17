import UIKit
import UniformTypeIdentifiers

/// Picking a folder in Files — the one Auto-import watches, the one automatic backups go to: iOS's own document picker,
/// put up over whatever is on screen. It was SwiftUI's `.fileImporter`, as the book and backup pickers were before the
/// picker's Open did nothing there on iOS 26 (`BookFilePicker`, `BackupFilePicker`; Dec 2026 it did nothing here too).
///
/// A folder is the one thing still picked in place: it can't be handed over as a copy, and a folder watched or backed
/// up into has to be the real one. That is the way the books' picker failed on the FlareStore install, so every step
/// is logged: a picker put up with nothing after it in the log is a pick iOS never handed back.
@MainActor
final class FolderPicker: NSObject, UIDocumentPickerDelegate {
    static let shared = FolderPicker()
    private var picked: ((URL) -> Void)?
    private var purpose = ""

    /// Puts the picker up — `purpose` names it in the log ("watch", "backup"). `picked` gets the folder chosen, opened
    /// where it is (security-scoped), once the picker has gone; it is not called if the picker is cancelled.
    func present(for purpose: String, _ picked: @escaping (URL) -> Void) {
        Task { @MainActor in
            // a picker asked for while a sheet is still coming up or going is refused by UIKit without a word
            for _ in 0 ..< 50 {
                if let top = Self.top(), top.viewIfLoaded?.window != nil, !top.isBeingPresented, !top.isBeingDismissed {
                    show(over: top, purpose, picked)
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            Log.error("folders", "no screen to put the \(purpose) folder picker up over")
        }
    }

    private func show(over top: UIViewController, _ purpose: String, _ picked: @escaping (URL) -> Void) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = self
        self.picked = picked
        self.purpose = purpose
        Log.event("folders", "\(purpose) folder picker up over \(type(of: top))")
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let done = picked
        picked = nil
        guard let url = urls.first else {
            Log.error("folders", "\(purpose) folder picker gave nothing")
            return
        }
        Log.event("folders", "\(purpose) folder picker gave “\(url.lastPathComponent)”"
            + (done == nil ? ", with nobody waiting for it" : ""))
        guard let done else { return }
        Task { @MainActor in
            // the picker takes itself down after a pick; what is asked for before it has gone is not shown
            for _ in 0 ..< 40 where controller.presentingViewController != nil {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            done(url)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Log.event("folders", "\(purpose) folder picker cancelled")
        picked = nil
    }

    /// The screen showing now: the window's root, or whatever it has put up over itself (the Settings sheet). Only a
    /// scene in front: one still coming up has nothing a picker can go over yet.
    private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
        var controller = scene?.keyWindow?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
        return controller
    }
}
