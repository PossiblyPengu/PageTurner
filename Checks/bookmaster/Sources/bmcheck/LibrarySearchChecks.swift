import Foundation

/// The library's search inside its books (`LibrarySearch`): the snippet around a match, and the results kept.
func librarySearchChecks() {
    section("Library search: passages")

    check("a passage short enough is shown whole",
          LibrarySearch.before("one two") == "one two" && LibrarySearch.after("one two") == "one two")
    check("nothing before or after a match is nothing, not a mark",
          LibrarySearch.before("") == "" && LibrarySearch.after("") == ""
              && LibrarySearch.before("   \n ") == "" && LibrarySearch.after("\n") == "")
    check("the words before a match keep their end, the first one gone and a mark in its place",
          LibrarySearch.before("one two three four", limit: 10) == "…four",
          LibrarySearch.before("one two three four", limit: 10))
    check("…and a window with no space in it keeps what it has",
          LibrarySearch.before("onewordtwo", limit: 4) == "…dtwo", LibrarySearch.before("onewordtwo", limit: 4))
    check("the words after a match keep their start, cut at a word and marked",
          LibrarySearch.after("one two three four", limit: 10) == "one two…",
          LibrarySearch.after("one two three four", limit: 10))
    check("…and a window with no space in it runs straight on",
          LibrarySearch.after("onewordtwo", limit: 5) == "onewo…", LibrarySearch.after("onewordtwo", limit: 5))
    check("a paragraph's line breaks are one line in a snippet",
          LibrarySearch.before("one\n\n  two\tthree") == "one two three"
              && LibrarySearch.after("one\n\n  two\tthree") == "one two three")
    // a window of nothing, or less: the whole text rather than a crash on a negative one
    check("a window of nothing is the whole text",
          LibrarySearch.before("one two", limit: 0) == "one two" && LibrarySearch.after("one two", limit: 0) == "one two"
              && LibrarySearch.before("one two", limit: -4) == "one two")

    let a = UUID(), b = UUID()
    func hit(_ id: UUID, _ n: Int) -> LibrarySearch.Hit {
        LibrarySearch.Hit(bookID: id, title: "Book", locatorJSON: "\(n)", progression: 0)
    }
    check("at most three a book, in the order they came",
          LibrarySearch.keeping([hit(a, 1), hit(a, 2), hit(a, 3), hit(a, 4), hit(b, 5), hit(b, 6)])
              .map(\.locatorJSON) == ["1", "2", "3", "5", "6"])
    check("a cap of a book's own, and of none",
          LibrarySearch.keeping([hit(a, 1), hit(a, 2)], perBook: 1).map(\.locatorJSON) == ["1"]
              && LibrarySearch.keeping([hit(a, 1), hit(b, 2)], perBook: 0).isEmpty)
    check("the list is cut at the total",
          LibrarySearch.keeping([hit(a, 1), hit(b, 2), hit(a, 3)], total: 2).map(\.locatorJSON) == ["1", "2"]
              && LibrarySearch.keeping([hit(a, 1)], total: 0).isEmpty)
    check("nothing found, nothing kept", LibrarySearch.keeping([]).isEmpty)

    section("Library search: what is looked through")
    check("two letters or more is a search through the books",
          LibrarySearch.looksThrough("ab") && LibrarySearch.looksThrough("dune"))
    check("spaces either side do not count", LibrarySearch.looksThrough("  in  ") && !LibrarySearch.looksThrough("  a  "))
    check("one letter, or none, is no passage search",
          !LibrarySearch.looksThrough("a") && !LibrarySearch.looksThrough("") && !LibrarySearch.looksThrough("   "))

    section("Library search: highlights and notes")
    func book(_ title: String, _ highlights: [Highlight]) -> Book {
        var b = Book(id: UUID(), title: title, author: "A", fileName: "x.epub", fileNames: ["x.epub"], addedAt: Date())
        b.highlights = highlights
        return b
    }
    func mark(_ text: String, _ note: String? = nil, at: Double = 0) -> Highlight {
        Highlight(locatorJSON: "{}", text: text, createdAt: Date(timeIntervalSince1970: 1_700_000_000 + at),
                  color: nil, note: note, chapter: nil, progression: 0.1)
    }
    let dune = book("Dune", [
        mark("Fear is the mind-killer", "Remember this line", at: 10),
        mark("A beginning is the time for taking care", nil, at: 30),
    ])
    let piranesi = book("Piranesi", [mark("The Beauty of the House is immeasurable", "fear", at: 20)])
    let shelf = [dune, piranesi]

    check("a highlight is found by its words",
          LibrarySearch.found(in: shelf, query: "mind").map(\.highlight.text) == ["Fear is the mind-killer"])
    check("…and by its note's words too",
          LibrarySearch.found(in: shelf, query: "remember").map(\.highlight.text) == ["Fear is the mind-killer"])
    check("the book is named with it", LibrarySearch.found(in: shelf, query: "house").first?.title == "Piranesi")
    check("newest first",
          LibrarySearch.found(in: shelf, query: "is").map(\.highlight.text)
              == ["A beginning is the time for taking care", "The Beauty of the House is immeasurable",
                  "Fear is the mind-killer"],
          "\(LibrarySearch.found(in: shelf, query: "is").map(\.highlight.text))")
    check("every word of the query is in its words or its note, wherever it is",
          LibrarySearch.found(in: shelf, query: "  mind   FEAR  ").map(\.highlight.text) == ["Fear is the mind-killer"]
              && LibrarySearch.found(in: shelf, query: "house mind").isEmpty,
          "\(LibrarySearch.found(in: shelf, query: "house mind").map(\.highlight.text))")
    check("a query shorter than two letters finds nothing",
          LibrarySearch.found(in: shelf, query: "f").isEmpty && LibrarySearch.found(in: shelf, query: "").isEmpty
              && LibrarySearch.found(in: shelf, query: "   ").isEmpty)

    let many = book("Many", (0..<12).map { mark("match \($0)", nil, at: Double($0)) })
    let manyFound = LibrarySearch.found(in: [many], query: "match")
    check("at most ten are listed, newest first",
          manyFound.count == 10 && manyFound.first?.highlight.text == "match 11"
              && manyFound.last?.highlight.text == "match 2",
          "\(manyFound.count) \(manyFound.first?.highlight.text ?? "")")
    check("a limit of none lists none",
          LibrarySearch.found(in: shelf, query: "mind", limit: 0).isEmpty
              && LibrarySearch.found(in: shelf, query: "mind", limit: 1).count == 1)
}
