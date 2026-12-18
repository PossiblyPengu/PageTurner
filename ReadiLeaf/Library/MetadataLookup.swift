import Foundation
import UIKit

/// One possible match from an online metadata source.
struct MetadataCandidate: Identifiable, Hashable, Codable {
    let id = UUID()
    var title: String
    var authors: String
    var year: String
    /// A blurb, when the source has one.
    var summary: String = ""
    var isbn: String?
    /// Open Library work id — what BookMaster keeps on its catalogue rows.
    var openLibraryId: String?
    /// Jacket guesses, best first: the source's own cover, then Open Library's
    /// by ISBN and work id. `CoverFetch` walks the list until a real image
    /// answers, so a 404 on the first guess is not the end.
    var coverURLs: [URL] = []
    var coverURL: URL? { coverURLs.first }
    var source: String
    /// Other catalogues that named the same book — the same title and author
    /// under a second source merges into one card (`dedupe`), and this says who
    /// was folded in, so the sources bar can still name them.
    var contributors: [String] = []
    /// The BookMaster shelf row this is — applying it pins the book there, so a
    /// later push can never write a duplicate. Found by matching the candidate
    /// against the shelf copy the app keeps, not by asking BookMaster.
    var bookmasterId: String?
    /// The series the source names, and the book's place in it.
    var series: String?
    var seriesIndex: Double?
    /// A print page count, when the source has one — a median (Open Library)
    /// or the listed edition's (Google Books).
    var pages: Int?

    /// `id` is only for the list on screen; what is kept on disk is the rest.
    /// `coverURL` is read for lists cached by older builds, which kept one.
    enum CodingKeys: String, CodingKey {
        case title, authors, year, summary, isbn, openLibraryId, coverURL, coverURLs, source, contributors, bookmasterId,
             series, seriesIndex, pages
    }
}

extension MetadataCandidate {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        authors = try c.decode(String.self, forKey: .authors)
        year = try c.decode(String.self, forKey: .year)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        isbn = try c.decodeIfPresent(String.self, forKey: .isbn)
        openLibraryId = try c.decodeIfPresent(String.self, forKey: .openLibraryId)
        if let urls = try c.decodeIfPresent([URL].self, forKey: .coverURLs) {
            coverURLs = urls
        } else if let url = try c.decodeIfPresent(URL.self, forKey: .coverURL) {
            coverURLs = [url]
        }
        source = try c.decode(String.self, forKey: .source)
        contributors = try c.decodeIfPresent([String].self, forKey: .contributors) ?? []
        bookmasterId = try c.decodeIfPresent(String.self, forKey: .bookmasterId)
        series = try c.decodeIfPresent(String.self, forKey: .series)
        seriesIndex = try c.decodeIfPresent(Double.self, forKey: .seriesIndex)
        pages = try c.decodeIfPresent(Int.self, forKey: .pages)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(authors, forKey: .authors)
        try c.encode(year, forKey: .year)
        try c.encode(summary, forKey: .summary)
        try c.encodeIfPresent(isbn, forKey: .isbn)
        try c.encodeIfPresent(openLibraryId, forKey: .openLibraryId)
        try c.encode(coverURLs, forKey: .coverURLs)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(contributors.isEmpty ? nil : contributors, forKey: .contributors)
        try c.encodeIfPresent(bookmasterId, forKey: .bookmasterId)
        try c.encodeIfPresent(series, forKey: .series)
        try c.encodeIfPresent(seriesIndex, forKey: .seriesIndex)
        try c.encodeIfPresent(pages, forKey: .pages)
    }
}

