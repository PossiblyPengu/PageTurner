import UIKit

/// Picking the books to add in Files — iOS's own document picker, put up over whatever is on screen, any number of
/// books at once. It was SwiftUI's `.fileImporter`, which on iOS 26 left the picker up with the files tapped never coming
/// back (the same as the backup's Restore, `BackupFilePicker`).
///
/// **A copy, not the file where it is** (`asCopy: true`). Opened in place, a pick has iOS give the app the right to the
/// file where it sits; on the FlareStore install that never came (Dec 2026: the picker's Open did nothing, with no error
/// and no line in the log, as "Open in" from Files did and the backup's Restore picker had). A copy is made into the
/// app's own temporary folder, which needs no such right — the Restore picker has picked that way since. So a folder
/// can't be picked any more (a folder isn't copied): an audiobook's parts are picked together instead. The copies go
/// once their books are in (`discard`).
@MainActor
final class BookFilePicker: NSObject, UIDocumentPickerDelegate {
    static let shared = BookFilePicker()
    private var adding: (([URL]) async -> Void)?

    /// What the picker offers: the library's kinds of book, less a folder (`LibraryView.pickerTypes`).
    static let types = LibraryView.pickerTypes.filter { $0 != .folder }

    /// Puts the picker up. `add` is given the copies of the files chosen once the picker has gone — so the library's
    /// "Added …" and any report show over the page — and is not called if the picker is cancelled. The copies are
    /// removed once it returns.
    ///
    /// The screen to put it over is waited for, for a few seconds: the Home Screen's Add Books on a cold launch asks
    /// before the window has a root on screen, and a picker presented then is refused by UIKit without a word — the
    /// library came up with no picker. `.fileImporter` was state SwiftUI put up once it could; this waits the same way.
    func present(_ add: @escaping ([URL]) async -> Void) {
        Task { @MainActor in
            for _ in 0 ..< 50 {
                if let top = Self.top(), top.viewIfLoaded?.window != nil, !top.isBeingPresented, !top.isBeingDismissed {
                    show(over: top, add)
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            Log.error("import", "no screen to put the file picker up over")
        }
    }

    private func show(over top: UIViewController, _ add: @escaping ([URL]) async -> Void) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: Self.types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        adding = add
        Log.event("import", "file picker up over \(type(of: top))")
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let add = adding
        adding = nil
        Log.event("import", "file picker gave \(urls.count) file(s)" + (add == nil ? ", with nobody waiting for them" : ""))
        guard !urls.isEmpty, let add else {
            urls.forEach(Self.discard)
            return
        }
        Task { @MainActor in
            // the picker takes itself down after a pick; what is asked for before it has gone is not shown
            for _ in 0 ..< 40 where controller.presentingViewController != nil {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            await add(urls)
            urls.forEach(Self.discard)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Log.event("import", "file picker cancelled")
        adding = nil
    }

    /// Removes a copy the picker made once its book is in — only ever a file in the app's own temporary folder, never
    /// the book picked in Files.
    static func discard(_ url: URL) {
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
        guard url.resolvingSymlinksInPath().path.hasPrefix(temporary) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The screen showing now: the window's root, or whatever it has put up over itself (a sheet). Only a scene in
    /// front: one still coming up has nothing a picker can go over yet.
    private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
        var controller = scene?.keyWindow?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
        return controller
    }
}
