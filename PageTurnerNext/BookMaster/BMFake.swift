import Foundation

#if DEBUG
/// The made-up BookMaster account the simulator run links as (`-PTDebugLinked 1`): a shelf, a partner and a book's
/// notes, written as the bridge answers them.
///
/// It is JSON, not structs, on purpose — the shapes the client decodes are what has to be right, and CI's Linux
/// checks decode this too (`FakeChecks.swift`), which is the one place a fixture a real BookMaster would reject can
/// be caught. Debug builds only: none of it is in the IPA.
enum BMFake {
    /// A whole shelf: the book the seeded library has, what is up next, a finished one with stars, one set aside.
    static let shelfJSON = """
    [{"userBookId":"u1","bookId":"b1","title":"Moby-Dick","author":"Herman Melville","status":"reading","percent":18},
     {"userBookId":"u2","bookId":"b2","title":"Piranesi","author":"Susanna Clarke","status":"want_to_read","upNext":1,"isbn":"9781635575637"},
     {"userBookId":"u3","bookId":"b3","title":"The Dispossessed","author":"Ursula K. Le Guin","status":"want_to_read","upNext":2},
     {"userBookId":"u4","bookId":"b4","title":"Hyperion","author":"Dan Simmons","status":"reading","percent":64,"format":"paper"},
     {"userBookId":"u5","bookId":"b5","title":"Emma","author":"Jane Austen","status":"read","rating":4},
     {"userBookId":"u6","bookId":"b6","title":"Walden","author":"Henry David Thoreau","status":"abandoned"},
     {"userBookId":"u11","bookId":"b11","title":"The Left Hand of Darkness","author":"Ursula K. Le Guin","status":"want_to_read","isbn":"9780441478125"},
     {"userBookId":"u12","bookId":"b12","title":"Neuromancer","author":"William Gibson","status":"want_to_read","isbn":"9780441569595"},
     {"userBookId":"u13","bookId":"b13","title":"Foundation","author":"Isaac Asimov","status":"want_to_read","isbn":"9780553293357"},
     {"userBookId":"u14","bookId":"b14","title":"The Name of the Wind","author":"Patrick Rothfuss","status":"want_to_read","isbn":"9780756404741"}]
    """

    /// The other reader, with one suggestion waiting on the reader, one of theirs still out, and notices from the
    /// rest of the suite.
    static let togetherJSON = """
    {"partner":{"name":"Sam","online":true,"reading":{"title":"Dune","author":"Frank Herbert","percent":41}},
     "nudges":[{"id":"n1","note":"You would love this one","fromName":"Sam","title":"Piranesi","author":"Susanna Clarke"}],
     "sent":[{"id":"s1","status":"pending","note":"Your turn","title":"Emma","toName":"Sam"}],
     "notices":[{"id":"bookmaster:chat:3","app":"bookmaster","text":"Sam: how is it?","path":"/chat"},
                {"id":"quest-log:1","app":"quest-log","text":"Something new for you","path":"/quest-log"},
                {"id":"kindred:ask:a1","app":"kindred","text":"Sam asked you a question","path":"/ask"}]}
    """

    /// A book's notes: one note read past, one sealed (left further on, so BookMaster sends it without its words),
    /// and one of the reader's own.
    static let threadJSON = """
    {"you":"debug","comments":[
      {"id":"c1","content":"The whale is a machine, I think.","display_name":"Sam","user_id":"sam","at_percent":12,"ahead":false},
      {"id":"c2","display_name":"Sam","user_id":"sam","at_percent":47,"ahead":true},
      {"id":"c3","content":"Chapter one already has the sermon.","display_name":"Debug Reader","user_id":"debug","at_percent":18,"ahead":false}]}
    """

    static var shelf: [BMShelfRow] { decode(shelfJSON) ?? [] }
    static var together: BMTogether? { decode(togetherJSON) }
    static var thread: BMThread? { decode(threadJSON) }

    static func decode<T: Decodable>(_ json: String) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}
#endif