extension MetadataLookup {
    /// The same book from several sources collapses to one row — the first
    /// source's, with whatever it lacked (a blurb, an ISBN, a cover) filled in
    /// and the folded-in sources remembered as `contributors`, so the sources
    /// bar still names everyone who answered.
    static func dedupe(_ candidates: [MetadataCandidate]) -> [MetadataCandidate] {
        var index: [String: Int] = [:]
        var byISBN: [String: Int] = [:]
        var out: [MetadataCandidate] = []
        for c in candidates {
            guard let key = dedupeKey(c) else { continue }
            let isbn = c.isbn.map { $0.filter { $0.isNumber || $0 == "X" || $0 == "x" } }.flatMap { $0.isEmpty ? nil : $0 }
            if let i = index[key] ?? isbn.flatMap({ byISBN[$0] }) {
                if let isbn, byISBN[isbn] == nil { byISBN[isbn] = i }
                if out[i].summary.isEmpty { out[i].summary = c.summary }
                if out[i].isbn == nil { out[i].isbn = c.isbn }
                if out[i].openLibraryId == nil { out[i].openLibraryId = c.openLibraryId }
                // merge cover guesses, keeping the survivor's own first
                out[i].coverURLs.append(contentsOf: c.coverURLs.filter { !out[i].coverURLs.contains($0) })
                if out[i].year.isEmpty { out[i].year = c.year }
                if out[i].series == nil { out[i].series = c.series; out[i].seriesIndex = c.seriesIndex }
                if out[i].pages == nil { out[i].pages = c.pages }
                // the folded-in match's shelf pin is a fact, not a guess — keep it
                if out[i].bookmasterId == nil { out[i].bookmasterId = c.bookmasterId }
                // the folded-in match keeps a name in the sources line
                for name in [c.source] + c.contributors
                where name != out[i].source && !out[i].contributors.contains(name) {
                    out[i].contributors.append(name)
                }
                continue
            }
            index[key] = out.count
            if let isbn { byISBN[isbn] = out.count }
            out.append(c)
        }
        return out
    }

    /// The list as a reader should meet it: the cards that are this book first (`BookMatch.sameBook` against what was
    /// asked), then the rest in the catalogues' order, and translations last. The catalogues answer with summaries,
    /// box sets and sequels ahead of the book itself — Hardcover lists Dune fifteenth for "Dune Frank Herbert".
    static func arrange(_ list: [MetadataCandidate], title: String, author: String) -> [MetadataCandidate] {
        let foreign = { (c: MetadataCandidate) in BookMatch.isForeign(title: c.title, description: c.summary) }
        let fits = { (c: MetadataCandidate) -> Bool in
            if author.isEmpty {
                return BookMatch.titlesMatch(BookMatch.bareTitle(title), c.title)
                    && !BookMatch.isOffshoot(title, author: "", c.title)
            }
            return BookMatch.sameBook(title: title, author: author, foundTitle: c.title, authors: [c.authors],
                                      position: c.seriesIndex, description: c.summary)
        }
        let english = list.filter { !foreign($0) }
        return english.filter(fits) + english.filter { !fits($0) } + list.filter(foreign)
    }

    /// One book, however each catalogue wrote it: the title folded (case, accents, a series note in brackets gone)
    /// and the lead author's first initial and surname — "Herbert, Frank", "Frank Herbert", "F. Herbert" and
    /// "Frank Herbert, Brian Herbert" all lead with F. Herbert (and Brian Herbert's books stay apart). Nil for a
    /// match with no title worth the name.
    static func dedupeKey(_ c: MetadataCandidate) -> String? {
        let title = BookMatch.fold(c.title)
        guard !title.isEmpty else { return nil }
        // a translation is never the same card as the English book: its blurb and jacket must not fill the English
        // one's gaps, here or in the sheet's own fill
        let foreign = BookMatch.isForeign(title: c.title, description: c.summary) ? "|foreign" : ""
        var lead = c.authors
        if let r = lead.range(of: #";|&| and "#, options: [.regularExpression, .caseInsensitive]) {
            lead = String(lead[..<r.lowerBound])
        }
        // "Surname, Given" names the surname first; "Given Surname, Other Person" lists two people
        let parts = lead.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        var names: [String]
        if parts.count >= 2, !parts[0].contains(" ") {
            names = BookMatch.fold(parts[1] + " " + parts[0]).split(separator: " ").map(String.init)
        } else {
            names = BookMatch.fold(parts.first ?? "").split(separator: " ").map(String.init)
        }
        let surname = names.popLast() ?? ""
        let initial = names.first.map { String($0.prefix(1)) } ?? ""
        return title + "|" + initial + surname + foreign
    }
}

