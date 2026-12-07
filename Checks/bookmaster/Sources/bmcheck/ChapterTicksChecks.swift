import Foundation

// Checks for the chapter cache kept with a book: whether the ticks located from one file still fit it, so a second
// open reads them back instead of locating every contents entry again.
func runChapterTicksChecks() {
    section("The chapter cache kept with a book")
    let day = Date(timeIntervalSince1970: 1_792_207_800)
    let cache = ChapterCache(size: 1_048_576, modified: day,
                             ticks: [0.2, 0.6],
                             marks: [ChapterMark(at: 0.2, title: "Two")])

    check("the file it was located from is covered", cache.covers(size: 1_048_576, modified: day))
    check("…within the second a copy keeps", cache.covers(size: 1_048_576, modified: day.addingTimeInterval(0.4)))
    check("a file of another size is another copy", !cache.covers(size: 1_048_577, modified: day))
    check("a file written since locates again", !cache.covers(size: 1_048_576, modified: day.addingTimeInterval(5)))
    check("a mark names its chapter, and where it begins",
          cache.marks.first?.title == "Two" && cache.marks.first?.at == 0.2)
}
