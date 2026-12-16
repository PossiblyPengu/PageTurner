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

    section("An EPUB's page list, placed in the book")
    // three files, beginning at 0, 0.4 and 0.7 of the book: two pages in the first, three in the second, one in the last
    let starts = [0.0, 0.4, 0.7]
    let placed = PageNumbers.spread(files: [0, 0, 1, 1, 1, 2], starts: starts)
    check("one place for every entry", placed.count == 6, "\(placed)")
    check("a file's first page is where the file begins",
          placed[0] == 0 && abs(placed[2] - 0.4) < 1e-9 && abs(placed[5] - 0.7) < 1e-9, "\(placed)")
    check("its other pages spread evenly through it, before the next file",
          abs(placed[1] - 0.2) < 1e-9 && abs(placed[3] - 0.5) < 1e-9 && abs(placed[4] - 0.6) < 1e-9, "\(placed)")
    check("so the page a place is on is the list's own page",
          PageNumbers.page(at: 0.55, in: placed) == 4 && PageNumbers.page(at: 0.95, in: placed) == 6)
    let gap = PageNumbers.spread(files: [0, nil, 1], starts: [0, 0.5])
    check("an entry whose file is not in the book keeps its number, at the place before it",
          gap == [0, 0, 0.5], "\(gap)")
    check("a file named past the book is not in it either",
          PageNumbers.spread(files: [0, 7], starts: [0, 0.5]) == [0, 0])
    check("no files, no places", PageNumbers.spread(files: [0, 1], starts: []).isEmpty)

    section("A contents entry, placed in the book")
    // three files of an EPUB: positions as shares of the book
    let byFile: [[Double]] = [[0, 0.1, 0.2], [0.3, 0.5], [], [0.8, 0.9]]
    check("each file begins at its first position; one with none where the one before it did",
          BookPlaces.fileStarts(byFile) == [0, 0.3, 0.3, 0.8])
    let chapters = BookPlaces.entryStarts(files: [0, 1, 3], fragments: [nil, "ch2", nil], positions: byFile)
    check("a chapter a file: each where its file begins, an anchor at the top or not", chapters == [0, 0.3, 0.8])
    let shared = BookPlaces.entryStarts(files: [0, 0, 1], fragments: ["c1", "c2", nil], positions: byFile)
    check("a second chapter inside a file already begun is not guessed at", shared == [0, nil, 0.3])
    check("an entry whose file is not in the book has no place",
          BookPlaces.entryStarts(files: [nil, 9], fragments: [nil, nil], positions: byFile) == [nil, nil])
    let pdf: [[Double]] = [[0, 0.25, 0.5, 0.75]]
    check("a PDF's page=N is that page's position",
          BookPlaces.entryStarts(files: [0, 0, 0], fragments: ["page=1", "page=3", "page=4"], positions: pdf)
              == [0, 0.5, 0.75])
    check("a page the PDF does not have has no place",
          BookPlaces.entryStarts(files: [0], fragments: ["page=9"], positions: pdf) == [nil])
    check("the page is read from the fragment, among other parameters too",
          BookPlaces.pageNumber(in: "page=12") == 12 && BookPlaces.pageNumber(in: "zoom=2&page=3") == 3
              && BookPlaces.pageNumber(in: "ch2") == nil && BookPlaces.pageNumber(in: "page=0") == nil
              && BookPlaces.pageNumber(in: nil) == nil)
}