/// Book metadata lookup: the same catalogues BookMaster asks — Hardcover first, then Open Library, Google Books and
/// Apple Books (through `CatalogueSearch`) to fill what it leaves out — never BookMaster itself. A match that lands on
/// the reader's shelf is pinned from the shelf copy the app already keeps, so applying it can never push a duplicate.
/// Only ever called on an explicit user action — the edit sheet's "Find Details"
/// or a bulk "Find details" on selected books — never in the background.
enum MetadataLookup {
    /// Short timeouts: a source that is down or slow (Open Library often is) must not hold up the others.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 10
        config.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: config)
    }()

    /// Searches already made, by what was asked: kept in the caches folder for two weeks, so a book looked up once is
    /// never asked of the network again (and a library re-matched after a restore is quick).
    private struct Remembered: Codable {
        var at: Date
        var list: [MetadataCandidate]
    }
    @MainActor private static var remembered: [String: Remembered] = loadRemembered()
    private static let rememberedLimit = 200

    private static var rememberedFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("metadata-lookup.json")
    }

    private static func loadRemembered() -> [String: Remembered] {
        guard let data = try? Data(contentsOf: rememberedFile),
              let saved = try? JSONDecoder().decode([String: Remembered].self, from: data)
        else { return [:] }
        let fresh = Date().addingTimeInterval(-14 * 86_400)
        return saved.filter { $0.value.at > fresh }
    }

    @MainActor private static func recalled(_ key: String) -> [MetadataCandidate]? {
        guard let hit = remembered[key], hit.at > Date().addingTimeInterval(-14 * 86_400) else { return nil }
        return hit.list
    }

    @MainActor private static func remember(_ key: String, _ list: [MetadataCandidate]) {
        remembered[key] = Remembered(at: Date(), list: list)
        if remembered.count > rememberedLimit {
            for old in remembered.sorted(by: { $0.value.at < $1.value.at }).prefix(remembered.count - rememberedLimit) {
                remembered[old.key] = nil
            }
        }
        if let data = try? JSONEncoder().encode(remembered) { try? data.write(to: rememberedFile, options: .atomic) }
    }

    /// "1.5" parses; so do "nan" and "inf" — and JSONSerialization answers a
    /// runaway exponent like `1e999` as +inf too. Those would fail the encode
    /// of any catalogue or cache they end up stored in, so only finite counts.
    private static func finite(_ d: Double?) -> Double? {
        d?.isFinite == true ? d : nil
    }

    private static func finite(_ s: String?) -> Double? {
        finite(s.flatMap(Double.init))
    }

    /// All sources at once, Hardcover's answers leading: its rows come first in the merged list, so `dedupe` keeps them
    /// and the other catalogues only fill what they lack. `progress` hears the merged list each time one answers —
    /// from the moment Hardcover has (or a short wait for it is over), so its cards are the first shown and the
    /// slower sources only add below; `stopWhen` ends the search early once the list so far, Hardcover's answer in
    /// it, holds what the caller wanted.
    /// `interactive` is the fast lane for a search the reader is watching —
    /// bulk fills take the polite one. `audio` adds Audible's catalogue —
    /// a real source of hi-res audio jackets a print search needn't pay for.
    static func search(
        title: String, author: String, isbn: String? = nil, interactive: Bool = true,
        audio: Bool = false,
        progress: (@MainActor ([MetadataCandidate]) -> Void)? = nil,
        stopWhen: (([MetadataCandidate]) -> Bool)? = nil
    ) async -> [MetadataCandidate] {
        // a list made without Hardcover is not what a reader with a token should be handed back — nor one kept by a
        // build that listed Hardcover last ("|hc")
        let key = (title + "|" + author + "|" + (isbn ?? "") + (HardcoverClient.hasToken ? "|hc1" : "") + (audio ? "|aud" : "")).lowercased()
        if let hit = await MainActor.run(body: { recalled(key) }) {
            // pins are worked out fresh: the shelf may have changed since the list was kept
            let pinned = await MainActor.run { pinToShelf(hit) }
            await progress?(pinned)
            return pinned
        }
        // a name with the author in it ("David Wong - John Dies at the End") is asked as it stands, as title and
        // author, and the other way round: files are named either way
        var asks: [(title: String, author: String)] = [(title, author)]
        if author.isEmpty {
            let (left, right) = splitName(title)
            if !right.isEmpty { asks += [(left, right), (right, left)] }
        }
        // what the list is ordered against: the first ask that names an author (a file name read as "Title - Author"
        // is the likelier way round)
        let lead = asks.first { !$0.author.isEmpty } ?? asks[0]
        // an ISBN names the book outright: asked of the two sources that take one, beside the title and author
        let extra = isbn.flatMap { ISBN.normalize($0) }
        let extraSlots = extra == nil ? 0 : 2
        let audioSlots = audio ? asks.count + extraSlots / 2 : 0
        // Hardcover answers with a token: the reader's own (Settings → Library & import), else the build's
        let hardcover = HardcoverClient.hasToken
        let hardcoverBase = asks.count * 2 + extraSlots + audioSlots
        let hardcoverSlots = hardcover ? asks.count + extraSlots / 2 : 0
        var slots: [[MetadataCandidate]] = Array(repeating: [], count: hardcoverBase + hardcoverSlots)
        // Hardcover's slots first: the first copy of a book is the one `dedupe` keeps
        func ordered() -> [MetadataCandidate] {
            (slots[hardcoverBase...] + slots[..<hardcoverBase]).flatMap { $0 }
        }
        var stopped = false
        // a source that didn't answer (Hardcover, or a catalogue timing out) leaves a list not to be remembered
        var sourceFailed = false
        var pending = slots.count
        var hardcoverPending = hardcoverSlots
        // a reader watching is shown the others after this long, Hardcover or not; a lookup nobody watches waits for
        // Hardcover (its own timeout ends the wait)
        var waitOver = !hardcover
        await withTaskGroup(of: (Int, [MetadataCandidate], Bool).self) { group in
            if hardcover, progress != nil {
                group.addTask {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    return (-1, [], false)
                }
            }
            for (n, ask) in asks.enumerated() {
                group.addTask {
                    let (list, failed) = await catalogue(ask.title, author: ask.author, interactive: interactive)
                    return (n * 2, list, failed)
                }
                group.addTask { (n * 2 + 1, await googleBooks(title: ask.title, author: ask.author), false) }
            }
            if let extra {
                group.addTask {
                    let (list, failed) = await catalogue(extra, interactive: interactive)
                    return (asks.count * 2, list, failed)
                }
                group.addTask { (asks.count * 2 + 1, await googleBooks(query: "isbn:\(extra)"), false) }
            }
            for (n, ask) in asks.enumerated() where audio {
                group.addTask { (asks.count * 2 + extraSlots + n, await audible(title: ask.title, author: ask.author), false) }
            }
            if audio, let extra {
                group.addTask { (asks.count * 2 + extraSlots + asks.count, await audible(query: extra), false) }
            }
            if hardcover {
                for (n, ask) in asks.enumerated() {
                    group.addTask {
                        let (list, failed) = await hardcoverBooks([ask.title, ask.author].filter { !$0.isEmpty }.joined(separator: " "))
                        return (hardcoverBase + n, list, failed)
                    }
                }
                if let extra {
                    group.addTask {
                        let (list, failed) = await hardcoverBooks(extra)
                        return (hardcoverBase + asks.count, list, failed)
                    }
                }
            }
            for await (index, list, failed) in group {
                if index < 0 {
                    waitOver = true
                } else {
                    slots[index] = list
                    sourceFailed = sourceFailed || failed
                    pending -= 1
                    if index >= hardcoverBase { hardcoverPending -= 1 }
                }
                let hardcoverIn = hardcoverPending == 0
                if hardcoverIn || waitOver {
                    let deduped = arrange(dedupe(ordered()), title: lead.title, author: lead.author)
                    let merged = await MainActor.run { pinToShelf(deduped) }
                    await progress?(merged)
                    // the first source to name the book is enough — once Hardcover has had its say
                    if hardcoverIn, let stopWhen, stopWhen(merged) {
                        stopped = true
                        group.cancelAll()
                        break
                    }
                }
                // every source has answered: only the wait for Hardcover can be left, and it is over
                if pending == 0 {
                    group.cancelAll()
                    break
                }
            }
        }
        var deduped = arrange(dedupe(ordered()), title: lead.title, author: lead.author)
        // Wikimedia's copy of a cover rides on the ISBN — one extra ask, only
        // where a typed or scanned ISBN gave it something to find
        if let extra {
            let wiki = await wikimediaCovers(isbn: extra)
            if !wiki.isEmpty {
                deduped = deduped.map { c in
                    guard ISBN.normalize(c.isbn ?? "") == extra else { return c }
                    var c = c
                    c.coverURLs.append(contentsOf: wiki.filter { !c.coverURLs.contains($0) })
                    return c
                }
            }
        }
        // a search cut short, or one where nothing came back (the network, not the book), is not worth remembering
        // (kept without the shelf pins, which are worked out when the list is handed out)
        let found = deduped
        if !stopped, !Task.isCancelled, !found.isEmpty, !sourceFailed {
            await MainActor.run { remember(key, found) }
        }
        return await MainActor.run { pinToShelf(found) }
    }

    // MARK: - The catalogues

    /// Open Library and Apple Books through `CatalogueSearch`, as candidates.
    /// The catalogues' matches, and whether one of them didn't answer.
    private static func catalogue(_ title: String, author: String = "", interactive: Bool) async -> ([MetadataCandidate], Bool) {
        let query = [title, author].filter { !$0.isEmpty }.joined(separator: " ")
        guard !query.isEmpty else { return ([], false) }
        let reply = await CatalogueSearch.search(query, limit: 12, interactive: interactive)
        let list = reply.books.map { hit in
            MetadataCandidate(
                title: hit.title,
                authors: hit.author == "Unknown" ? "" : hit.author,
                year: hit.publishedYear.map(String.init) ?? "",
                summary: hit.summary ?? "",
                isbn: hit.isbn.flatMap { ISBN.normalize($0) },
                openLibraryId: hit.openLibraryId.isEmpty ? nil : hit.openLibraryId,
                coverURLs: hit.coverURLs,
                source: hit.source,
                pages: hit.totalPages)
        }
        return (list, reply.partial)
    }

    /// A candidate that names a book already on the reader's shelf is pinned
    /// to that row — so applying it can never push a duplicate — worked out
    /// from the shelf copy the app keeps, not asked of BookMaster.
    @MainActor
    private static func pinToShelf(_ list: [MetadataCandidate]) -> [MetadataCandidate] {
        let rows = BookMaster.shared.shelfRows
        guard !rows.isEmpty else { return list }
        return list.map { c in
            guard c.bookmasterId == nil,
                  let row = BMShelf.match(title: c.title, author: c.authors,
                                          isbn: c.isbn, openLibraryId: c.openLibraryId, in: rows)
            else { return c }
            var c = c
            c.bookmasterId = row.userBookId
            // the shelf row's own jacket — including one this app pushed up —
            // is the strongest guess of all. The pin is a fact, not a source:
            // the card badges it rather than renaming where the match came from.
            c.coverURLs.insert(contentsOf: row.coverURLs.filter { !c.coverURLs.contains($0) }, at: 0)
            return c
        }
    }

    // MARK: - Google Books

    private static func googleBooks(title: String, author: String) async -> [MetadataCandidate] {
        var q = "intitle:\(title)"
        if !author.isEmpty { q += " inauthor:\(author)" }
        return await googleBooks(query: q)
    }

    private static func googleBooks(query q: String) async -> [MetadataCandidate] {
        guard var comp = URLComponents(string: "https://www.googleapis.com/books/v1/volumes") else { return [] }
        comp.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "maxResults", value: "8"),
            // a preference Google does not always keep, so each volume's own language is checked as well
            URLQueryItem(name: "langRestrict", value: "en"),
            URLQueryItem(name: "fields", value: "items(id,volumeInfo(title,authors,publishedDate,imageLinks,description,industryIdentifiers,seriesInfo,pageCount,language))"),
        ]
        guard let url = comp.url,
              let (data, _) = try? await session.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]]
        else { return [] }

        return items.compactMap { item in
            guard let info = item["volumeInfo"] as? [String: Any],
                  let t = info["title"] as? String, !t.isEmpty,
                  !BookMatch.isForeign(title: t, language: info["language"] as? String)
            else { return nil }
            let authors = (info["authors"] as? [String] ?? []).joined(separator: ", ")
            let year = String((info["publishedDate"] as? String ?? "").prefix(4))
            var covers: [URL] = []
            // the publisher's frontcover serves the art at real size, far above
            // the 128px imageLinks thumbnail
            if let vid = item["id"] as? String,
               let front = URL(string: "https://books.google.com/books/publisher/content?id=\(vid)&printsec=frontcover&img=1&zoom=3") {
                covers.append(front)
            }
            if let links = info["imageLinks"] as? [String: Any],
               let thumb = (links["thumbnail"] as? String) ?? (links["smallThumbnail"] as? String),
               // Google serves covers over http — force https for ATS; edge=curl
               // is a decorative fold-shadow baked into the thumbnail
               let url = URL(string: thumb
                                .replacingOccurrences(of: "&edge=curl", with: "")
                                .replacingOccurrences(of: "http://", with: "https://"))
            {
                covers.append(url)
            }
            let identifiers = (info["industryIdentifiers"] as? [[String: Any]] ?? [])
                .compactMap { $0["identifier"] as? String }
            let isbn = ISBN.best(of: identifiers)
            covers += CoverLinks.isbn(isbn)
            let seriesEntry = ((info["seriesInfo"] as? [String: Any])?["series"] as? [[String: Any]])?.first
            return MetadataCandidate(
                title: t, authors: authors, year: year,
                summary: BookText.plain(fromHTML: info["description"] as? String ?? ""),
                isbn: isbn, coverURLs: covers, source: "Google Books",
                series: seriesEntry?["title"] as? String,
                seriesIndex: finite(seriesEntry?["issueNumber"] as? String),
                pages: info["pageCount"] as? Int)
        }
    }

    // MARK: - Hardcover

    /// The hits, and whether asking went wrong — a failed Hardcover call must not be remembered as an empty one.
    private static func hardcoverBooks(_ query: String) async -> ([MetadataCandidate], Bool) {
        // a full page: Hardcover ranks by the words a record carries, and puts Dune fifteenth for "Dune Frank
        // Herbert", behind its sequels and study guides; `arrange` brings the book itself to the front
        let (hits, failed) = await HardcoverClient.search(query, perPage: HardcoverCore.maxPerPage)
        return (hits.map { hit in
            MetadataCandidate(
                title: hit.title, authors: hit.authors, year: hit.year, summary: hit.summary,
                isbn: hit.isbn.flatMap { ISBN.normalize($0) },
                coverURLs: (hit.coverURL.map { [$0] } ?? []) + CoverLinks.isbn(hit.isbn) + CoverLinks.amazon(hit.isbn),
                source: "Hardcover",
                series: hit.series.isEmpty ? nil : hit.series,
                seriesIndex: hit.seriesIndex,
                pages: hit.pages)
        }, failed)
    }

    // MARK: - Audible

    /// Audible's catalogue through the community Audnexus mirror — a free-text
    /// search returning the audiobook's own square art, its audio ISBN and its
    /// blurb. Only asked when the caller says the book is audio: for a print
    /// book its hits would only ever be the same work on CD.
    private static func audible(title: String, author: String) async -> [MetadataCandidate] {
        await audible(query: [title, author].filter { !$0.isEmpty }.joined(separator: " "))
    }

    private static func audible(query q: String) async -> [MetadataCandidate] {
        guard !q.isEmpty,
              var comp = URLComponents(string: "https://api.audnex.us/books/search") else { return [] }
        comp.queryItems = [URLQueryItem(name: "q", value: q)]
        guard let url = comp.url,
              let (data, _) = try? await session.data(from: url),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        return items.prefix(8).compactMap { item in
            // Audnexus names the narration's language in full: "english", "german"
            guard let t = item["title"] as? String, !t.isEmpty,
                  !BookMatch.isForeign(title: t, language: item["language"] as? String)
            else { return nil }
            let authors = ((item["authors"] as? [[String: Any]]) ?? [])
                .compactMap { $0["name"] as? String }.joined(separator: ", ")
            let isbn = ISBN.best(of: [(item["isbn"] as? String) ?? ""])
            var covers = CoverLinks.audibleArt(item["image"] as? String)
            covers += CoverLinks.isbn(isbn)
            // "seriesPrimary"/"seriesSecondary": {name, position} — the run the book is in
            let run = (item["seriesPrimary"] as? [String: Any]) ?? (item["seriesSecondary"] as? [String: Any])
            return MetadataCandidate(
                title: t, authors: authors,
                year: String((item["releaseDate"] as? String ?? "").prefix(4)),
                summary: BookText.plain(fromHTML: (item["description"] as? String) ?? (item["summary"] as? String) ?? ""),
                isbn: isbn, coverURLs: covers, source: "Audible",
                series: run?["name"] as? String,
                seriesIndex: finite(run?["position"] as? Double) ?? finite(run?["position"] as? String))
        }
    }

    // MARK: - Wikimedia

    /// Cover scans Wikimedia Commons holds for an ISBN, through Inventaire's
    /// image endpoint — `/img/entities/<hash>` under `inventaire.io`. One ask
    /// per search, only when an ISBN was given.
    private static func wikimediaCovers(isbn: String) async -> [URL] {
        guard var comp = URLComponents(string: "https://inventaire.io/api/entities/images") else { return [] }
        comp.queryItems = [URLQueryItem(name: "uris", value: "isbn:\(isbn)")]
        guard let url = comp.url,
              let (data, _) = try? await session.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = json["images"] as? [String: Any]
        else { return [] }
        return images.values.flatMap { entry in
            ((entry as? [String: Any])?["claims"] as? [String] ?? [])
                .compactMap { URL(string: "https://inventaire.io" + $0) }
        }
    }

    // MARK: - Applying

    /// Download a candidate's cover into the covers folder for `book`, as a cover of the kind `source` says
    /// (`CoverRule`: the reader's `pick`, or a lookup's `found`). `urls` is the fallback chain: the first that answers
    /// with a real image wins. True only when an image was fetched and written — callers say so.
    ///
    /// `onlyIfMissing` is the lookup's part (fill a gap, do not choose): the cover is asked for again inside the
    /// write, so one the reader picked while the image was downloading is not written over. The reader's own
    /// choices pass false and replace whatever is there.
    @discardableResult
    static func applyCover(from urls: [URL], to book: Book, library: LibraryStore, source: CoverSource,
                           onlyIfMissing: Bool = false, portraitOnly: Bool = false) async -> Bool {
        // `portraitOnly`: the physical book's jacket and nothing else — a square (an audiobook's art, Audible's) is
        // passed over for the next link in the chain, and what lands goes through the rule (`offerCover`), so it
        // replaces square art but never a pick
        var chosen: UIImage?
        for url in urls where !Task.isCancelled {
            guard let image = await CoverFetch.image(from: url) else { continue }
            if portraitOnly, !PortraitCover.isJacket(width: Double(image.size.width), height: Double(image.size.height)) {
                continue
            }
            chosen = image
            break
        }
        guard let image = chosen, let jpeg = image.jpegData(compressionQuality: 0.85)
        else { return false }
        return await MainActor.run {
            if portraitOnly {
                guard CoverWrite.mayWrite(to: library.coverURL(for: book).path, onlyIfMissing: onlyIfMissing) else { return false }
                return library.offerCover(jpeg, to: book.id, source: source)
            }
            // asked here, in the same step as the write: the download took seconds, so an answer from before it is
            // stale — and a cover the reader picked meanwhile has landed since
            guard CoverWrite.mayWrite(to: library.coverURL(for: book).path, onlyIfMissing: onlyIfMissing) else { return false }
            return library.setCover(jpeg, on: book.id, source: source)
        }
    }

    /// Fill in what a book is missing from the first online match that really is
    /// the same book — used by bulk "Find details". Never overwrites something
    /// already there. Returns whether anything changed.
    /// What `book` lacks, from `match` — nothing already there is overwritten. A Drive book (or one with no real title)
    /// is called by its file or folder name until something better is known, so that title is replaced. One rule for
    /// the automatic fill and the Review step (whose own copy had drifted and skipped the series and page count).
    static func fillMissing(_ book: inout Book, from match: MetadataCandidate) {
        let nameless = book.title.trimmingCharacters(in: .whitespaces).isEmpty || book.title == book.drive?.guessedTitle
        if nameless, !match.title.isEmpty { book.title = match.title }
        if book.author.isEmpty, !match.authors.isEmpty { book.author = match.authors }
        if book.year == nil, !match.year.isEmpty { book.year = match.year }
        if book.bookDescription == nil, !match.summary.isEmpty { book.bookDescription = match.summary }
        if book.isbn == nil { book.isbn = match.isbn }
        if book.openLibraryId == nil { book.openLibraryId = match.openLibraryId }
        if book.series == nil { book.series = match.series; book.seriesIndex = match.seriesIndex }
        if book.pages == nil { book.pages = match.pages }
    }

    /// The first online match that really is this book — what is applied without being looked at (`autoApply`, and
    /// `CoverFinder`'s jacket for a book added without one). Nil when nothing agrees.
    @MainActor
    static func sureMatch(for book: Book, title: String? = nil, author: String? = nil,
                          physical: Bool = false) async -> MetadataCandidate? {
        let askTitle = title ?? book.title, askAuthor = author ?? book.author
        let (left, right) = askAuthor.isEmpty ? splitName(askTitle) : (askTitle, "")
        // `physical`: the physical book's edition is wanted (its jacket), even of an audiobook — whose own ISBN names the
        // audio edition, and which Audible's catalogue answers with its square art
        let ownISBN = physical ? nil : book.isbn.flatMap(ISBN.normalize)
        // the details are filled in without being looked at, so a match has to be the book: its ISBN, or the title
        // with an author that agrees. A name with an author in it ("Dune - Frank Herbert") is held to that author,
        // either way round; a book with no author at all takes only a match that names one.
        // "the book" is BookMaster's test (`BookMatch.sameBook`): the same title and author, the same volume of a run,
        // not a box set, summary, graphic novel or half of a split audiobook that shares the title, and not a
        // translation — each of which Hardcover has ranked first for a real book
        let fits = { (t: String, a: String, c: MetadataCandidate) -> Bool in
            !c.authors.isEmpty && BookMatch.sameBook(title: t, author: a, foundTitle: c.title, authors: [c.authors],
                                                     position: c.seriesIndex, description: c.summary)
        }
        let agrees: (MetadataCandidate) -> Bool = { c in
            if ownISBN != nil, c.isbn == ownISBN { return true }
            if !right.isEmpty { return fits(left, right, c) || fits(right, left, c) }
            // no author to hold a match to (and none in the name): only the ISBN says it is this book — any author
            // "agrees" with none, so "Notes.pdf" or "It.epub" took the first book of that title's details, unattended
            // on every Drive add. Those are left for Review.
            guard !askAuthor.isEmpty else { return false }
            return fits(askTitle, askAuthor, c)
        }
        // the first source to name the book is enough: the others need not be waited for
        let results = await search(title: askTitle, author: askAuthor, isbn: physical ? nil : book.isbn,
                                   interactive: false, audio: book.isAudio && !physical,
                                   stopWhen: { $0.contains(where: agrees) })
        return results.first(where: agrees)
    }

    @MainActor
    static func autoApply(to id: UUID, library: LibraryStore, title: String? = nil, author: String? = nil) async -> Bool {
        guard let book = library.books.first(where: { $0.id == id }),
              let match = await sureMatch(for: book, title: title, author: author) else { return false }

        // the search took a while: change only these fields on the book as it is
        // now, so a position saved meanwhile is not rolled back
        var changed = false
        library.mutate(id) { current in
            let before = current
            fillMissing(&current, from: match)
            changed = current != before
        }
        // read the pin as it is now, not as it was when the lookup started: a shelf pull during the search may
        // have pinned the book since, and the match must not overwrite that pin with its own (or with none)
        let pinned = library.books.first(where: { $0.id == id })?.bookmasterId
        if let pin = match.bookmasterId, pinned == nil {
            library.updateBookMaster(id) { $0.bookmasterId = pin }
            changed = true
        }
        if !FileManager.default.fileExists(atPath: library.coverURL(for: book).path), !match.coverURLs.isEmpty,
           await applyCover(from: match.coverURLs, to: book, library: library, source: .found, onlyIfMissing: true,
                            portraitOnly: true) {
            changed = true
        }
        return changed
    }
}

