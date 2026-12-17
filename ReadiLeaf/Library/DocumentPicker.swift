import UIKit
import UniformTypeIdentifiers

/// iOS's own document picker, put up over whatever is on screen: how ReadiLeaf picks anything in Files — the books to
/// add (`BookFilePicker`), a backup to restore (`BackupFilePicker`), a font (`FontFilePicker`), and the folders
/// Auto-import watches and backups go to (`FolderPicker`). Each was SwiftUI's `.fileImporter` once; on iOS 26 a file
/// tapped in a picker put up that way never came back, and hung off a form section SwiftUI repeated it on every row.
///
/// **Files come back as copies** in the app's temporary folder (`asCopy`). Opened where it is, a pick has iOS give the
/// app the right to the file where it sits; on the FlareStore install that never came (Dec 2026: the picker's Open did
/// nothing, with no error and no line in the log). A copy needs no such right; `discard` removes it once it is used. A
/// folder can't be copied, so a folder is the one thing picked in place. Every step is logged: a picker put up with
/// nothing after it in the log is a pick iOS never handed back.
@MainActor
final class DocumentPicker: NSObject, UIDocumentPickerDelegate {
    /// The log's area ("import", "backup", "fonts", "folders") and what it calls this picker.
    private let area: String
    private var name = ""
    private var picked: (([URL]) async -> Void)?

    /// One for each kind of pick, kept for as long as the app runs: the picker holds its delegate weakly.
    init(log area: String) {
        self.area = area
    }

    /// Puts the picker up, once there is a screen to put it over: a few seconds at most. A picker presented on a cold
    /// launch, before the window has a root on screen, or while a sheet is still coming up or going, is refused by UIKit
    /// without a word. `picked` is given what was chosen once the picker has gone — so what it shows next has the
    /// screen — and is not called if the picker is cancelled. `name` is what the log calls it.
    func present(_ name: String, types: [UTType], asCopy: Bool = true, many: Bool = false,
                 _ picked: @escaping ([URL]) async -> Void) {
        Task { @MainActor in
            for _ in 0 ..< 50 {
                if let top = Self.top(), top.viewIfLoaded?.window != nil, !top.isBeingPresented, !top.isBeingDismissed {
                    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: asCopy)
                    picker.allowsMultipleSelection = many
                    picker.shouldShowFileExtensions = true
                    picker.delegate = self
                    self.name = name
                    self.picked = picked
                    Log.event(area, "\(name) up over \(type(of: top))")
                    top.present(picker, animated: true)
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            Log.error(area, "no screen to put the \(name) up over")
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let done = picked
        picked = nil
        Log.event(area, "\(name) gave \(urls.count) item(s)" + (done == nil ? ", with nobody waiting for them" : ""))
        guard !urls.isEmpty, let done else {
            urls.forEach { Self.discard($0) }
            return
        }
        Task { @MainActor in
            // the picker takes itself down after a pick; what is asked for before it has gone is not shown
            for _ in 0 ..< 40 where controller.presentingViewController != nil {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            await done(urls)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Log.event(area, "\(name) cancelled")
        picked = nil
    }

    /// Removes a copy the picker made, once it is used — only ever a file in the app's own temporary folder, never the
    /// one picked in Files (nor a folder picked where it is).
    nonisolated static func discard(_ url: URL?) {
        guard let url else { return }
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
