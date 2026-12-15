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
}
