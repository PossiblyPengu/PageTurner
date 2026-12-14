import Foundation

/// The made-up BookMaster link the simulator run uses (`BMFake`, Debug builds only): its shelf, partner and a book's
/// notes, decoded here as the client decodes them — a fixture a real BookMaster would reject fails this instead.
func fakeBookMasterChecks() {
    #if DEBUG
    section("Made-up BookMaster link")

    let shelf = BMFake.shelf
    check("the fake shelf decodes, with the book the seeded library has",
          shelf.count == 10 && shelf.contains { $0.title == "Moby-Dick" && $0.status == "reading" },
          "\(shelf.count) rows")
    check("its up-next ladder is 1, 2, and a finished row has stars",
          shelf.first { $0.upNext == 1 }?.title == "Piranesi" && shelf.first { $0.upNext == 2 }?.title == "The Dispossessed"
              && shelf.first { $0.rating == 4 }?.title == "Emma")
    check("a row carries a position, a format and a shelf set aside",
          shelf.first { $0.percent == 64 }?.format == "paper" && shelf.first { $0.percent == 18 }?.title == "Moby-Dick"
              && shelf.first { $0.status == "abandoned" }?.title == "Walden")

    let together = BMFake.together
    check("the fake partner decodes, reading, with a suggestion waiting and one sent",
          together?.partner?.name == "Sam" && together?.partner?.online == true
              && together?.partner?.reading?.percent == 41 && together?.nudges.count == 1
              && together?.sent.count == 1 && together?.notices.count == 3,
          "\(together?.nudges.count ?? -1) nudges")

    let thread = BMFake.thread
    check("the fake thread decodes: one note read, one sealed ahead, the reader's own",
          thread?.you == "debug" && thread?.comments.count == 3
              && thread?.comments.first { $0.id == "c1" }?.content != nil
              && thread?.comments.first { $0.id == "c2" }?.ahead == true
              && thread?.comments.first { $0.id == "c2" }?.content == nil
              && thread?.comments.first { $0.id == "c3" }?.userId == "debug",
          "\(thread?.comments.count ?? -1) notes")

    // the native pages' answers, as the client decodes them
    func answer<T: Decodable>(_ path: String, _ query: [String: String] = [:], as: T.Type = T.self) -> T? {
        guard let json = BMFake.answer(path, query: query, shelf: shelf, together: together) else { return nil }
        return try? JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
    let overview: BMOverview? = answer("overview")
    check("the fake overview: a streak, three goals (one met), two badges",
          overview?.stats.currentStreak == 6 && overview?.goals.count == 3
              && overview?.goals.filter(\.met).count == 1 && overview?.recentAchievements.count == 2
              && overview?.booksThisYear == 22)
    let stats: BMStats? = answer("stats")
    check("the fake stats: a level part way, a week of sittings, two on the go",
          stats?.level == 8 && stats?.xpProgress == 0.62 && stats?.recentActivity.count == 7
              && stats?.currentlyReading.count == 2 && stats?.currentlyReading.first?.percent == 18
              && stats?.headline.booksFinished == 34)
    struct Badges: Decodable {
        var achievements: [BMBadge]
        init(from decoder: Decoder) throws { achievements = try decoder.container(keyedBy: BMKey.self).list("achievements") }
    }
    let badges: Badges? = answer("achievements")
    check("the fake badge wall: nine badges in BookMaster's five categories, five earned",
          badges?.achievements.count == 9 && badges?.achievements.filter(\.earned).count == 5
              && badges?.achievements.first { !$0.earned }?.progress == 0.68
              && Set(badges?.achievements.map(BMBadgeWall.category) ?? []) == Set(BMBadgeWall.order))
    if let wall = badges?.achievements {
        let shelves = BMBadgeWall.shelves(wall, show: .all)
        check("…shelved in BookMaster's order, each led by what was earned, newest first, then the closest",
              shelves.map(\.category) == BMBadgeWall.order
                  && shelves.first?.badges.map(\.name) == ["Bookworm", "First Chapter", "Bibliophile"]
                  && shelves.first.map { "\($0.earned) of \($0.total)" } == "2 of 3",
              shelves.map { "\($0.category): \($0.badges.map(\.name))" }.joined(separator: "; "))
        check("…and the XP is the earned badges' (200 + 100 + 50 + 250 + 150)", BMBadgeWall.xp(wall) == 750)
    }
    let theirs: BMTheirShelf? = answer("partner-shelf")
    check("the fake partner shelf: Sam, a year, four books", theirs?.name == "Sam" && theirs?.books.count == 4
              && theirs?.booksThisYear == 17 && theirs?.books.first?.percent == 41)
    let wrapped: BMWrapped? = answer("wrapped")
    check("the fake year: twelve months, every mark",
          wrapped?.year == 2026 && wrapped?.allMonths.count == 12 && wrapped?.months.count == 12
              && wrapped?.longestBook?.detail == "610 pages" && wrapped?.fastestBook?.detail == "in 3 days"
              && wrapped?.longestSitting?.detail == "142 minutes" && wrapped?.bestDay == "Sunday"
              && wrapped?.lastFinished?.title == "The Dispossessed")
    let picks: BMPicks? = answer("recommendations")
    check("the fake picks: authors, subjects and Sam's", picks?.authors.count == 2 && picks?.subjects.count == 2
              && picks?.partnerName == "Sam" && picks?.partnerPicks.count == 2 && picks?.partnerPicks.first?.openLibraryId == nil)
    struct SeriesList: Decodable {
        var series: [BMSeries]
        init(from decoder: Decoder) throws { series = try decoder.container(keyedBy: BMKey.self).list("series") }
    }
    let series: SeriesList? = answer("series")
    check("the fake series list, one with no length given",
          series?.series.count == 2 && series?.series.first?.progressLabel == "1 of 4 read"
              && series?.series.last?.length == 3)
    let run: BMSeriesDetail? = answer("series-detail", ["id": "s1"])
    check("the fake series in order, the next one up the first not finished",
          run?.books.map(\.position) == [1, 2, 3, 4] && run?.next?.title == "The Fall of Hyperion"
              && run?.books[2].key == .book("b8") && run?.books[0].key == .pin("u4"))
    check("…counted from its books, since the answer's series row carries no tally (it read \"0 of 4\")",
          run?.series.read == 0 && run?.read == 1 && run?.progressLabel == "1 of 4 read" && run?.fraction == 0.25,
          run?.progressLabel ?? "nil")
    check("…and a series it has no answer for is not found", BMFake.answer("series-detail", query: ["id": "zz"],
                                                                         shelf: shelf, together: together) == nil)
    let moby: BMBookPage? = answer("book", ["ub": "u1"])
    check("the fake book page: the row, the catalogue, two sittings, a quote, Sam's copy and the thread",
          moby?.book?.userBookId == "u1" && moby?.catalogue?.genres == ["Fiction", "Adventure"]
              && moby?.sittings.count == 2 && moby?.kept.count == 1 && moby?.theirs?.rating == 5
              && moby?.comments.count == 3 && moby?.comments.first { $0.ahead }?.content == nil)
    let dune: BMBookPage? = answer("book", ["book": "cb1"])
    check("a book on Sam's shelf alone: the catalogue and Sam's copy, no row of the reader's",
          dune?.book == nil && dune?.catalogue?.title == "Dune" && dune?.theirs?.percent == 41)
    check("a pin that is not on the shelf is not found", BMFake.answer("book", query: ["ub": "nope"],
                                                                      shelf: shelf, together: together) == nil)
    struct Kept: Decodable {
        var quotes: [BMKept]
        init(from decoder: Decoder) throws { quotes = try decoder.container(keyedBy: BMKey.self).list("quotes") }
    }
    let kept: Kept? = answer("quotes")
    check("the fake quotes: one quote, one note, each with its book",
          kept?.quotes.count == 2 && kept?.quotes.last?.isNote == true && kept?.quotes.first?.title == "Moby-Dick")
    #endif
}
