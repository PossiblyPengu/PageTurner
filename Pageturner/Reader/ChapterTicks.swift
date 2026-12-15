import Foundation

/// One contents entry: its title and where it begins (0…1) — what the scrubber's caption names.
struct ChapterMark: Codable, Hashable {
    var at: Double
    var title: String
}

/// Where a book's chapters begin, kept with the book: the scrubber's ticks and their marks, and the first file they
/// were located from — its size and when it was written. Opening the same book again reads them back instead of locating
/// every contents entry (`ReaderModel.learnChapterTicks`); a file that has changed no longer fits, so it locates again.
/// The book's print pages are kept here too (`pageTicks`, `PageNumbers`), read from the page list on the same terms.
/// Foundation only, so the Linux checks run the rule that decides whether a cache still fits.
struct ChapterCache: Codable, Hashable {
    var size: Int
    var modified: Date
    var ticks: [Double]
    var marks: [ChapterMark]
    /// Where each print page begins, 0…1, the first page first (`PageNumbers`) — nil for a book that gives no pages,
    /// and for a cache kept before the pages were: that book reads its page list again on the next open.
    var pageTicks: [Double]? = nil

    /// Whether the cache still fits a file of this size and date — a file of another size, or one written since, is
    /// another copy of the book (given back, imported again), whose contents may begin somewhere else.
    func covers(size: Int, modified: Date) -> Bool {
        self.size == size && abs(self.modified.timeIntervalSince(modified)) < 1
    }
}
