import Foundation

/// Which copy of a book to keep when the same title is in the library twice. Merging folds the others into the
/// first and **deletes their files**, so a copy that can still be opened has to come first: two copies where one
/// is furthest along but has no file (its file was removed to save space, or went missing) must keep the one that
/// can be read — otherwise the merge leaves a book that cannot be opened and throws away the one that could.
///
/// Pure, so `ios/Checks` runs it: the rest of the order is the furthest along, then the most marked up, then the
/// oldest — the same rule the sheet states as "the one worth keeping".
enum DuplicateRule {
    static func keepFirst(_ a: Book, _ b: Book, fileless: (Book) -> Bool) -> Bool {
        let readableA = !fileless(a), readableB = !fileless(b)
        if readableA != readableB { return readableA }
        if (a.progression ?? 0) != (b.progression ?? 0) { return (a.progression ?? 0) > (b.progression ?? 0) }
        let marks = a.highlights.count + a.bookmarks.count
        let other = b.highlights.count + b.bookmarks.count
        return marks != other ? marks > other : a.addedAt < b.addedAt
    }
}
