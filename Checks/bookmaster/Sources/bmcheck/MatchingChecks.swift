import Foundation

/// "Is this the book?" — BookMatching.swift held to the cases BookMaster's tests/matching.test.ts sets for
/// shared/matching.ts. Most are real answers: what Hardcover, Open Library and Apple returned for books on a real
/// shelf, where the first hit that passed the old checks was a box set, a study guide, a graphic novel or a
/// translation.
private let german =
    "Als Violet Sorrengail in das Basgiath War College eintritt, ist sie nicht auf das vorbereitet, " +
    "was sie dort erwartet. Die Drachenreiter sind die Elite und sie wird von allen unterschätzt."
private let spanish =
    "Violet Sorrengail creía que se uniría al Cuerpo de Escribas para vivir una vida tranquila, " +
    "pero por orden de su madre debe unirse a los jinetes de dragones que son la élite."
private let french =
    "Violet Sorrengail pensait qu'elle rejoindrait le quadrant des scribes et vivrait une vie " +
    "tranquille dans les livres, mais sa mère est la générale et elle doit devenir cavalière."
private let english =
    "Twenty-year-old Violet Sorrengail was supposed to enter the Scribe Quadrant, living a quiet " +
    "life among books and history. Now, the commanding general—also known as her tough-as-talons " +
    "mother—has ordered Violet to join the hundreds of candidates striving to become the elite of Navarre."

private func candidate(_ title: String, _ authors: String, source: String = "Hardcover", summary: String = "",
                       cover: String? = nil, index: Double? = nil) -> MetadataCandidate {
    MetadataCandidate(title: title, authors: authors, year: "", summary: summary,
                      coverURLs: cover.flatMap { URL(string: $0) }.map { [$0] } ?? [], source: source,
                      seriesIndex: index)
}

private func hit(_ key: String, _ title: String, _ author: String, summary: String? = nil,
                 cover: String? = nil) -> CatalogueHit {
    CatalogueHit(key: key, source: key.hasPrefix("hc:") ? "Hardcover" : "Open Library",
                 openLibraryId: key.hasPrefix("ol:") ? String(key.dropFirst(3)) : "",
                 title: title, author: author, coverUrl: cover, summary: summary,
                 genres: [], publishedYear: nil, isbn: nil, totalPages: nil)
}

