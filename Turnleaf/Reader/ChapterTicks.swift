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

/// Where a link — a contents entry — begins in the whole book, 0…1, without rendering it. Readium's `locate(link)`
/// places a link only in its file: it names the file and the fragment and leaves `totalProgression` nil (Readium
/// 3.11's `DefaultLocatorService`, which EPUBs and PDFs both use). Every chapter tick, scrubber caption, story end
/// and the audiobook's way back into the ebook read that nil, so none of them ever had a chapter to go by. Worked out
/// here from Readium's positions instead (`positionsByReadingOrder`, each file's positions as shares of the book).
/// Foundation only, so the Linux checks run it.
enum BookPlaces {
    /// Where each file begins: its first position, or — a file with none — where the one before it began.
    static func fileStarts(_ positions: [[Double]]) -> [Double] {
        var starts: [Double] = []
        for file in positions {
            let first = file.first.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
            starts.append(first ?? starts.last ?? 0)
        }
        return starts
    }

    /// Where each entry begins, or nil where that cannot be known without rendering. `files[i]` is the reading-order
    /// index of entry i's file (nil: not in the book), `fragments[i]` what follows its `#`. A PDF's `page=N` is that
    /// page's position. Otherwise an entry is where its file begins when it is the first entry in that file — a
    /// chapter a file, the usual way, whether or not its link names an anchor at the top — and nil when an earlier
    /// entry already began that file: a second chapter in one file is somewhere inside it, and a chapter named in the
    /// wrong place is worse than none.
    static func entryStarts(files: [Int?], fragments: [String?], positions: [[Double]]) -> [Double?] {
        let starts = fileStarts(positions)
        var begun = Set<Int>()
        return zip(files, fragments).map { file, fragment -> Double? in
            guard let file, starts.indices.contains(file) else { return nil }
            if let page = pageNumber(in: fragment) {
                let pages = positions[file]
                guard pages.indices.contains(page - 1), pages[page - 1].isFinite else { return nil }
                begun.insert(file)
                return min(max(pages[page - 1], 0), 1)
            }
            guard !begun.contains(file) else { return nil }
            begun.insert(file)
            return starts[file]
        }
    }

    /// The page a PDF link's fragment names — `page=12` — nil for any other fragment.
    static func pageNumber(in fragment: String?) -> Int? {
        guard let fragment else { return nil }
        for part in fragment.split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2, pair[0].lowercased() == "page", let page = Int(pair[1]), page >= 1 { return page }
        }
        return nil
    }
}
