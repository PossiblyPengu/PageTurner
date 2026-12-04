import Foundation

/// What the Spotlight index is keyed on: a book is indexed again when anything Spotlight shows changes.
///
/// Its title, author and description were all of it, so a jacket the reader picked never reached Spotlight — the index
/// keeps the thumbnail it was given, and a book kept the cover it had when it was added until a title was edited. The
/// cover's place and the writing that made it are part of the key now. Pure, so `ios/Checks` runs it.
enum SpotlightSignature {
    /// One line a book, in the order the library is in. `cover` says where that book's jacket is, if it is anywhere.
    static func of(_ books: [Book], cover: (Book) -> URL?) -> [String] {
        books.map { book in
            var line = "\(book.id.uuidString)|\(book.title)|\(book.author)|\(book.bookDescription ?? "")|"
            line += cover(book).map { stamp(of: $0) } ?? "-"
            return line
        }
    }

    /// A cover file as it is now: its name (a picked jacket can land as another kind of image) and the writing that
    /// made it. "" while there is no file — so the same absence twice is the same key, not a reindex every time.
    ///
    /// Read through `FileManager`, not `URL.resourceValues`: those are cached on the URL instance, so a jacket written
    /// again under the same name (the reader picking a new one) kept the size and date it first had — and a file since
    /// deleted still looked there.
    static func stamp(of url: URL) -> String {
        guard let values = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = values[.size] as? Int
        else { return "" }
        let written = (values[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(url.lastPathComponent):\(size):\(written)"
    }
}
