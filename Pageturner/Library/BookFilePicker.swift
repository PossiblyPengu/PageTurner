import UIKit

/// Picking the books to add in Files — iOS's own document picker, put up over whatever is on screen: any number of
/// books at once, and a folder too (an audiobook's parts, or a pile of books taken in together), where a tap picks
/// them. It was SwiftUI's `.fileImporter`, which on iOS 26 left the picker up with the files tapped never coming
/// back (the same as the backup's Restore, `BackupFilePicker`). The files come back where they are — nothing is copied
/// here — security-scoped, and `LibraryStore` holds each one's scope open while its book is copied (`expanded`).
@MainActor
final class BookFilePicker: NSObject, UIDocumentPickerDelegate {
    static let shared = BookFilePicker()
    private var picked: (([URL]) -> Void)?

    /// Puts the picker up. `picked` gets the files chosen once the picker has gone — so the library's "Added …" and
    /// any report show over the page — and is not called if the picker is cancelled.
    func present(_ picked: @escaping ([URL]) -> Void) {
        guard let top = Self.top() else {
            Log.error("import", "no screen to put the file picker up over")
            return
        }
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: LibraryView.pickerTypes, asCopy: false)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        self.picked = picked
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let done = picked
        picked = nil
        guard !urls.isEmpty, let done else { return }
        Task { @MainActor in
            // the picker takes itself down after a pick; what is asked for before it has gone is not shown
            for _ in 0 ..< 40 where controller.presentingViewController != nil {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            done(urls)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        picked = nil
    }

    /// The screen showing now: the window's root, or whatever it has put up over itself (a sheet).
    private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var controller = scene?.keyWindow?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
        return controller
    }
}
