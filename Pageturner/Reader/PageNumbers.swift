import Foundation

/// A book's print pages: which page a place is on, and where a page begins. The pages are the publication's own — an
/// EPUB that ships a page list, a PDF's pages — and where each one begins is kept with the chapter ticks
/// (`ChapterCache.pageTicks`, 0…1, the first page first). Pure, so the checks can work it out: a book's page count
/// alone is not enough, since a page list that was never read cannot say where page 214 starts.
enum PageNumbers {
    /// "page 214 of 452" — how a place is said, in the book's own pages.
    static func label(_ page: Int, of count: Int) -> String {
        "page \(page) of \(count)"
    }

    /// The page a place is on, from where each page begins: the last page whose spot is at or before it, and the
    /// first page when the place is before them all — a book whose first page begins a hair into the book. Nil
    /// when the book gives no pages, or none of them located.
    static func page(at progression: Double, in spots: [Double]) -> Int? {
        guard !spots.isEmpty else { return nil }
        let place = progression.isFinite ? min(max(progression, 0), 1) : 0
        var page = 1
        for (i, spot) in spots.enumerated() where spot.isFinite && spot <= place + 0.000_5 {
            page = i + 1
        }
        return page
    }

    /// Where a page begins, 0…1 — nil for a number that is not a page of this book (0, the 453rd of 452, one that
    /// is not a whole number), which the field says plainly rather than turning to the nearest page.
    static func spot(of page: Int, in spots: [Double]) -> Double? {
        guard page >= 1, page <= spots.count else { return nil }
        let spot = spots[page - 1]
        return spot.isFinite ? min(max(spot, 0), 1) : nil
    }

    /// Where each entry of an EPUB's page list begins in the whole book, 0…1, one place per entry. Readium places a
    /// page-list link only in its file: its `locate(link)` names the file and the fragment, never the share of the
    /// book (Readium 3.11's `totalProgression` is nil there), so every entry was skipped and no EPUB ever showed a
    /// page number. It is worked out here from where each file of the book begins (`starts`, one per reading-order
    /// file, the first file first): the entries in one file spread evenly through it, in their own order — a print
    /// page is about as long as the next. `files[i]` is the reading-order index of entry i's file; an entry whose
    /// file is not in the book takes the place of the one before it, so the list keeps one place per entry and the
    /// footer's page n is the page list's n — the one Book Info's Go to Page opens.
    static func spread(files: [Int?], starts: [Double]) -> [Double] {
        guard !starts.isEmpty else { return [] }
        func clamped(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
        var counts: [Int: Int] = [:]
        for case let file? in files where starts.indices.contains(file) { counts[file, default: 0] += 1 }
        var seen: [Int: Int] = [:]
        var spots: [Double] = []
        for file in files {
            guard let file, let count = counts[file] else {
                spots.append(spots.last ?? 0)
                continue
            }
            let from = clamped(starts[file])
            let to = file + 1 < starts.count ? max(clamped(starts[file + 1]), from) : 1
            let nth = seen[file, default: 0]
            seen[file] = nth + 1
            spots.append(from + (to - from) * Double(nth) / Double(count))
        }
        return spots
    }
}
