import Foundation

/// Whether an audiobook being imported is one the library already has — the audiobook form of the single-file rule in
/// `LibraryStore.register` (same title, same author, the same bytes).
///
/// An audiobook is a file per part, so the bytes are every part's size, in play order: the same title and author, the
/// same number of parts, each part the same size in the same place. That matches a faithful re-add of the same rip, and
/// nothing else — the same audiobook at another bitrate has different sizes and stays a second copy, a one-file edition
/// does not match a many-file one, and a part whose file is gone cannot be measured, so it never counts as a match. Pure,
/// so `ios/Checks` runs it.
enum ImportDuplicate {
    /// An audiobook as its parts' sizes, in play order — nil where a file is not there to measure.
    struct Tracks: Equatable {
        let title: String
        let author: String
        let sizes: [Int?]
    }

    /// Whether `shelf` is the book being brought in as `brought`: every part measured on both sides, the same count, and
    /// each part the same size as the shelf's part in the same place.
    static func isSame(_ brought: Tracks, _ shelf: Tracks) -> Bool {
        guard !brought.sizes.isEmpty, brought.sizes.count == shelf.sizes.count else { return false }
        guard brought.title == shelf.title, brought.author == shelf.author else { return false }
        for (mine, theirs) in zip(brought.sizes, shelf.sizes) {
            guard let mine, let theirs, mine == theirs else { return false }
        }
        return true
    }
}
