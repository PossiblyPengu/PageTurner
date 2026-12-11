import Foundation

/// What an import tells the reader (`ImportReport`): a book already on the shelf gets its own alert, not the failure
/// list, and a batch that did both says both.
func importReportChecks() {
    section("What an import says afterwards")

    let nothing = ImportReport()
    check("an import that brought everything in says nothing", nothing.isEmpty)

    let shelf = ImportReport(duplicates: ["Maeve Fly"])
    check("a book already on the shelf is not a failure", !shelf.isEmpty && shelf.title == "Already in Your Library",
          shelf.title)
    check("and it is said plainly",
          shelf.message == "“Maeve Fly” is already in your library.", shelf.message)

    let twoShelf = ImportReport(duplicates: ["Maeve Fly", "Out"])
    check("two of them are still not a failure", twoShelf.title == "Already in Your Library")
    check("each named on its own line",
          twoShelf.message == "“Maeve Fly” is already in your library.\n“Out” is already in your library.",
          twoShelf.message)

    let broke = ImportReport(failures: ["cover.jpg: That file couldn’t be opened."])
    check("what really failed keeps the failure title", broke.title == "Couldn’t Add a File", broke.title)
    check("and its own line", broke.message == "cover.jpg: That file couldn’t be opened.", broke.message)

    let twoBroke = ImportReport(failures: ["a.epub: no.", "b.epub: no."])
    check("two failures are counted", twoBroke.title == "Couldn’t Add 2 Files", twoBroke.title)

    // both in one batch: the failure leads, and the book already on the shelf is still named
    let both = ImportReport(duplicates: ["Maeve Fly"], failures: ["cover.jpg: no."])
    check("a batch that did both leads with the failure", both.title == "Couldn’t Add a File", both.title)
    check("and says the duplicate first, as the thing that was not a problem",
          both.message == "“Maeve Fly” is already in your library.\ncover.jpg: no.", both.message)
}