@MainActor
func runMatchingChecks() {
    section("Titles: a subtitle starts where subtitles start")
    check("after a colon", BookMatch.titlesMatch("Dune", "Dune: Book One"))
    check("a long subtitle", BookMatch.titlesMatch("Atomic Habits", "Atomic habits: An Easy & Proven Way"))
    check("after ', or'", BookMatch.titlesMatch("Babel", "Babel, or The Necessity of Violence"))
    check("the alternative dropped", BookMatch.titlesMatch("The Hobbit, or There and Back Again", "The Hobbit"))
    check("a short title with a subtitle", BookMatch.titlesMatch("It", "It: A Novel"))
    check("a box set run on is refused", !BookMatch.titlesMatch("The Shining", "The Shining Collection: 2 Books Set"))
    check("an omnibus run on is refused", !BookMatch.titlesMatch("The Hobbit", "The Hobbit & The Lord of the Rings"))
    check("a two-in-one is refused", !BookMatch.titlesMatch("The Silent Patient", "The Silent Patient / The Maidens"))
    check("a colouring book run on is refused",
          !BookMatch.titlesMatch("A Court of Thorns and Roses", "A Court of Thorns and Roses Coloring Book"))
    check("an edition describing itself", BookMatch.titlesMatch("Dune", "Dune Deluxe Edition"))
    check("'A Novel' run on", BookMatch.titlesMatch("Circe", "Circe A Novel"))
    check("an anniversary edition", BookMatch.titlesMatch("The Hobbit", "The Hobbit 75th Anniversary Edition"))
    check("'&' reads as 'and'", BookMatch.titlesMatch("Pride and Prejudice", "Pride & Prejudice"))
    check("a shared series head is not a match", !BookMatch.titlesMatch("Star Wars: Thrawn", "Star Wars: Heir to the Empire"))
    check("main title under a note and a subtitle", BookMatch.mainTitle("Dune: Book One (Dune, #1)") == "Dune")
    check("main title before a dash", BookMatch.mainTitle("Chapterhouse – Dune") == "Chapterhouse")

    section("Volumes: the catalogue's position, and a title of its own")
    check("Hardcover's position agrees",
          BookMatch.volumesAgree("Cursed Fates (Zodiac Academy, #5)", "Cursed Fates", position: 5))
    check("half of the dramatised audiobook is refused",
          !BookMatch.volumesAgree("Cursed Fates (Zodiac Academy, #5)", "Cursed Fates (Dramatized Adaptation), Part 1 of 2",
                                  position: 5.1))
    check("a number only in the series note: the title decides",
          BookMatch.volumesAgree("Cursed Fates (Zodiac Academy, #5)", "Cursed Fates"))
    check("another series' position does not outvote a title of its own",
          BookMatch.volumesAgree("Guards! Guards! (Discworld, #8)", "Guards! Guards!", position: 1))
    check("a series record is still refused for a later volume",
          !BookMatch.volumesAgree("Tales from the Gas Station: Volume Four", "Tales from the Gas Station"))
    check("…when the title is the series' own name",
          !BookMatch.volumesAgree("Tales from the Gas Station (Tales from the Gas Station, #4)", "Tales from the Gas Station"))
    check("…and when its position says another volume",
          !BookMatch.volumesAgree("Tales from the Gas Station: Volume Four", "Tales from the Gas Station", position: 2))

    section("Offshoots: made from the book, not the book")
    check("SparkNotes crediting the author",
          BookMatch.isOffshoot("Harry Potter and the Sorcerer's Stone", author: "J.K. Rowling",
                               "Harry Potter and the Sorcerer's Stone: Spark Notes"))
    check("a summary", BookMatch.isOffshoot("Verity", author: "Colleen Hoover", "Verity: Summary"))
    check("a graphic novel", BookMatch.isOffshoot("Dune", author: "Frank Herbert", "Dune: The Graphic Novel, Book 1"))
    check("a notebook", BookMatch.isOffshoot("Circe", author: "Madeline Miller", "Circe: Madeline Miller Notebook"))
    check("a companion", BookMatch.isOffshoot("Dune", author: "Frank Herbert", "Dune: Companion"))
    check("part 1 of 2", BookMatch.isOffshoot("Cursed Fates (Zodiac Academy, #5)", author: "Caroline Peckham",
                                              "Cursed Fates (Dramatized Adaptation), Part 1 of 2"))
    check("[1/2]", BookMatch.isOffshoot("It", author: "Stephen King", "It [1/2]"))
    check("two bound as one", BookMatch.isOffshoot("The Silent Patient", author: "Alex Michaelides",
                                                   "The Silent Patient / The Maidens"))
    check("books 1 - 6", BookMatch.isOffshoot("Dune", author: "Frank Herbert",
                                              "Frank Herbert's Dune Saga Collection: Books 1 - 6"))
    check("the author named in the third person",
          BookMatch.isOffshoot("The Girl with the Dragon Tattoo", author: "Stieg Larsson",
                               "Stieg Larsson's The Girl with the Dragon Tattoo: A Graphic Novel"))
    check("'by' the author in the title",
          BookMatch.isOffshoot("The Hobbit", author: "J.R.R. Tolkien", "The Hobbit by J.R.R. Tolkien: A Story Grid Analysis"))
    check("the book's own word is not held against it",
          !BookMatch.isOffshoot("The Notebook", author: "Nicholas Sparks", "The Notebook"))
    check("an ordinary subtitle",
          !BookMatch.isOffshoot("Atomic Habits", author: "James Clear", "Atomic habits: An Easy & Proven Way to Build Good Habits"))
    check("a series note", !BookMatch.isOffshoot("Fourth Wing (The Empyrean, #1)", author: "Rebecca Yarros", "Fourth Wing"))
    check("a 'Book 1' note", !BookMatch.isOffshoot("The Way of Kings", author: "Brandon Sanderson", "The Way of Kings (Book 1)"))
    check("a box set asked for", !BookMatch.isOffshoot("Harry Potter Box Set", author: "J.K. Rowling",
                                                       "Harry Potter Box Set: Books 1-7"))
    check("a surname-first author is read whole",
          BookMatch.isOffshoot("The Girl with the Dragon Tattoo", author: "Larsson, Stieg",
                               "Stieg Larsson's The Girl with the Dragon Tattoo"))

    section("Translations")
    check("a German blurb", BookMatch.looksForeign(german))
    check("a Spanish blurb", BookMatch.looksForeign(spanish))
    check("a French blurb", BookMatch.looksForeign(french))
    check("Cyrillic", BookMatch.looksForeign("Гарри Поттер живёт в чулане под лестницей у своих родственников."))
    check("Japanese", BookMatch.looksForeign("ハリー・ポッターと賢者の石は、イギリスの作家の小説です。"))
    check("English is English", !BookMatch.looksForeign(english))
    check("place names are not a language",
          !BookMatch.looksForeign("A Las Vegas showgirl and a detective named Rosa de la Cruz chase a killer across the desert, " +
                                  "from the casinos of the Strip to the border towns where nobody asks questions."))
    check("HTML is read through", !BookMatch.looksForeign("<p>The <b>sequel</b> to the bestselling Fourth Wing.</p>"))
    check("too short to tell", !BookMatch.looksForeign("Una novela") && !BookMatch.looksForeign(nil))
    check("a language code", BookMatch.isForeign(title: "Fourth Wing", language: "de")
        && BookMatch.isForeign(title: "Fourth Wing", language: "spa"))
    check("English codes", !BookMatch.isForeign(title: "Fourth Wing", language: "en")
        && !BookMatch.isForeign(title: "Fourth Wing", language: "eng")
        && !BookMatch.isForeign(title: "Fourth Wing", language: "en-GB")
        && !BookMatch.isForeign(title: "Fourth Wing", language: "English"))
    check("'(Spanish Edition)'", BookMatch.isForeign(title: "It (Spanish Edition)"))
    check("'(Edición en español)'", BookMatch.isForeign(title: "Verity (Edición en español)"))
    check("'– Deutsche Ausgabe'", BookMatch.isForeign(title: "Onyx Storm – Deutsche Ausgabe"))
    check("by its blurb", BookMatch.isForeign(title: "Fourth Wing", description: german)
        && !BookMatch.isForeign(title: "Fourth Wing", description: english))

    section("Credits")
    check("a comma list is two people",
          BookMatch.people("Caroline Peckham, Susanne Valenti") == ["Caroline Peckham", "Susanne Valenti"])
    check("surname first is one person", BookMatch.people("Herbert, Frank") == ["Frank Herbert"])
    check("'&' and ';'", BookMatch.people("Peckham, Caroline & Valenti, Susanne; Jessica Almasy")
        == ["Caroline Peckham", "Susanne Valenti", "Jessica Almasy"])
    check("a co-author in a comma list agrees", BookMatch.creditsAgree("Susanne Valenti", "Caroline Peckham, Susanne Valenti"))
    check("surname first agrees", BookMatch.creditsAgree("Herbert, Frank", "Frank Herbert"))
    check("relatives stay apart", !BookMatch.creditsAgree("Frank Herbert", "Brian Herbert, Kevin J. Anderson"))

    section("sameBook: what Hardcover put first, refused")
    check("the book", BookMatch.sameBook(title: "Fourth Wing (The Empyrean, #1)", author: "Rebecca Yarros",
                                         foundTitle: "Fourth Wing", authors: ["Rebecca Yarros"]))
    check("co-authors and a position",
          BookMatch.sameBook(title: "Dark Fae (Ruthless Boys of the Zodiac, #1)", author: "Caroline Peckham",
                             foundTitle: "Dark Fae", authors: ["Caroline Peckham, Susanne Valenti"], position: 1))
    check("an omnibus", !BookMatch.sameBook(title: "The Hobbit", author: "J.R.R. Tolkien",
                                            foundTitle: "The Hobbit & The Lord of the Rings", authors: ["J.R.R. Tolkien"]))
    check("SparkNotes", !BookMatch.sameBook(title: "Harry Potter and the Sorcerer's Stone", author: "J.K. Rowling",
                                            foundTitle: "Harry Potter and the Sorcerer's Stone: Spark Notes",
                                            authors: ["SparkNotes, J.K. Rowling"]))
    check("a translation by its code", !BookMatch.sameBook(title: "Verity", author: "Colleen Hoover", foundTitle: "Verity",
                                                           authors: ["Colleen Hoover"], language: "de"))
    check("a translation by its blurb", !BookMatch.sameBook(title: "Fourth Wing", author: "Rebecca Yarros",
                                                            foundTitle: "Fourth Wing", authors: ["Rebecca Yarros"],
                                                            description: spanish))
    check("the phrasing that found it",
          BookMatch.sameBook(title: "Zodiac Academy 5 (Zodiac Academy, #5)", author: "Caroline Peckham",
                             foundTitle: "Zodiac Academy 5", authors: ["Caroline Peckham"], phrase: "Zodiac Academy 5"))

    section("Find Details: the book first, translations last, never merged")
    let arranged = MetadataLookup.arrange([
        candidate("God Emperor of Dune", "Frank Herbert"),
        candidate("Dune", "Frank Herbert", source: "Google Books", summary: german),
        candidate("Summary & Study Guide Dune by Frank Herbert", "BookRags"),
        candidate("Dune", "Frank Herbert", index: 1),
    ], title: "Dune", author: "Frank Herbert")
    check("the book leads, the translation trails",
          arranged.map(\.title) == ["Dune", "God Emperor of Dune", "Summary & Study Guide Dune by Frank Herbert", "Dune"]
              && arranged.last?.source == "Google Books", "\(arranged.map(\.title))")
    let merged = MetadataLookup.dedupe([
        candidate("Verity", "Colleen Hoover", cover: "https://assets.hardcover.app/v.jpg"),
        candidate("Verity", "Colleen Hoover", source: "Google Books", summary: german, cover: "https://books.google.com/de.jpg"),
    ])
    check("a translation is its own card", merged.count == 2 && merged[0].summary.isEmpty
        && merged[0].coverURLs.count == 1, "\(merged.map { ($0.source, $0.summary.prefix(10)) })")

    section("Find a Book: the shared check when merging, English first")
    check("a graphic novel is not the book", !CatalogueSearch.oneBook(hit("hc:1", "Dune", "Frank Herbert"),
                                                                     hit("ol:OL9W", "Dune: The Graphic Novel, Book 1", "Frank Herbert")))
    check("the same book is", CatalogueSearch.oneBook(hit("hc:1", "Dune", "Frank Herbert"), hit("ol:OL1W", "Dune", "Frank Herbert")))
    let led = CatalogueSearch.leadWithHardcover(
        [hit("hc:1", "Dune", "Frank Herbert")],
        CatalogueReply(books: [hit("ol:OL8W", "Dune (Spanish Edition)", "Frank Herbert", cover: "https://covers.openlibrary.org/b/id/8-L.jpg"),
                               hit("ol:OL7W", "Dune Messiah", "Frank Herbert")],
                       correctedTo: nil, failed: false, partial: false),
        query: "dune")
    check("a translation lends nothing and goes last",
          led.books.map(\.key) == ["hc:1", "ol:OL7W", "ol:OL8W"] && led.books[0].coverUrl == nil
              && led.books[0].openLibraryId.isEmpty, "\(led.books.map(\.key))")

    section("Open Library's ISBN: the English edition's, never the work's first")
    let englishEdition = BookRank.EditionHint(title: "There Is No Antimemetics Division", languages: ["eng"],
                                              isbns: ["8418037578", "9788418037573", "9780593983720"])
    check("the English edition's thirteen digits",
          BookRank.editionISBN(query: "antimemetics", edition: englishEdition) == "9780593983720")
    check("none for a translation",
          BookRank.editionISBN(query: "antimemetics",
                               edition: .init(title: "No hay división antimemética", languages: ["spa"],
                                              isbns: ["9788418037573"])) == nil)
    check("none without an edition", BookRank.editionISBN(query: "antimemetics", edition: nil) == nil)
    check("a searched-for ISBN stays", BookRank.editionISBN(query: "978-84-18037-57-3", edition: nil) == "9788418037573")
}
