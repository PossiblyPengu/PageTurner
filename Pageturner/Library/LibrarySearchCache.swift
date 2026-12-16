import Foundation

/// The answers to library-wide searches kept on disk, so reopening the app
/// does not re-read every book to answer a query typed again.
///
/// `Hit` is Codable now so its JSON survives a relaunch: query + the library's
/// stamp (how many books there are) names the file, and a book added or removed
/// since stamps it stale. Saved hits keep opening the book at the passage they
/// were found in — a deleted book's hits simply never match again.
enum LibrarySearchCache {
    /// Where answers live. Tests point this at a temp directory.
    static var directory: URL = {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SearchCache", isDirectory: true)
    }()

    /// Stamp the library's current shape: how many books there are. Books added
    /// or removed since make an old answer stale.
    static func stamp(bookCount: Int) -> Int { bookCount }

    /// Whether a saved answer exists for `query` under `stamp`.
    static func has(_ query: String, stamp: Int) -> Bool {
        read(query, stamp: stamp) != nil
    }

    /// Read the saved answer, or nothing when none exists or it cannot be read.
    static func read(_ query: String, stamp: Int) -> [LibrarySearch.Hit]? {
        let url = file(for: query, stamp: stamp)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([LibrarySearch.Hit].self, from: data)
    }

    /// Keep an answer for `query` under `stamp`, replacing any older one.
    /// Nothing is deleted here: old stamps are small and harmless, and a cache
    /// that removes what it does not own risks removing an answer still wanted.
    static func write(_ hits: [LibrarySearch.Hit], for query: String, stamp: Int) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(hits) else { return }
        let url = file(for: query, stamp: stamp)
        try? data.write(to: url, options: .atomic)
    }

    private static func file(for query: String, stamp: Int) -> URL {
        // a slash would make a folder of the query (one that is not there, so its answer was never kept): the
        // query is escaped without it, the stamp before it keeping the file one name
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let name = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return directory.appendingPathComponent("\(stamp)-\(name).json")
    }
}
