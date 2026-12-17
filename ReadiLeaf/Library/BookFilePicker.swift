import UIKit
import UniformTypeIdentifiers

/// Picking the books to add in Files, any number at once (`DocumentPicker`). They come back as copies, so a folder can't
/// be picked any more (a folder isn't copied): an audiobook's parts are picked together instead. The copies go once
/// their books are in.
@MainActor
enum BookFilePicker {
    private static let picker = DocumentPicker(log: "import")

    /// What the picker offers: the library's kinds of book, less a folder (`LibraryView.pickerTypes`).
    static let types = LibraryView.pickerTypes.filter { $0 != .folder }

    /// Puts the picker up. `add` is given the copies of the files chosen once the picker has gone — so the library's
    /// "Added …" and any report show over the page — and is not called if the picker is cancelled. The Home Screen's
    /// Add Books on a cold launch asks before the window has a root on screen: the picker waits for it.
    static func present(_ add: @escaping ([URL]) async -> Void) {
        picker.present("file picker", types: types, many: true) { urls in
            await add(urls)
            urls.forEach { DocumentPicker.discard($0) }
        }
    }
}