extension MetadataLookup {
    /// Books added from Google Drive have only a name to go by (their files are not down to read): look each up online
    /// for author, blurb, year and cover. A name like "Dune - Frank Herbert (1965)" is tried whole, then as title and
    /// author. One book at a time, so the sources are not hammered by a folder of hundreds.
    @MainActor
    static func enrichDriveBooks(_ ids: [UUID], library: LibraryStore) async {
        // a first sync of a big folder adds hundreds: the first forty are looked up now (the sources limit how often
        // they may be asked), the rest when their page is opened
        let ids = Array(ids.prefix(40))
        // a book already on the reader's BookMaster shelf takes the jacket shown there before a lookup's
        await BookMaster.shared.syncCovers(library, only: Set(ids))
        // three at a time: a folder of hundreds is not done one slow answer after another
        var next = 0
        await withTaskGroup(of: Void.self) { group in
            func start() {
                guard next < ids.count else { return }
                let id = ids[next]
                next += 1
                group.addTask { @MainActor in
                    // one ask: autoApply already splits a name like "Title - Author" and asks it both ways round
                    // (a second ask with the split name doubled the calls on the slow, rate-limited lane)
                    guard library.books.contains(where: { $0.id == id }) else { return }
                    _ = await autoApply(to: id, library: library)
                }
            }
            for _ in 0 ..< 3 { start() }
            while await group.next() != nil { start() }
        }
        // chapter files taken for books of their own, now all named for the same one: one book
        library.joinDrivePieces()
    }

    /// "Dune - Frank Herbert (1965)" → ("Dune", "Frank Herbert"); "Dune by Frank Herbert" the same; brackets and
    /// underscores dropped.
    static func splitName(_ name: String) -> (title: String, author: String) {
        var text = name.replacingOccurrences(of: "_", with: " ")
        text = text.replacingOccurrences(of: #"[\(\[][^\)\]]*[\)\]]"#, with: " ", options: .regularExpression)
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for separator in [" - ", " – ", " — ", " by "] {
            if let range = text.range(of: separator) {
                let left = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let right = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !left.isEmpty, !right.isEmpty { return (left, right) }
            }
        }
        return (text, "")
    }
}
