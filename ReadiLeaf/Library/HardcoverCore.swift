import Foundation

/// Hardcover's catalogue (hardcover.app, GraphQL): good modern coverage, series, and community-chosen jackets — the
/// catalogue book details come from first, here and in BookMaster (`functions/_lib/hardcover.ts`, the same request and
/// the same reading of the answer); the others fill what it leaves out.
/// This is the pure part — the request body and the reading of the answer — so the Linux checks can run it.
/// The network and the reader's token are in `HardcoverClient`.
struct HardcoverHit: Hashable {
    var title: String
    var authors: String
    var year: String
    var summary: String
    var isbn: String?
    var coverURL: URL?
    var series: String
    /// The book's place in the series, when the document carries it.
    var seriesIndex: Double? = nil
    /// Hardcover's own id for the book, when the document carries it.
    var id: String = ""
    /// Each author on their own — `authors` is them joined for a details form.
    var authorNames: [String] = []
    var pages: Int? = nil
    var genres: [String] = []
}

enum HardcoverCore {
    static let endpoint = "https://api.hardcover.app/v1/graphql"

    /// A token as Hardcover shows it ("Bearer eyJ…") or bare: the header always carries "Bearer <token>".
    static func authorization(_ raw: String) -> String? {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("bearer"), t.dropFirst(6).first?.isWhitespace ?? true {
            t = String(t.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        }
        return t.isEmpty ? nil : "Bearer \(t)"
    }

    /// The most hits one search asks for.
    static let maxPerPage = 25

    /// The JSON body of one book search. The query text goes in as a variable, never spliced into the query.
    static func body(query: String, perPage: Int = 10) -> Data? {
        let q = "query($q: String!, $n: Int!) { search(query: $q, query_type: \"Book\", per_page: $n, page: 1) { results } }"
        let payload: [String: Any] = ["query": q, "variables": ["q": query, "n": min(max(perPage, 1), maxPerPage)]]
        return try? JSONSerialization.data(withJSONObject: payload)
    }

    /// Whether an ISBN was issued for an English-language book: the 978-0, 978-1 and 979-8 groups (0 and 1 as an
    /// ISBN-10) — BookMaster's `isEnglishIsbn`. Both readers read in English, and Goodreads matches a book by its
    /// ISBN, so a translation's would put the book there in Spanish.
    static func isEnglish(_ isbn: String) -> Bool {
        isbn.count == 13
            ? isbn.hasPrefix("9780") || isbn.hasPrefix("9781") || isbn.hasPrefix("9798")
            : isbn.hasPrefix("0") || isbn.hasPrefix("1")
    }

    /// The ISBN to keep: an English edition's thirteen digits first, then any thirteen, then whatever there is.
    static func bestISBN(_ raw: [String]) -> String? {
        var clean: [String] = []
        for isbn in raw {
            let digits = String(isbn.filter { !$0.isWhitespace && $0 != "-" })
            if isISBN(digits) { clean.append(digits) }
        }
        let thirteens = clean.filter { $0.count == 13 }
        if let english = thirteens.first(where: isEnglish) { return english }
        if let any = thirteens.first { return any }
        if let english = clean.first(where: isEnglish) { return english }
        return clean.first
    }

    /// Thirteen digits, or nine and a check character.
    private static func isISBN(_ s: String) -> Bool {
        let chars = Array(s)
        if chars.count == 13 { return chars.allSatisfy { $0.isASCII && $0.isNumber } }
        guard chars.count == 10, let check = chars.last else { return false }
        let body = chars.dropLast().allSatisfy { $0.isASCII && $0.isNumber }
        return body && (check.isNumber || check == "X" || check == "x")
    }

    /// "1.5" parses; so do "nan" and "inf" — and JSONSerialization answers a
    /// runaway exponent like `1e999` as +inf too. Those would fail the catalogue
    /// encode the number eventually lands in, so only finite makes a position.
    private static func finite(_ d: Double?) -> Double? {
        d?.isFinite == true ? d : nil
    }

    private static func finite(_ s: String?) -> Double? {
        finite(s.flatMap(Double.init))
    }

    /// `data.search.results.hits[].document` — Typesense's shape, passed through by Hardcover. Anything missing is
    /// skipped, never fatal: an errors-only answer (a bad token) is an empty list.
    static func parse(_ data: Data) -> [HardcoverHit] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let search = (root["data"] as? [String: Any])?["search"] as? [String: Any]
        else { return [] }
        // `results` is a JSON scalar: an object, or (on some deployments) that object as a string
        var results = search["results"] as? [String: Any]
        if results == nil, let s = search["results"] as? String,
           let d = s.data(using: .utf8) {
            results = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        }
        guard let hits = results?["hits"] as? [[String: Any]] else { return [] }
        return hits.compactMap { hit in
            guard let doc = hit["document"] as? [String: Any],
                  let title = (doc["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty
            else { return nil }
            let names = (doc["author_names"] as? [String] ?? [])
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let year = (doc["release_year"] as? Int).map(String.init)
                ?? String(((doc["release_date"] as? String) ?? "").prefix(4))
            let isbns = doc["isbns"] as? [String] ?? []
            let cover = ((doc["image"] as? [String: Any])?["url"] as? String).flatMap { URL(string: $0) }
            // `featured_series`: the run the book is shown under, {position, series: {name}}; `series` lists
            // {id, name, position} objects; `series_names` just the names.
            let featured = doc["featured_series"] as? [String: Any]
            let featuredName = ((featured?["series"] as? [String: Any])?["name"] as? String) ?? (featured?["name"] as? String)
            let seriesDoc = (doc["series"] as? [[String: Any]])?.first
            let series: String
            let position: Double?
            if let featuredName, !featuredName.isEmpty {
                series = featuredName
                position = finite(featured?["position"] as? Double) ?? finite(featured?["position"] as? String)
            } else {
                series = (seriesDoc?["name"] as? String) ?? (doc["series_names"] as? [String])?.first ?? ""
                position = finite(seriesDoc?["position"] as? Double) ?? finite(seriesDoc?["position"] as? String)
            }
            // a whole count, read as an integer where JSON gave one; a runaway number is no count, not a crash
            let pages = ((doc["pages"] as? Int) ?? (doc["pages"] as? Double).flatMap { Int(exactly: $0.rounded()) })
                .flatMap { $0 >= 1 && $0 < 100_000 ? $0 : nil }
            return HardcoverHit(
                title: title, authors: names.joined(separator: ", "), year: year,
                summary: (doc["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                isbn: bestISBN(isbns),
                coverURL: cover, series: series, seriesIndex: position,
                id: (doc["id"] as? Int).map(String.init) ?? (doc["id"] as? String) ?? "",
                authorNames: names, pages: pages,
                genres: Array((doc["genres"] as? [String] ?? []).filter { !$0.isEmpty }.prefix(5)))
        }
    }
}
