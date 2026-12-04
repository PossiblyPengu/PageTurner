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

/// Whether an audiobook being imported is a book the library already has **without its files** — kept to save space, or
/// gone from under the app — so its parts go back to that book, as a single file's do.
///
/// Sizes cannot be compared here: the parts that would be measured are the ones missing. What survives them going is the
/// title, the author, how many parts there were and their kind (their extension), and that is the key — a three-part book
/// is not relinked by a one-part import, and an `.m4b` is not by an `.mp3`. Weak enough to be worth naming: two different
/// audiobooks by one author, same title and same part count, would be taken for one, which is why the ebook path's rule
/// is no stronger (title, author and extension only). Pure, so `ios/Checks` runs it.
///
/// Deliberately not `LibraryStore.canRelink`, which is the single-file screen's question (a Drive book, or one with more
/// than one part, has no one file to find in Files).
enum ImportRelink {
    /// A book as much as can be known of it while its files are gone.
    struct Shape: Equatable {
        let title: String
        let author: String
        let parts: Int
        /// Lowercased, without the dot.
        let ext: String
    }

    /// Whether `kept` is the book being brought in: the same title, author, part count and kind of file, and at least one
    /// part on each side (a book with no parts at all is nobody's).
    static func isSame(_ brought: Shape, as kept: Shape) -> Bool {
        guard brought.parts > 0, kept.parts > 0 else { return false }
        return brought == kept
    }
}
