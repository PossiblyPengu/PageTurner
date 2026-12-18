import Foundation

/// The BookMaster tab's native pages (`BMPage`), where an address leads (`BMRoute`), and the native pages' reading of
/// the bridge's answers (`BMNative.swift`).
func runBMWebNavChecks() {
    section("BookMaster tab: one menu of native pages")
    let paths = BMPage.allCases.map(\.path)
    check("every page once, each named", Set(paths).count == paths.count && BMPage.allCases.count == 8
          && BMPage.allCases.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty }, paths.joined(separator: " "))
    check("an address is on its page", BMPage.at(path: "/library") == .shelf && BMPage.at(path: "/progress/") == .progress
          && BMPage.at(path: "/dashboard") == .today && BMPage.at(path: "/search") == .find)
    check("…and on the page it lies under", BMPage.at(path: "/library/abc123") == .shelf
          && BMPage.at(path: "/together/suggestions") == .together)
    check("BookMaster's folded pages land where it sends them", BMPage.at(path: "/stats") == .progress
          && BMPage.at(path: "/goals") == .progress && BMPage.at(path: "/achievements/") == .progress
          && BMPage.at(path: "/discover") == .find)
    check("not on one whose name it only starts with", BMPage.at(path: "/librarything") == nil && BMPage.at(path: "/") == nil
          && BMPage.at(path: "/statsy") == nil)
    check("a trailing slash is no page of its own", BMWebNav.trimmed("/library/") == "/library"
          && BMWebNav.trimmed("/") == "/" && BMWebNav.trimmed("/library") == "/library")
    check("the reading year's chapters are numbered as a book's front matter",
          BMChapter.roman(1) == "I" && BMChapter.roman(4) == "IV" && BMChapter.roman(8) == "VIII"
          && BMChapter.roman(9) == "IX" && BMChapter.roman(14) == "XIV" && BMChapter.roman(0) == "0")
    check("every page is a chapter, in the tab's order",
          BMPage.allCases.map(BMChapter.number(of:)) == Array(1...8)
          && BMChapter.number(of: .today) == 1 && BMChapter.number(of: .profile) == 8)

    let host = "https://\(BMLinkURL.bookMasterHost)"
    func route(_ s: String) -> BMRoute { BMRoute.of(URL(string: s)!) }
    check("a notice for Together opens the Together page", route("\(host)/together?x=1") == .page(.together))
    check("a book in the library opens that row's page", route("\(host)/library/u42") == .book("u42")
          && route("\(host)/library/u42/") == .book("u42"))
    check("a series opens its page, the list the list", route("\(host)/series/s1") == .series("s1")
          && route("\(host)/series") == .page(.series))
    check("the chat, either address, is the chat", route("\(host)/chat") == .chat && route("\(host)/embed/chat") == .chat)
    check("the front door is Today, an old page its new home", route("\(host)/") == .page(.today)
          && route("\(host)/goals") == .page(.progress) && route("\(host)/wrapped?year=2025") == .page(.wrapped))
    let handoff = URL(string: "\(host)/link/kindred")!
    check("a hand-off, and anywhere else, stays BookMaster's own page", BMRoute.of(handoff) == .web(handoff)
          && route("https://example.com/library/u1") == .web(URL(string: "https://example.com/library/u1")!))
    let asked = BMWebNav.embedded(URL(string: "\(host)/series?sort=new")!)
    check("asked to be drawn alone, keeping what it asked", asked.absoluteString == "\(host)/series?sort=new&in=readileaf", asked.absoluteString)
    let already = URL(string: "\(host)/progress?in=readileaf")!
    check("…once", BMWebNav.embedded(already) == already)

    section("BookMaster tab: reading the bridge's answers")
    func decode<T: Decodable>(_ json: String, as: T.Type = T.self) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
    // D1's quirks: a figure as a string, a boolean as 0/1, a null, a key missing, a fraction where a count is
    let goal: BMGoal? = decode(#"{"id":"g","type":"yearly_pages","target":"10000","year":2026,"current":4210.0,"progress":null}"#)
    check("a goal reads a figure sent as text and works out a missing progress",
          goal?.target == 10000 && goal?.current == 4210 && abs((goal?.progress ?? 0) - 0.421) < 0.0001
          && goal?.figure == "4,210 of 10,000 pages" && goal?.title == "Pages in 2026", goal.map { "\($0)" } ?? "nil")
    let month: BMGoal? = decode(#"{"id":"m","type":"monthly_books","target":1,"month":3,"current":1}"#)
    check("a monthly goal is named by its month, and one book is one book",
          month?.title == "Books in March" && month?.figure == "1 of 1 book" && month?.met == true)
    let labelled: BMGoal? = decode(#"{"id":"l","type":"yearly_books","target":12,"label":"Classics","current":3}"#)
    check("a goal's own label wins", labelled?.title == "Classics")
    check("a goal with no id is no goal", (decode(#"{"type":"yearly_books","target":5}"#) as BMGoal?) == nil)
    let badge: BMBadge? = decode(#"{"id":"a","name":"Bookworm","icon":"🐛","earned":1,"earned_at":"2026-01-01","progress":"1"}"#)
    check("a badge reads 0/1 for earned", badge?.earned == true && badge?.progress == 1)
    let recent: BMBadge? = decode(#"{"id":"a","name":"Bookworm","icon":"🐛","earned_at":"2026-01-01"}"#)
    check("…and the overview's, which carry only their date, are earned", recent?.earned == true && recent?.progress == 1)
    let wall = [
        BMBadge(id: "x", name: "Odd One", icon: "?", category: "Seasonal_Event", earned: true, earnedAt: "2026-05-01"),
        BMBadge(id: "s1", name: "Week", icon: "🔥", category: "streak", earned: false, progress: 0.2),
        BMBadge(id: "s2", name: "Month", icon: "🗓", category: "streak", earned: false, progress: 0.7),
        BMBadge(id: "b1", name: "Old", icon: "📖", category: "books", earned: true, earnedAt: "2026-01-01"),
        BMBadge(id: "b2", name: "New", icon: "📚", category: "Books", earned: true, earnedAt: "2026-06-01"),
        BMBadge(id: "n", name: "Nameless", icon: "🏆", category: nil, earned: false),
    ]
    let all = BMBadgeWall.shelves(wall, show: .all)
    check("badge shelves go in BookMaster's order, a category it doesn't know after, then those with none",
          all.map(\.category) == ["books", "streak", "seasonal_event", "other"]
              && all.map(\.title) == ["Books", "Streaks", "Seasonal Event", "Other"], all.map(\.category).joined(separator: ","))
    check("…earned newest first, locked closest first",
          all[0].badges.map(\.id) == ["b2", "b1"] && all[1].badges.map(\.id) == ["s2", "s1"])
    let locked = BMBadgeWall.shelves(wall, show: .locked)
    check("showing the locked ones drops a shelf with none, and a shelf still counts its whole category",
          locked.map(\.category) == ["streak", "other"] && locked[0].total == 2 && locked[0].earned == 0
              && BMBadgeWall.shelves(wall, show: .earned).map(\.category) == ["books", "seasonal_event"])
    check("the filter's counts", BMBadgeWall.count(wall, .all) == 6 && BMBadgeWall.count(wall, .earned) == 3
              && BMBadgeWall.count(wall, .locked) == 3 && BMBadgeWall.shelves([], show: .all).isEmpty)
    check("a badge's percent", BMBadge(id: "p", name: "P", icon: "", progress: 0.676).percent == 68)
    let lossy: BMOverview? = decode(#"{"stats":{"currentStreak":"4"},"goals":[{"id":"g","target":3},{"target":5},7],"booksThisYear":9}"#)
    check("a list keeps what it can read and leaves out what it cannot",
          lossy?.goals.count == 1 && lossy?.stats.currentStreak == 4 && lossy?.booksThisYear == 9 && lossy?.pagesThisYear == 0)
    let empty: BMOverview? = decode("{}")
    check("an answer with nothing in it is an empty page, not a failure", empty != nil && empty?.goals.isEmpty == true)
    let catalogue: BMCatalogue? = decode(#"{"id":"b","title":"Dune","genres":"[\"Science fiction\",\"\"]","total_pages":412}"#)
    check("genres kept as text are read as a list", catalogue?.genres == ["Science fiction"] && catalogue?.totalPages == 412)
    let listed: BMCatalogue? = decode(#"{"id":"b","title":"Dune","genres":["Classic"]}"#)
    check("…and as a list too", listed?.genres == ["Classic"])
    check("a percent is the pages when the catalogue knows them, else what was pushed, else the audiobook's figure",
          BMPercent.through(currentPage: 110, totalPages: 610, percent: 99, audio: false) == 18
          && BMPercent.through(currentPage: 0, totalPages: nil, percent: 41, audio: false) == 41
          && BMPercent.through(currentPage: 0, totalPages: nil, percent: 0.41, audio: false) == 41
          && BMPercent.through(currentPage: 37, totalPages: nil, percent: nil, audio: true) == 37
          && BMPercent.through(currentPage: 12, totalPages: nil, percent: nil, audio: false) == nil
          && BMPercent.through(currentPage: 900, totalPages: 610, percent: nil, audio: false) == 100)
    check("a percent says nothing for nothing", BMPercent.label(nil) == nil && BMPercent.label(0) == nil
          && BMPercent.label(41.6) == "42%")
    check("dates read as days", BMNumber.day("2026-03-14 09:30:00") == "14 Mar 2026" && BMNumber.day("2026-03-14") == "14 Mar 2026"
          && BMNumber.day("soon") == "soon" && BMNumber.day(nil) == nil)
    check("months by name", BMNumber.month(1) == "January" && BMNumber.month(12) == "December" && BMNumber.month(13) == "13")
    check("a destination below a page is a value the tab's path can hold",
          Set<BMDestination>([.book(.pin("u1")), .book(.book("cb1")), .series("s1"), .inbox, .badges, .phoneStats, .kept]).count == 7
          && BMDestination.book(.pin("u1")) != .book(.book("u1")))
    let sitting: BMSitting? = decode(#"{"id":"s","session_date":"2026-12-10","pages_start":80,"pages_end":110,"duration_minutes":42}"#)
    check("a sitting says its pages and its minutes", sitting?.summary == "pp. 80–110 · 42 min")

    var stats = BMStats()
    stats.recentActivity = [BMActivityDay(date: "2026-12-10", pages: 30, sessions: 1),
                            BMActivityDay(date: "2026-12-12", pages: 12, sessions: 2)]
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let today = utc.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 12))!
    let fortnight = stats.days(14, endingOn: today, calendar: utc)
    check("the chart's days run to today, a day with nothing a zero",
          fortnight.count == 14 && fortnight.last?.date == "2026-12-12" && fortnight.last?.pages == 12
          && fortnight.first?.date == "2026-11-29" && fortnight[11].pages == 30 && fortnight[12].pages == 0,
          fortnight.map(\.date).joined(separator: ","))

    section("BookMaster tab: the shelf, Today and Up next")
    func row(_ id: String, _ title: String, _ author: String?, _ status: String, upNext: Int? = nil,
             rating: Int? = nil, updated: String? = nil) -> BMShelfRow {
        var r = BMShelfRow(userBookId: id, bookId: "b-\(id)", title: title, author: author, status: status)
        r.upNext = upNext
        r.rating = rating
        r.updatedAt = updated
        return r
    }
    let rows = [
        row("1", "Moby-Dick", "Herman Melville", "reading", updated: "2026-12-01 10:00:00"),
        row("2", "Piranesi", "Susanna Clarke", "want_to_read", upNext: 2, updated: "2026-12-05 10:00:00"),
        row("3", "Emma", "Jane Austen", "read", rating: 4, updated: "2026-11-01 10:00:00"),
        row("4", "Hyperion", "Dan Simmons", "reading", updated: "2026-12-09 10:00:00"),
        row("5", "Walden", "Henry David Thoreau", "dnf"),
        row("6", "The Dispossessed", "Ursula K. Le Guin", "want_to_read", upNext: 1),
    ]
    check("a filter keeps its own shelf", BMShelfView.rows(rows, filter: .reading, query: "", order: .title).map(\.title)
          == ["Hyperion", "Moby-Dick"])
    check("set aside is BookMaster's abandoned or dnf", BMShelfView.rows(rows, filter: .abandoned, query: "", order: .recent)
          .map(\.title) == ["Walden"])
    check("up next is in its own order", BMShelfView.rows(rows, filter: .upNext, query: "", order: .recent).map(\.title)
          == ["The Dispossessed", "Piranesi"])
    check("the search is word by word, title or author", BMShelfView.rows(rows, filter: .all, query: "le GUIN dis", order: .title)
          .map(\.title) == ["The Dispossessed"]
          && BMShelfView.rows(rows, filter: .all, query: "jane", order: .title).map(\.title) == ["Emma"])
    check("recently changed first, a row without a time last",
          BMShelfView.rows(rows, filter: .all, query: "", order: .recent).map(\.userBookId) == ["4", "2", "1", "3", "5", "6"])
    check("by author, by surname", BMShelfView.rows(rows, filter: .all, query: "", order: .author).map(\.title)
          == ["Emma", "Piranesi", "The Dispossessed", "Moby-Dick", "Hyperion", "Walden"])
    check("by rating, the stars first", BMShelfView.rows(rows, filter: .all, query: "", order: .rating).first?.title == "Emma")
    let counts = BMShelfView.counts(rows)
    check("each chip counts its shelf", counts[.all] == 6 && counts[.reading] == 2 && counts[.upNext] == 2
          && counts[.wantToRead] == 2 && counts[.read] == 1 && counts[.abandoned] == 1)
    check("Today leads with the book most recently moved", BMToday.onTheGo(rows).map(\.title) == ["Hyperion", "Moby-Dick"]
          && BMToday.upNext(rows).map(\.title) == ["The Dispossessed", "Piranesi"])
    check("a greeting for the hour", BMToday.greeting(hour: 7) == "Good morning" && BMToday.greeting(hour: 13) == "Good afternoon"
          && BMToday.greeting(hour: 22) == "Good evening" && BMToday.greeting(hour: 2) == "Good evening")
    check("up next moved, added, held to its limit",
          BMUpNext.moved(["a", "b", "c"], from: 0, to: 3) == ["b", "c", "a"]
          && BMUpNext.moved(["a", "b", "c"], from: 2, to: 0) == ["c", "a", "b"]
          && BMUpNext.moved(["a", "b"], from: 5, to: 0) == ["a", "b"]
          && BMUpNext.adding("a", to: ["a"]) == ["a"]
          && BMUpNext.adding("z", to: (1...20).map(String.init)).count == 20)

    // the shelf's books, worked out once: a pin first, then a title and author — and one book is one row's
    var pinned = Book(id: UUID(), title: "Whatever it is called here", author: "", fileName: "a.epub", fileNames: ["a.epub"], addedAt: Date())
    pinned.bookmasterId = "3"
    let loose = Book(id: UUID(), title: "Moby-Dick", author: "Herman Melville", fileName: "m.epub", fileNames: ["m.epub"], addedAt: Date())
    let stranger = Book(id: UUID(), title: "Moby-Dick", author: "Someone Else", fileName: "x.epub", fileNames: ["x.epub"], addedAt: Date())
    let found = BMShelfView.books(for: rows, in: [pinned, loose, stranger])
    check("a row's book is the pinned one, else the one whose title and author agree",
          found["3"]?.id == pinned.id && found["1"]?.id == loose.id && found.count == 2,
          found.keys.sorted().joined(separator: ","))
    check("…and nothing is matched for a library with none of the shelf", BMShelfView.books(for: rows, in: []).isEmpty)
}
