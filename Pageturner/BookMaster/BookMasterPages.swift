import Foundation

/// What the BookMaster tab's native pages ask the bridge, each one route of BookMaster's
/// `functions/_lib/routes/pageturner.ts`. Reads decode leniently (`BMNative.swift`); writes are posted as they are made
/// and never queued — a page shows what came back.
extension BookMaster {
    // MARK: Reads

    /// Streaks, goals and the latest badges.
    func fetchOverview() async throws -> BMOverview { try await read("overview") }

    /// The Progress page's stat block: counts, level and the last month.
    func fetchStats() async throws -> BMStats { try await read("stats") }

    /// Every badge, earned or on its way.
    func fetchBadges() async throws -> [BMBadge] {
        struct Reply: Decodable {
            var achievements: [BMBadge]
            init(from decoder: Decoder) throws {
                achievements = try decoder.container(keyedBy: BMKey.self).list("achievements")
            }
        }
        return try await read("achievements", as: Reply.self).achievements
    }

    /// One book as its page shows it. `reveal` opens notes the other reader left further on than this one has got.
    func fetchBook(_ key: BMBookKey, reveal: Bool = false) async throws -> BMBookPage {
        let (name, value) = key.query
        var query = [name: value]
        if reveal { query["reveal"] = "1" }
        return try await read("book", query: query)
    }

    /// The other reader's shelf and their year; `status` narrows it to one shelf.
    func fetchTheirShelf(status: String? = nil) async throws -> BMTheirShelf {
        var query: [String: String] = [:]
        if let status { query["status"] = status }
        return try await read("partner-shelf", query: query)
    }

    /// The year in books (this year when `year` is nil).
    func fetchWrapped(year: Int? = nil) async throws -> BMWrapped {
        try await read("wrapped", query: year.map { ["year": String($0)] } ?? [:])
    }

    /// Authors and subjects to look for, and the other reader's liked finishes not on this shelf.
    func fetchPicks() async throws -> BMPicks { try await read("recommendations") }

    /// Every series either reader is part-way through.
    func fetchSeries() async throws -> [BMSeries] {
        struct Reply: Decodable {
            var series: [BMSeries]
            init(from decoder: Decoder) throws { series = try decoder.container(keyedBy: BMKey.self).list("series") }
        }
        return try await read("series", as: Reply.self).series
    }

    func fetchSeriesDetail(_ id: String) async throws -> BMSeriesDetail {
        try await read("series-detail", query: ["id": id])
    }

    /// Every quote and note kept, newest first.
    func fetchKept() async throws -> [BMKept] {
        struct Reply: Decodable {
            var quotes: [BMKept]
            init(from decoder: Decoder) throws { quotes = try decoder.container(keyedBy: BMKey.self).list("quotes") }
        }
        return try await read("quotes", as: Reply.self).quotes
    }

    /// The whole library: CSV for a spreadsheet, or BookMaster's JSON archive.
    func export(csv: Bool) async throws -> Data {
        try await readData("export", query: csv ? ["format": "csv"] : [:])
    }

    // MARK: Writes

    /// A suggestion answered: accepting puts the book on Want to read, dismissing clears it. The shelf is pulled
    /// afterwards by the caller so the book is there at once.
    func answerSuggestion(_ id: String, accept: Bool) async throws {
        try await write("nudge-answer", ["id": id, "action": accept ? "accept" : "dismiss"])
    }

    /// A goal made: a yearly one for `year` (this year when nil), a monthly one for `month` of it.
    @discardableResult
    func addGoal(type: String, target: Int, year: Int? = nil, month: Int? = nil, label: String? = nil) async throws -> String? {
        var fields: [String: Any] = ["type": type, "target": target]
        if let year { fields["year"] = year }
        if let month { fields["month"] = month }
        if let label, !label.isEmpty { fields["label"] = label }
        let data = try await write("goal", fields)
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["id"] as? String
    }

    func removeGoal(_ id: String) async throws {
        try await write("goal", ["id": id, "remove": true])
    }

    /// Up next, in its new order — adding, dropping and reordering are all this one write. The kept shelf follows.
    func setUpNext(_ ids: [String]) async throws {
        let order = Array(ids.prefix(BMUpNext.most))
        try await write("up-next", ["ids": order])
        var rows = shelfRows
        for i in rows.indices {
            rows[i].upNext = order.firstIndex(of: rows[i].userBookId).map { $0 + 1 }
        }
        keepShelf(rows)
    }

    /// The name the other reader sees.
    func rename(_ displayName: String) async throws {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        try await write("profile", ["display_name": name])
        noteDisplayName(name)
    }

    /// A new series, by name; its id comes back.
    @discardableResult
    func addSeries(name: String, author: String?, totalBooks: Int?) async throws -> String? {
        var fields: [String: Any] = ["name": name]
        if let author, !author.isEmpty { fields["author"] = author }
        if let totalBooks { fields["total_books"] = totalBooks }
        let data = try await write("series", fields)
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["id"] as? String
    }

    /// A book on the reader's shelf filed into a series (at `position`), or taken out of it.
    func file(bookId: String, inSeries seriesId: String, position: Int? = nil, remove: Bool = false) async throws {
        var fields: [String: Any] = ["series_id": seriesId, "book_id": bookId]
        if remove { fields["remove"] = true }
        if let position { fields["position"] = position }
        try await write("series-book", fields)
    }

    /// One of the reader's own entries taken back: a sitting, a quote or a note on a book.
    func removeEntry(kind: String, id: String) async throws {
        try await write("remove", ["kind": kind, "id": id])
    }
}
