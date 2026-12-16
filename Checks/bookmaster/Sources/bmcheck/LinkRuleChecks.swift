import Foundation

/// What a link is (`LinkRule`): the kind its address names, the name its file lands under, how far a download has
/// got, what a refusal says, and the address a typed link becomes — all of it before a network is asked.
func linkRuleChecks() {
    section("What a link is")
    func url(_ text: String) -> URL { URL(string: text)! }

    check("an EPUB is a book", LinkRule.kind(of: url("https://example.org/Dune.epub")) == .book("epub"))
    check("a PDF too", LinkRule.kind(of: url("https://example.org/books/whale.pdf")) == .book("pdf"))
    check("a zip of books, and an audiobook's own file",
          LinkRule.kind(of: url("https://example.org/a.zip")) == .book("zip")
              && LinkRule.kind(of: url("https://example.org/dune.m4b")) == .book("m4b")
              && LinkRule.kind(of: url("https://example.org/notes.flac")) == .book("flac"))
    check("the address's case is not the file's", LinkRule.kind(of: url("https://example.org/Dune.EPUB")) == .book("epub"))
    check("an .opds address is a catalogue, not a book — the path or the file name",
          LinkRule.kind(of: url("https://example.org/opds")) == .catalogue
              && LinkRule.kind(of: url("http://192.168.1.20:8080/opds")) == .catalogue
              && LinkRule.kind(of: url("https://example.org/catalog.opds")) == .catalogue)
    check("a page ending in a slash is not a file",
          LinkRule.kind(of: url("https://example.org/books/")) == nil
              && LinkRule.kind(of: url("https://example.org/Dune.epub/")) == nil
              && LinkRule.kind(of: url("https://example.org/Dune.epub/?x=1")) == nil)
    check("a kind the importer does not read is no file",
          LinkRule.kind(of: url("https://example.org/book.mobi")) == nil
              && LinkRule.kind(of: url("https://example.org/cover.jpg")) == nil)
    check("only http and https are links: a file, a mail address and the app's own scheme are not",
          LinkRule.kind(of: url("file:///tmp/Dune.epub")) == nil
              && LinkRule.kind(of: url("mailto:reader@example.org")) == nil
              && LinkRule.kind(of: url("pageturner://open?book=x")) == nil)

    section("The name a file lands under")
    check("the address's own name", LinkRule.name(of: url("https://example.org/books/Dune.epub")) == "Dune.epub")
    check("percent escapes are undone",
          LinkRule.name(of: url("https://example.org/The%20Left%20Hand.epub")) == "The Left Hand.epub",
          LinkRule.name(of: url("https://example.org/The%20Left%20Hand.epub")) ?? "none")
    check("the characters a file system refuses are turned into spaces",
          LinkRule.name(of: url("https://example.org/A%3AB.epub")) == "A B.epub",
          LinkRule.name(of: url("https://example.org/A%3AB.epub")) ?? "none")
    check("a link that names no file has no name", LinkRule.name(of: url("https://example.org/books/")) == nil)

    section("How far a download has got")
    check("half is half", LinkRule.fraction(received: 5, total: 10) == 0.5)
    check("a server that said nothing has no fraction", LinkRule.fraction(received: 5, total: nil) == nil)
    check("a size of nothing is no fraction",
          LinkRule.fraction(received: 5, total: 0) == nil && LinkRule.fraction(received: 0, total: -1) == nil)
    check("what came past the size is the end, not more", LinkRule.fraction(received: 12, total: 10) == 1)

    section("What a refusal says")
    check("401 wants a sign-in", LinkRule.failure(for: 401) == "The server wants a username and password.")
    check("404 has no such file", LinkRule.failure(for: 404) == "The server has no such file.")
    check("another code says which", LinkRule.failure(for: 418) == "The server answered 418.")
    check("a server that broke says so", LinkRule.failure(for: 503) == "The server could not give the file (it answered 503).")

    section("A web page that answered instead of the book")
    check("a sign-in page answering an .epub link is refused",
          LinkRule.refusesWebPage(contentType: "text/html; charset=utf-8", name: "Dune.epub"))
    check("an .html or .htm link is the book, sent as text/html, and is taken",
          !LinkRule.refusesWebPage(contentType: "text/html", name: "2701-h.htm")
              && !LinkRule.refusesWebPage(contentType: "TEXT/HTML", name: "moby.HTML"))
    check("a file that is not HTML is never refused for it",
          !LinkRule.refusesWebPage(contentType: "application/epub+zip", name: "Dune.epub")
              && !LinkRule.refusesWebPage(contentType: nil, name: "Dune.epub"))

    section("A typed link")
    check("a scheme-less address is https",
          LinkRule.url(from: "gutenberg.org/ebooks/2701.epub")?.absoluteString
              == "https://gutenberg.org/ebooks/2701.epub",
          LinkRule.url(from: "gutenberg.org/ebooks/2701.epub")?.absoluteString ?? "none")
    check("an address with its own scheme is left as it is",
          LinkRule.url(from: "http://192.168.1.20:8080/opds")?.absoluteString == "http://192.168.1.20:8080/opds")
    check("spaces at the edges are trimmed",
          LinkRule.url(from: "  https://example.org/Dune.epub ")?.host == "example.org")
    check("nothing typed is no address",
          LinkRule.url(from: "   ") == nil && LinkRule.url(from: "") == nil)
    check("a word is an address with no file on it",
          LinkRule.url(from: "Dune").flatMap(LinkRule.kind(of:)) == nil)
}
