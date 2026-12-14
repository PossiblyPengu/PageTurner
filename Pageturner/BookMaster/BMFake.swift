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

    /// Streaks, three goals (one met) and the latest badges.
    static let overviewJSON = """
    {"stats":{"currentStreak":6,"longestStreak":21,"booksFinished":34,"minutesRead":5230,"quotesSaved":48},
     "goals":[{"id":"g1","type":"yearly_books","target":30,"year":2026,"current":22,"progress":0.7333},
              {"id":"g2","type":"yearly_pages","target":10000,"year":2026,"current":7420,"progress":0.742},
              {"id":"g3","type":"monthly_books","target":2,"year":2026,"month":12,"current":2,"progress":1}],
     "recentAchievements":[{"id":"a1","name":"Bookworm","icon":"🐛","earned_at":"2026-12-02 10:00:00"},
                           {"id":"a2","name":"Week Warrior","icon":"🔥","earned_at":"2026-11-28 21:15:00"}],
     "year":2026,"booksThisYear":22,"pagesThisYear":7420}
    """

    /// The stat block: counts, a level part way, a fortnight of sittings and two books on the go.
    static let statsJSON = """
    {"totalBooksAdded":61,"booksFinished":34,"totalPages":11890,"currentStreak":6,"longestStreak":21,"genresRead":14,
     "sessionsLogged":212,"quotesSaved":48,"minutesRead":5230,"booksReread":2,"nudgesSent":5,"commentsPosted":17,
     "xp":2450,"level":8,"xpForNext":2828,"xpProgress":0.62,
     "recentActivity":[{"session_date":"2026-12-01","pages":34,"sessions":1},{"session_date":"2026-12-03","pages":51,"sessions":2},
                       {"session_date":"2026-12-04","pages":12,"sessions":1},{"session_date":"2026-12-07","pages":80,"sessions":3},
                       {"session_date":"2026-12-08","pages":22,"sessions":1},{"session_date":"2026-12-10","pages":45,"sessions":2},
                       {"session_date":"2026-12-11","pages":30,"sessions":1}],
     "currentlyReading":[{"id":"u1","title":"Moby-Dick","author":"Herman Melville","current_page":110,"total_pages":610,"status":"reading"},
                         {"id":"u4","title":"Hyperion","author":"Dan Simmons","percent":64,"status":"reading"}]}
    """

    /// The badge wall, in BookMaster's categories: some earned, some on their way, one not begun (it shows its XP).
    static let badgesJSON = """
    {"achievements":[
      {"id":"a1","name":"Bookworm","description":"Finish 25 books","icon":"🐛","category":"books","xp_reward":200,"earned":true,"earned_at":"2026-12-02 10:00:00","progress":1},
      {"id":"a2","name":"Week Warrior","description":"Read seven days in a row","icon":"🔥","category":"streak","xp_reward":100,"earned":true,"earned_at":"2026-11-28 21:15:00","progress":1},
      {"id":"a3","name":"Bibliophile","description":"Finish 50 books","icon":"📚","category":"books","xp_reward":400,"earned":false,"earned_at":null,"progress":0.68},
      {"id":"a4","name":"Month of Pages","description":"Read thirty days in a row","icon":"🗓️","category":"streak","xp_reward":300,"earned":false,"earned_at":null,"progress":0.2},
      {"id":"a5","name":"First Chapter","description":"Finish your first book","icon":"📖","category":"books","xp_reward":50,"earned":true,"earned_at":"2026-01-09 19:40:00","progress":1},
      {"id":"a6","name":"Ten Thousand","description":"Read 10,000 pages","icon":"📜","category":"pages","xp_reward":250,"earned":true,"earned_at":"2026-10-14 22:05:00","progress":1},
      {"id":"a7","name":"Page Mountain","description":"Read 25,000 pages","icon":"⛰️","category":"pages","xp_reward":500,"earned":false,"earned_at":null,"progress":0.48},
      {"id":"a8","name":"Night Owl","description":"Log a sitting after midnight","icon":"🦉","category":"habit","xp_reward":75,"earned":false,"earned_at":null,"progress":0},
      {"id":"a9","name":"Kindred Spirits","description":"Finish a book your reading partner suggested","icon":"🤝","category":"special","xp_reward":150,"earned":true,"earned_at":"2026-08-03 12:00:00","progress":1}]}
    """

    /// Sam's shelf and year.
    static let theirShelfJSON = """
    {"partner":{"id":"sam","name":"Sam","level":6,"xp":1300},"year":2026,"booksThisYear":17,"pagesThisYear":5100,
     "stats":{"currentStreak":3,"longestStreak":12,"booksFinished":40},
     "books":[{"id":"p1","book_id":"cb1","title":"Dune","author":"Frank Herbert","status":"reading","percent":41,"isbn":"9780441172719"},
              {"id":"p2","book_id":"cb2","title":"Station Eleven","author":"Emily St. John Mandel","status":"read","rating":5,"finish_date":"2026-11-20","isbn":"9780385353304"},
              {"id":"p3","book_id":"b5","title":"Emma","author":"Jane Austen","status":"read","rating":4,"finish_date":"2026-09-02"},
              {"id":"p4","book_id":"cb4","title":"The Overstory","author":"Richard Powers","status":"want_to_read","isbn":"9780393635522"}]}
    """

    static let wrappedJSON = """
    {"year":2026,"booksRead":22,"pagesRead":7420,"sessionsCount":188,"topGenre":"Science fiction",
     "longestBook":{"title":"Moby-Dick","author":"Herman Melville","total_pages":610},
     "fastestBook":{"title":"Piranesi","author":"Susanna Clarke","days":3},
     "longestSession":{"duration_minutes":142,"title":"Hyperion"},
     "firstBook":{"title":"Emma","start_date":"2026-01-02"},"lastBook":{"title":"The Dispossessed","finish_date":"2026-12-09"},
     "monthlyActivity":[{"month":"01","sessions":14,"pages":520},{"month":"02","sessions":11,"pages":410},{"month":"03","sessions":19,"pages":700},
                        {"month":"04","sessions":9,"pages":300},{"month":"05","sessions":16,"pages":640},{"month":"06","sessions":21,"pages":810},
                        {"month":"07","sessions":25,"pages":990},{"month":"08","sessions":18,"pages":700},{"month":"09","sessions":12,"pages":450},
                        {"month":"10","sessions":15,"pages":600},{"month":"11","sessions":17,"pages":680},{"month":"12","sessions":11,"pages":620}],
     "bestDay":"Sunday"}
    """

    static let picksJSON = """
    {"authors":["Ursula K. Le Guin","Dan Simmons"],"subjects":["Space opera","Utopias"],"partner":{"name":"Sam"},
     "partnerPicks":[{"open_library_id":"","title":"Station Eleven","author":"Emily St. John Mandel","isbn":"9780385353304","rating":5},
                     {"open_library_id":"OL17351W","title":"The Overstory","author":"Richard Powers","isbn":"9780393635522","rating":4}]}
    """

    static let seriesJSON = """
    {"series":[{"id":"s1","name":"Hyperion Cantos","author":"Dan Simmons","total_books":4,"total_in_series":4,"books_read":1,"books_owned":2},
               {"id":"s2","name":"Hainish Cycle","author":"Ursula K. Le Guin","total_books":null,"total_in_series":3,"books_read":0,"books_owned":2}]}
    """

    static let seriesDetailJSON = """
    {"series":{"id":"s1","name":"Hyperion Cantos","author":"Dan Simmons","total_books":4},
     "books":[{"id":"b4","title":"Hyperion","author":"Dan Simmons","position":1,"status":"read","user_book_id":"u4","rating":5,"isbn":"9780553283686"},
              {"id":"b7","title":"The Fall of Hyperion","author":"Dan Simmons","position":2,"status":"reading","user_book_id":"u7","isbn":"9780553288209"},
              {"id":"b8","title":"Endymion","author":"Dan Simmons","position":3,"status":null,"user_book_id":null,"isbn":"9780553572940"},
              {"id":"b9","title":"The Rise of Endymion","author":"Dan Simmons","position":4,"status":null,"user_book_id":null}]}
    """

    static let keptJSON = """
    {"quotes":[{"id":"q1","userBookId":"u1","content":"Call me Ishmael.","type":"quote","pageNumber":1,"created_at":"2026-12-01 20:00:00","title":"Moby-Dick","author":"Herman Melville"},
               {"id":"q2","userBookId":"u4","content":"The Shrike again — who built it?","type":"note","created_at":"2026-11-20 21:30:00","title":"Hyperion","author":"Dan Simmons"}]}
    """

    /// What a made-up link answers for a route the native pages read; nil for one it has no answer for.
    static func answer(_ path: String, query: [String: String], shelf: [BMShelfRow], together: BMTogether?) -> String? {
        switch path {
        case "overview": return overviewJSON
        case "stats": return statsJSON
        case "achievements": return badgesJSON
        case "partner-shelf": return theirShelfJSON
        case "wrapped": return wrappedJSON
        case "recommendations": return picksJSON
        case "series": return seriesJSON
        case "series-detail": return query["id"] == "s1" ? seriesDetailJSON : nil
        case "quotes": return keptJSON
        case "export": return query["format"] == "csv" ? "Title,Author\nMoby-Dick,Herman Melville\n" : #"{"library":[]}"#
        case "book": return book(query: query, shelf: shelf)
        default: return nil
        }
    }

    /// A book's page, made from the shelf row it is (or a catalogue entry the other reader has): its sittings, a quote,
    /// and the notes thread.
    static func book(query: [String: String], shelf: [BMShelfRow]) -> String? {
        let none: [Any] = []
        var page: [String: Any] = ["you": "debug", "sessions": none, "quotes": none, "comments": none]
        let row: BMShelfRow?
        if let pin = query["ub"] {
            guard let hit = shelf.first(where: { $0.userBookId == pin }) else { return nil }
            row = hit
        } else if let id = query["book"] {
            row = shelf.first { $0.bookId == id }
            if row == nil {
                guard let shelved = (try? JSONSerialization.jsonObject(with: Data(theirShelfJSON.utf8)) as? [String: Any])?["books"]
                        as? [[String: Any]],
                      let hit = shelved.first(where: { $0["book_id"] as? String == id }) else { return nil }
                let catalogue: [String: Any] = [
                    "id": id, "title": hit["title"] ?? "", "author": hit["author"] ?? NSNull(),
                    "isbn": hit["isbn"] ?? NSNull(), "genres": "[\"Fiction\"]", "description": "A book on Sam's shelf.",
                ]
                let theirs: [String: Any] = [
                    "name": "Sam", "status": hit["status"] ?? "read", "rating": hit["rating"] ?? NSNull(),
                    "percent": hit["percent"] ?? NSNull(),
                ]
                page["catalogue"] = catalogue
                page["theirs"] = theirs
            }
        } else {
            return nil
        }
        if let row, let data = try? JSONEncoder().encode(row), let json = try? JSONSerialization.jsonObject(with: data) {
            page["book"] = json
            let catalogue: [String: Any] = [
                "id": row.bookId, "title": row.title, "author": (row.author as Any?) ?? NSNull(),
                "total_pages": row.totalPages ?? 420, "published_year": row.publishedYear ?? 1851,
                "isbn": (row.isbn as Any?) ?? NSNull(), "genres": "[\"Fiction\",\"Adventure\"]",
                "description": row.description ?? "The book as BookMaster knows it.",
            ]
            page["catalogue"] = catalogue
            if row.title == "Moby-Dick" {
                let sittings: [[String: Any]] = [
                    ["id": "rs1", "session_date": "2026-12-10", "pages_start": 80, "pages_end": 110, "duration_minutes": 42],
                    ["id": "rs2", "session_date": "2026-12-08", "pages_start": 52, "pages_end": 80, "duration_minutes": 35],
                ]
                let kept: [[String: Any]] = [
                    ["id": "q1", "content": "Call me Ishmael.", "type": "quote", "page_number": 1,
                     "created_at": "2026-12-01 20:00:00"],
                ]
                let theirs: [String: Any] = [
                    "name": "Sam", "status": "read", "rating": 5, "percent": 100, "finish_date": "2026-10-01",
                ]
                page["sessions"] = sittings
                page["quotes"] = kept
                page["theirs"] = theirs
                if let thread = (try? JSONSerialization.jsonObject(with: Data(threadJSON.utf8)) as? [String: Any])?["comments"] {
                    page["comments"] = thread
                }
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: page) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static var shelf: [BMShelfRow] { decode(shelfJSON) ?? [] }
    static var together: BMTogether? { decode(togetherJSON) }
    static var thread: BMThread? { decode(threadJSON) }

    static func decode<T: Decodable>(_ json: String) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}
#endif
