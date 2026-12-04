import Foundation

/// The sittings file on this device (`Application Support/reading-log.json`), read a record at a time the way the library
/// catalogue is: one sitting that cannot be read is left out and counted, never the whole log. Read whole, a single bad
/// record emptied it, and the next sitting recorded wrote that emptiness over the file — up to 800 days gone without a word.
///
/// Dates are seconds since 1970, as the app has always written them (`JSONDecoder`'s default is 2001-based and moved every
/// date forward 31 years). Foundation only, so `ios/Checks` runs it.
enum ReadingLogFile {
    static let name = "reading-log.json"

    /// What `read` found: the sittings it could read, and how many it could not.
    struct Contents: Equatable {
        var sessions: [ReadingSession]
        var skipped: Int
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    /// The sittings in `data`, each read on its own: a record that cannot be read is left out and counted, and the others
    /// are kept. nil when the file is not a list of sittings at all — the caller keeps a copy and starts with none.
    static func read(_ data: Data) -> Contents? {
        struct Lossy: Decodable {
            let session: ReadingSession?
            init(from decoder: Decoder) throws { session = try? ReadingSession(from: decoder) }
        }
        guard let list = try? decoder().decode([Lossy].self, from: data) else { return nil }
        let good = list.compactMap(\.session)
        return Contents(sessions: good, skipped: list.count - good.count)
    }

    /// The log as it goes to disk. nil only if a sitting holds something JSON cannot carry (a NaN).
    static func encode(_ sessions: [ReadingSession]) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(sessions)
    }

    /// Keep `data` beside the file it came from, before anything is written over what could not be read. Answers where
    /// the copy went — `reading-log.corrupt-<seconds>.json` — or nil when it could not be written.
    @discardableResult
    static func keepCopy(of data: Data, beside url: URL, at date: Date = Date()) -> URL? {
        let copy = url.deletingLastPathComponent()
            .appendingPathComponent("reading-log.corrupt-\(Int(date.timeIntervalSince1970)).json")
        do {
            try data.write(to: copy, options: .atomic)
            return copy
        } catch {
            return nil
        }
    }
}
