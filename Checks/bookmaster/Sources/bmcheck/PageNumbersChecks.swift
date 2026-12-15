import Foundation

/// A book's print pages (`PageNumbers`): the page a place is on, where a page begins, and how a place is said —
/// and a cache kept before the pages were, which a book reads its page list again for.
func pageNumbersChecks() {
    section("Which page a place is on")
    let spots: [Double] = [0, 0.25, 0.5, 0.75]

    check("the last page that began at or before it",
          PageNumbers.page(at: 0.3, in: spots) == 2, "\(PageNumbers.page(at: 0.3, in: spots) ?? -1)")
    check("the first page for the very start", PageNumbers.page(at: 0, in: spots) == 1)
    check("the last page at the end", PageNumbers.page(at: 1, in: spots) == 4)
    check("a place before every page is the first page",
          PageNumbers.page(at: 0.05, in: [0.1, 0.5]) == 1)
    check("a place that is not a number is the first page",
          PageNumbers.page(at: .nan, in: spots) == 1 && PageNumbers.page(at: -1, in: spots) == 1)
    check("a book with no pages has no page", PageNumbers.page(at: 0.3, in: []) == nil)

    section("Where a page begins")
    check("the first page", PageNumbers.spot(of: 1, in: spots) == 0)
    check("the fourth page", PageNumbers.spot(of: 4, in: spots) == 0.75)
    check("a page the book does not have is none of it",
          PageNumbers.spot(of: 0, in: spots) == nil && PageNumbers.spot(of: 5, in: spots) == nil
              && PageNumbers.spot(of: -3, in: spots) == nil)
    check("a spot the book cannot say is no place", PageNumbers.spot(of: 2, in: [0, .nan]) == nil)
    check("a spot past the book is its end", PageNumbers.spot(of: 1, in: [2]) == 1)

    section("How a place is said")
    check("page 214 of 452", PageNumbers.label(214, of: 452) == "page 214 of 452")

    section("A cache from before the pages")
    // the cache a book was opened again from carried no pages: the book reads its page list again, and the chapter
    // ticks it does have are still read back
    let old = """
    {"size": 12, "modified": 800000000, "ticks": [0.1, 0.5], "marks": [{"at": 0.1, "title": "One"}]}
    """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .secondsSince1970
    let cache = try? decoder.decode(ChapterCache.self, from: Data(old.utf8))
    check("an older cache still reads its chapters", cache?.ticks == [0.1, 0.5] && cache?.marks.count == 1)
    check("and has no pages to read back", cache?.pageTicks == nil)
    var paged = cache
    paged?.pageTicks = [0, 0.25]
    if let paged, let data = try? JSONEncoder().encode(paged),
       let back = try? decoder.decode(ChapterCache.self, from: data) {
        check("a cache of pages is kept as it is", back.pageTicks == [0, 0.25])
    } else {
        check("a cache of pages is kept as it is", false)
    }
}
