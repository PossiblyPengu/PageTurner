import Foundation

/// A Drive audiobook card with the files it was made of: `parts` are file names, in the order the card holds them.
private func piece(
    _ title: String, author: String = "Agustina Bazterrica", parts: [String], folder: String? = "Tender Is the Flesh",
    titles: [String]? = nil, cover: String? = nil, addedAt: Double = 0
) -> Book {
    let id = UUID()
    // named as the library names a Drive book's files once they are down: <id>-<n>.<ext>
    let names = parts.indices.map { DriveBooks.localName(book: id, index: $0, part: GoogleDrive.FileRef(id: "", name: parts[$0]), audio: true) }
    var book = Book(id: id, title: title, author: author, fileName: names[0], fileNames: names,
                    addedAt: Date(timeIntervalSince1970: addedAt))
    book.drive = GoogleDrive.Source(
        parts: parts.enumerated().map { GoogleDrive.FileRef(id: "\(title)-\($0.offset)-\($0.element)", name: $0.element) },
        guessedTitle: title, folder: folder)
    book.trackTitles = titles ?? parts.map { ($0 as NSString).deletingPathExtension }
    book.coverSource = cover
    return book
}

func runDriveMergeChecks() {
    section("Drive pieces: one book that was added as several")

    // six chapter files, each taken for a book and then named for the same one by the lookup
    let chapters = (1...6).map { piece("Tender Is the Flesh", parts: ["0\($0) Chapter.mp3"]) }
    let shuffled = [chapters[3], chapters[0], chapters[5], chapters[1], chapters[4], chapters[2]]
    let plans = DriveMerge.plans(shuffled) { _ in true }
    check("six cards of one title are one plan", plans.count == 1 && plans[0].remove.count == 5, "\(plans.count)")
    check("the card that stays holds the first file", plans.first?.keep == chapters[0].id)
    check("every other card goes", Set(plans.first?.remove ?? []) == Set(chapters.dropFirst().map(\.id)))
    check("the files are in the order of their names, whatever order the cards were in",
          plans.first?.parts.map(\.name) == (1...6).map { "0\($0) Chapter.mp3" }, "\(plans.first?.parts.map(\.name) ?? [])")
    check("each track keeps its title", plans.first?.trackTitles == (1...6).map { "0\($0) Chapter" }, "\(plans.first?.trackTitles ?? [])")

    // natural order: chapter 2 before chapter 10
    let ten = [piece("Dune", author: "Frank Herbert", parts: ["ch10.mp3"], folder: "Dune"),
               piece("Dune", author: "Frank Herbert", parts: ["ch2.mp3"], folder: "Dune"),
               piece("Dune", author: "Frank Herbert", parts: ["ch1.mp3"], folder: "Dune")]
    check("ch2 comes before ch10", DriveMerge.plans(ten) { _ in true }.first?.parts.map(\.name) == ["ch1.mp3", "ch2.mp3", "ch10.mp3"])

    // cards that hold several files each keep their own order inside
    let halves = [piece("Dune", author: "Frank Herbert", parts: ["CD2 01.mp3", "CD2 02.mp3"], folder: "Dune"),
                  piece("Dune", author: "Frank Herbert", parts: ["CD1 01.mp3", "CD1 02.mp3"], folder: "Dune")]
    check("a card of several files is placed whole",
          DriveMerge.plans(halves) { _ in true }.first?.parts.map(\.name) == ["CD1 01.mp3", "CD1 02.mp3", "CD2 01.mp3", "CD2 02.mp3"])

    // a track title that is missing is the file's name
    let bare = [piece("Dune", author: "Frank Herbert", parts: ["a.mp3"], folder: "Dune", titles: []),
                piece("Dune", author: "Frank Herbert", parts: ["b.mp3"], folder: "Dune", titles: ["Second"])]
    check("a missing track title is the file's name", DriveMerge.plans(bare) { _ in true }.first?.trackTitles == ["a", "Second"],
          "\(DriveMerge.plans(bare) { _ in true }.first?.trackTitles ?? [])")

    // the title and author are folded: case, accents and punctuation do not keep two cards apart
    let folded = [piece("Tender Is the Flesh", parts: ["a.mp3"]),
                  piece("tender is the flesh.", author: "AGUSTINA  Bazterrica", parts: ["b.mp3"])]
    check("title and author are compared folded", DriveMerge.plans(folded) { _ in true }.count == 1)

    // what stays apart
    check("two cards are not one book when one has more on this phone",
          DriveMerge.plans(chapters) { $0.id == chapters[0].id }.isEmpty)
    check("only the cards with nothing down are joined",
          DriveMerge.plans(chapters) { $0.id != chapters[0].id }.first?.remove.count == 4)
    check("a different title is a different book",
          DriveMerge.plans([piece("Dune", author: "Frank Herbert", parts: ["a.mp3"], folder: "x"),
                            piece("Dune Messiah", author: "Frank Herbert", parts: ["b.mp3"], folder: "x")]) { _ in true }.isEmpty)
    check("the same title by another author is another book",
          DriveMerge.plans([piece("Emma", author: "Jane Austen", parts: ["a.mp3"], folder: "x"),
                            piece("Emma", author: "Someone Else", parts: ["b.mp3"], folder: "x")]) { _ in true }.isEmpty)
    check("a card the lookup has not named is left (a file name is no evidence)",
          DriveMerge.plans([piece("Dune", author: "", parts: ["a.mp3"]), piece("Dune", author: "", parts: ["b.mp3"])]) { _ in true }.isEmpty)
    check("two uploads of one book from different folders stay two",
          DriveMerge.plans([piece("Dune", author: "Frank Herbert", parts: ["Dune.mp3"], folder: "Scott Brick"),
                            piece("Dune", author: "Frank Herbert", parts: ["Dune.mp3"], folder: "Full Cast")]) { _ in true }.isEmpty)
    check("cards from before the folder was kept are joined with each other",
          DriveMerge.plans(chapters.map { var b = $0; b.drive?.folder = nil; return b }) { _ in true }.count == 1)
    check("but not with a card from a folder",
          DriveMerge.plans([chapters[0], { var b = chapters[1]; b.drive?.folder = nil; return b }()]) { _ in true }.isEmpty)

    // whole m4b books are editions, not chapters
    let m4b = [piece("Dune", author: "Frank Herbert", parts: ["Dune.m4b"], folder: "x"),
               piece("Dune", author: "Frank Herbert", parts: ["Dune (Full Cast).m4b"], folder: "x")]
    check("a lone .m4b is a whole book: two of a title are two editions", DriveMerge.plans(m4b) { _ in true }.isEmpty)
    let split = [piece("Dune", author: "Frank Herbert", parts: ["Dune 1.m4b", "Dune 2.m4b"], folder: "x"),
                 piece("Dune", author: "Frank Herbert", parts: ["Dune 3.m4b", "Dune 4.m4b"], folder: "x")]
    check("an .m4b in several files is still in pieces", DriveMerge.plans(split) { _ in true }.count == 1)

    // what the reader has made is never folded away
    var played = chapters[2]; played.progression = 0.2
    var placed = chapters[3]; placed.audioPosition = 120
    var marked = chapters[4]; marked.bookmarks = [Bookmark(title: "x", locatorJSON: "{}", progression: 0.1)]
    var opened = chapters[5]; opened.lastOpenedAt = Date()
    var asideCard = chapters[1]; asideCard.setAside = true
    check("a card played, placed, marked, opened or set aside stays as it is",
          [played, placed, marked, opened, asideCard].allSatisfy { !DriveMerge.isPiece($0) })
    let some = DriveMerge.plans([chapters[0], played, chapters[1]]) { _ in true }
    check("and the others around it are still joined", some.first?.remove == [chapters[1].id] && some.first?.keep == chapters[0].id)
    check("a book that is no audiobook or no Drive book is left",
          !DriveMerge.isPiece({ var b = chapters[0]; b.drive = nil; return b }())
          && !DriveMerge.isPiece(piece("Dune", parts: ["Dune.epub"])))
    var textVersion = chapters[0]; textVersion.textVersionOf = UUID()
    check("a PDF's text version is not a piece", !DriveMerge.isPiece(textVersion))

    // the card that stays: the one whose cover the reader picked
    var picked = chapters[3]; picked.coverSource = "pick"
    check("the card with a picked cover is the one that stays",
          DriveMerge.plans([chapters[0], chapters[1], picked]) { _ in true }.first?.keep == picked.id)

    // two separate books are joined separately
    let emma = [piece("Emma", author: "Jane Austen", parts: ["e1.mp3"], folder: "Emma"),
                piece("Emma", author: "Jane Austen", parts: ["e2.mp3"], folder: "Emma")]
    check("each book is its own plan", DriveMerge.plans(chapters + emma) { _ in true }.count == 2)
    // the library is asked only about cards that share a title
    var asked = 0
    _ = DriveMerge.plans(emma + [piece("Dune", author: "Frank Herbert", parts: ["a.mp3"], folder: "x")]) { _ in asked += 1; return true }
    check("a card with a title of its own is never looked at on disk", asked == 2, "\(asked)")

    section("Drive source: where the files are")
    check("the folder is the folder", DriveBooks.commonFolder(of: ["Dune", "Dune"]) == "Dune")
    check("sibling disc folders give their parent", DriveBooks.commonFolder(of: ["Dune/CD 1", "Dune/CD 2"]) == "Dune")
    check("different books share no folder", DriveBooks.commonFolder(of: ["Dune", "Emma"]).isEmpty)
    check("the top of the Drive is empty", DriveBooks.commonFolder(of: ["", ""]).isEmpty && DriveBooks.commonFolder(of: []).isEmpty)
    let planned = DriveBooks.plan([
        DriveBooks.Found(GoogleDrive.File(id: "a", name: "ch1.mp3", mimeType: "audio/mpeg"), folder: "Books/Dune"),
        DriveBooks.Found(GoogleDrive.File(id: "b", name: "ch2.mp3", mimeType: "audio/mpeg"), folder: "Books/Dune"),
    ], known: [])
    check("a planned audiobook knows its folder", planned.books.first?.source.folder == "Books/Dune",
          "\(planned.books.first?.source.folder ?? "nil")")
    // a catalogue from before the folder was kept still reads
    let old = Data("{\"parts\":[],\"guessedTitle\":\"X\",\"finished\":false}".utf8)
    check("a source saved without a folder reads as one with none",
          (try? JSONDecoder().decode(GoogleDrive.Source.self, from: old))?.folder == nil)
}
