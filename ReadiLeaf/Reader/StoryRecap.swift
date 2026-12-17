import Foundation

/// The story up to the reader's place, and who someone in it is, as Apple's on-device model is asked them
/// (`StoryTeller`): the text cut where the reader is, in pieces the model can take, the passages that name someone,
/// and what the model is told. Nothing past the reader's place is ever given to it, so nothing it says can give the
/// book away. Pure, so it is checked on Linux.
enum StoryRecap {
    /// The most text one request carries: the model's window is about 4,000 tokens for everything — what it is told,
    /// the text and its answer — and a token is about four letters of English.
    static let pieceLength = 7_000

    /// The smallest piece a passage the model will not summarize is cut down to, to find what it will.
    static let smallestPiece = 1_500
    /// Below this a request too long for the model is not cut again.
    static let tooLongFloor = 500

    /// Bumped when what the model is asked changes, so recaps kept from before are made again.
    static let version = 4

    /// `text` up to `fraction` of it, ended after the last sentence before that point.
    static func upTo(_ fraction: Double, of text: String) -> String {
        guard fraction.isFinite else { return "" }
        if fraction >= 1 { return text }
        let count = Int(Double(text.count) * max(fraction, 0))
        guard count > 0 else { return "" }
        let cut = String(text.prefix(count))
        guard let end = lastSentenceEnd(in: cut) else { return cut }
        return String(cut[..<end])
    }

    /// `text` in pieces of at most `limit` characters, cut between paragraphs where it can, else after a sentence,
    /// else anywhere.
    static func pieces(of text: String, limit: Int = pieceLength) -> [String] {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        var out: [String] = []
        while !rest.isEmpty {
            if rest.count <= limit {
                out.append(String(rest))
                break
            }
            let window = rest.prefix(limit)
            // past the first half of the window: a cut too early makes a crumb of a piece
            let half = window.index(window.startIndex, offsetBy: limit / 2)
            let cut = window[half...].range(of: "\n\n", options: .backwards)?.upperBound
                ?? window[half...].range(of: "\n", options: .backwards)?.upperBound
                ?? lastSentenceEnd(in: window[half...])
                ?? window.endIndex
            let piece = rest[..<cut].trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { out.append(piece) }
            rest = rest[cut...].drop { $0.isWhitespace }
        }
        return out
    }

    /// The sentences that name `name` — as a whole word or words, in any case — from `chapters` in order: the first
    /// few, where the reader met them, and then the latest, at most `limit` in all, each with its chapter. A name of
    /// several words found too seldom whole is looked for by its words as well ("Ned" for "Ned Stark").
    static func mentions(of name: String, in chapters: [(title: String, text: String)], limit: Int = 30) -> [String] {
        found(name, in: chapters, limit: limit, context: false, budget: .max).passages
    }

    /// What the passages read so far say about a name: the passages to put to the model, and — counted from every
    /// sentence that names them, not only the ones chosen — where they were first and last met. Nothing here is the
    /// model's: it is the book's own text.
    struct Mentions: Equatable {
        /// The chosen passages, "(Chapter) sentence…", in reading order.
        var passages: [String] = []
        /// Sentences naming them, before the choosing.
        var total = 0
        /// How many chapters name them, and the first's and the last's titles.
        var chapters = 0
        var first: String?
        var last: String?

        /// "First met in Chapter 3 · last seen in Chapter 12 · named 47 times" — or, when it is all in one chapter,
        /// "Named twice, in Chapter 3". Nil when they were not named.
        var trail: String? {
            guard total > 0, let first else { return nil }
            let times = total == 1 ? "once" : total == 2 ? "twice" : "\(total) times"
            if chapters <= 1 || last == nil || last == first { return "Named \(times), in \(first)" }
            return "First met in \(first) · last seen in \(last ?? first) · named \(times)"
        }
    }

    /// `mentions` with what is known of where they were met. With `context`, the sentence after a mention that does
    /// not name them itself goes with it (a description usually follows the name: "Queequeg sat down. He was
    /// tattooed from head to foot."), cut short; and the chosen passages together hold at most `budget` letters —
    /// the model's window is about 4,000 tokens for all of it — dropping the ones just after the first few.
    static func found(_ name: String, in chapters: [(title: String, text: String)], limit: Int = 12,
                      context: Bool = true, budget: Int = 6_500) -> Mentions {
        let words = name.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" && $0 != "-" }).map(String.init)
        guard !words.isEmpty else { return Mentions() }
        var hits = matching([words.joined(separator: " ")], in: chapters, context: context)
        if hits.count < 3, words.count > 1 {
            // a lone word counts only when it is a name's: three letters or more, written with a capital
            let parts = words.filter { $0.count >= 3 && ($0.first?.isUppercase ?? false) }
            if !parts.isEmpty { hits = matching(parts, in: chapters, context: context) }
        }
        var out = Mentions()
        out.total = hits.count
        out.chapters = Set(hits.map(\.chapter)).count
        out.first = hits.first.map { chapters[$0.chapter].title }
        out.last = hits.last.map { chapters[$0.chapter].title }
        var chosen = hits.map(\.passage)
        let early = limit / 3
        if chosen.count > limit { chosen = Array(chosen.prefix(early)) + Array(chosen.suffix(limit - early)) }
        while chosen.count > 3, chosen.reduce(0, { $0 + $1.count }) > budget {
            chosen.remove(at: min(early, chosen.count - 2))
        }
        out.passages = chosen
        return out
    }

    // MARK: Who is in it

    struct Person: Identifiable, Equatable {
        let name: String
        /// Times named, in the text looked through, and in how many chapters.
        let mentions: Int
        let chapters: Int
        var id: String { name }
    }

    private static let honorifics: Set<String> = [
        "mr", "mrs", "ms", "miss", "mister", "missus", "dr", "doctor", "sir", "lord", "lady", "captain", "capt",
        "master", "madam", "madame", "monsieur", "mademoiselle", "professor", "prof", "father", "mother", "uncle",
        "aunt", "king", "queen", "prince", "princess", "saint", "st",
    ]
    private static let notNames: Set<String> = ["chapter", "book", "part", "volume", "section", "contents", "page", "god"]
    private static let particles: Set<String> = ["de", "la", "le", "van", "von", "der", "den", "di", "da", "del", "du", "of", "bin", "ibn", "al", "el"]

    /// The people named in `tagged` — the names a tagger found in each chapter's text, one list per chapter —
    /// most first. A name is cleaned (a possessive and a title taken off: "Captain Ahab's" is "Ahab"), and one that
    /// is part of exactly one longer name ("Ned" in "Ned Stark") is the same person; a surname that two names share
    /// ("Stark") is left alone. Everyone found is a person, one named once too (`minimum`) — a character met on one
    /// page is still a character, and ten of them left the rest of a book's cast out of the row (`limit`, 0 for all).
    /// The name shown is the form the book uses most. Pure: finding the names is the phone's NaturalLanguage's work.
    static func people(in tagged: [[String]], limit: Int = 0, minimum: Int = 1) -> [Person] {
        var stats: [String: (count: Int, chapters: Set<Int>)] = [:]
        for (chapter, names) in tagged.enumerated() {
            for raw in names {
                guard let name = cleanName(raw) else { continue }
                var entry = stats[name] ?? (0, [])
                entry.count += 1
                entry.chapters.insert(chapter)
                stats[name] = entry
            }
        }
        let tokens = stats.keys.reduce(into: [String: [String]]()) { $0[$1] = $1.split(separator: " ").map(String.init) }
        func contains(_ long: [String], _ short: [String]) -> Bool {
            guard short.count < long.count else { return false }
            return (0 ... long.count - short.count).contains { Array(long[$0 ..< $0 + short.count]) == short }
        }
        // a name that sits inside exactly one longer name is that one's
        var parent: [String: String] = [:]
        for (name, parts) in tokens {
            let longer = tokens.filter { contains($0.value, parts) }.map(\.key)
            if longer.count == 1 { parent[name] = longer[0] }
        }
        func root(_ name: String) -> String {
            var at = name
            while let up = parent[at] { at = up }
            return at
        }
        var groups: [String: [String]] = [:]
        for name in stats.keys { groups[root(name), default: []].append(name) }
        var out: [Person] = []
        for members in groups.values {
            let count = members.reduce(0) { $0 + (stats[$1]?.count ?? 0) }
            let chapters = members.reduce(into: Set<Int>()) { $0.formUnion(stats[$1]?.chapters ?? []) }
            guard count >= minimum else { continue }
            // the form used most; a tie goes to the longer
            let shown = members.max {
                let a = stats[$0]?.count ?? 0, b = stats[$1]?.count ?? 0
                return a != b ? a < b : ($0.count, $1) < ($1.count, $0)
            } ?? members[0]
            out.append(Person(name: shown, mentions: count, chapters: chapters.count))
        }
        out.sort { $0.mentions != $1.mentions ? $0.mentions > $1.mentions : $0.name < $1.name }
        return limit > 0 ? Array(out.prefix(limit)) : out
    }

    /// The names that follow a title in `text` — "Captain Ahab", "Mrs. Bennet" — each with how often it is named in
    /// it, the title or not. A tagger misses a name now and then, and a title is a sure sign of a person.
    static func titledNames(in text: String) -> [String: Int] {
        let titles = honorifics.subtracting(["st"]).map { NSRegularExpression.escapedPattern(for: $0.capitalized) }.sorted().joined(separator: "|")
        // capitalized only: ICU's case-insensitive match would let \p{Lu} take a lower-case letter
        guard let titled = try? NSRegularExpression(
            pattern: #"(?<![\p{L}])(?:"# + titles + #")\.?[ \t]+(\p{Lu}[\p{L}'’-]*(?:[ \t]+\p{Lu}[\p{L}'’-]*)?)"#)
        else { return [:] }
        let whole = NSRange(text.startIndex..., in: text)
        var names = Set<String>()
        titled.enumerateMatches(in: text, range: whole) { match, _, _ in
            guard let match, let range = Range(match.range(at: 1), in: text), let name = cleanName(String(text[range])) else { return }
            names.insert(name)
        }
        var out: [String: Int] = [:]
        for name in names {
            let words = name.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[ \t]+"#)
            guard let bare = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])"# + words + #"(?![\p{L}\p{N}])"#) else { continue }
            out[name] = bare.numberOfMatches(in: text, range: whole)
        }
        return out
    }

    /// A name as a person's: no possessive, no title in front, at most four words each capitalized (bar a particle
    /// in the middle: "Ludwig van Beethoven"); nil for anything else.
    static func cleanName(_ raw: String) -> String? {
        var parts = raw.replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { $0.isWhitespace }).map { String($0).trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        if let last = parts.last, last.lowercased().hasSuffix("'s") { parts[parts.count - 1] = String(last.dropLast(2)) }
        while let first = parts.first, honorifics.contains(first.lowercased()) { parts.removeFirst() }
        guard !parts.isEmpty, parts.count <= 4, let first = parts.first, first.first?.isUppercase == true else { return nil }
        for (i, part) in parts.enumerated() where part.first?.isUppercase != true {
            guard i > 0, i < parts.count - 1, particles.contains(part) else { return nil }
        }
        guard parts.joined().count >= 2, !notNames.contains(parts.joined(separator: " ").lowercased()) else { return nil }
        return parts.joined(separator: " ")
    }

    // MARK: Left out, and kept

    private static let frontMatterWords: Set<String> = [
        "contents", "dedication", "epigraph", "frontispiece", "halftitle", "titlepage", "cover", "copyright", "map",
        "maps", "illustrations", "legend", "epigraphs", "dedications", "title", "imprint", "foreword", "preface",
        "acknowledgments", "acknowledgements",
    ]
    private static let frontMatterPhrases = [
        "table of contents", "title page", "half title", "list of illustrations", "list of maps", "list of characters",
        "cast of characters", "dramatis personae", "map of", "praise for", "also by", "other books", "books by",
        "about the author", "by the same author", "all rights reserved", "copyright", "a note on", "note on the text",
        "note to the reader", "authors note", "author s note", "translators note", "translator s note", "publishers note",
        "publisher s note", "editors note", "editor s note", "content warning", "trigger warning", "content note",
        "foreword by", "introduction by", "preface to",
    ]
    private static let frontMatterSays = [
        "all rights reserved", "isbn", "first published", "printed in", "library of congress", "thank you for buying",
        "digital rights management", "this is a work of fiction", "©", "copyright infringement",
    ]
    /// What a character might also say: two of them make a publisher's page, one does not.
    private static let frontMatterHints = ["table of contents", "email updates", "sign up for", "newsletter", "cover design", "cover art"]
    private static let closers: Set<String> = [
        "the end", "end", "fin", "coming soon", "to be continued", "end of book one", "end of part one", "also by", "about the author",
    ]

    /// Whether a file of the book is the front of it, not the story: a contents page, a dedication, the copyright
    /// page. Judged by its name — the contents', or the file's — and, when it is short, by what the page says. The
    /// back matter that closes a book is judged the same way (`BookEnding.isBackMatter`), though it is never in what
    /// has been read so far.
    static func isFrontMatter(title: String, text: String) -> Bool {
        // `listed`: the book's own contents calls it this. A heading inside the text is held to the surer names only:
        // "Interview with the Witness" may be the story's
        func named(_ title: String, listed: Bool = true) -> Bool {
            let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            let words = folded.split { !$0.isLetter }.map(String.init)
            guard !words.isEmpty else { return false }
            if words.count == 1, frontMatterWords.contains(words[0]) { return true }
            let spaced = words.joined(separator: " ")
            if frontMatterPhrases.contains(where: { spaced == $0 || spaced.hasPrefix($0 + " ") }) { return true }
            return listed && BookEnding.isBackMatter(title)
        }
        if named(title) { return true }
        // a short page the contents does not list, headed by what it is, under the book's name or not: "CONTENTS",
        // "About the Author"
        if text.count < 3_000 {
            let top = text.split(separator: "\n").lazy.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(3)
            if top.contains(where: { $0.count < 60 && !$0.contains(where: { ".!?,“”\"".contains($0) }) && named($0, listed: false) }) { return true }
        }
        if text.count < 1_500 {
            let lowered = text.lowercased()
            if frontMatterSays.contains(where: lowered.contains) { return true }
            if frontMatterHints.filter(lowered.contains).count > 1 { return true }
        }
        // an epigraph, whatever the file is called: a few lines, each quotation signed "—Someone"
        if text.count < 800 {
            let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let signed = lines.filter { $0.range(of: #"(^|\s)[—–―]\s?\p{Lu}[^.!?]*$"#, options: .regularExpression) != nil }.count
            if signed > 0, signed * 3 >= lines.count { return true }
        }
        return false
    }

    /// A chapter's text with what is not the story taken out: lines that are only a web address (the stamp of the
    /// site a file came from, put at the foot of every chapter), and what closes the file after the last
    /// sentence, from "THE END" or "COMING SOON" on — the next book's name. A heading in capitals at the top stays: it often
    /// says whose chapter it is.
    static func story(in text: String) -> String {
        var lines = text.components(separatedBy: "\n").filter { line in
            line.range(of: #"^\s*(https?://)?(www\.)?[\p{L}\p{N}-]+(\.[\p{L}\p{N}-]+)*\.(com|org|net|io|co|info|me|uk|us|ca)(/\S*)?\s*$"#,
                       options: [.regularExpression, .caseInsensitive]) == nil
        }
        // from "THE END" or "COMING SOON" on, when only headings follow it: capitals alone may be the plot ("HELP ME")
        func heading(_ line: String) -> Bool {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || (trimmed.count < 80 && !trimmed.contains(where: \.isLowercase)) || closers.contains(trimmed.lowercased())
        }
        var cut = lines.count
        while cut > 1, heading(lines[cut - 1]) { cut -= 1 }
        if let close = lines[cut...].firstIndex(where: { closers.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }) {
            lines = Array(lines[..<close])
        }
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// What the model wrote, made fit to show: no markdown marks, no "Here is the summary:" line, one paragraph, and —
    /// when it ran out of room mid-sentence — ended at its last whole sentence.
    static func polished(_ answer: String) -> String {
        var lines = answer.components(separatedBy: "\n").map { line -> String in
            var line = line.trimmingCharacters(in: .whitespaces)
            line = line.replacingOccurrences(of: #"^(#{1,6}\s+|[-*•]\s+|\d+[.)]\s+)"#, with: "", options: .regularExpression)
            return line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        }.filter { !$0.isEmpty }
        if lines.count > 1, let first = lines.first, first.hasSuffix(":"), first.count < 80 { lines.removeFirst() }
        var text = lines.joined(separator: " ")
        if let last = text.last, !".!?…”\"’')".contains(last), let end = lastSentenceEnd(in: text) {
            let whole = text[..<end]
            if whole.count * 2 >= text.count { text = String(whole) }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A short, steady name for `text` (FNV-1a, 64 bits): what a kept answer is filed under. Not `hashValue`, which
    /// differs from one launch to the next.
    static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// What is kept for a book (`Application Support/Recaps/<book>.json`): each whole chapter's recap; and, filed
    /// under the fingerprint of what the model was asked, the recap of the chapter the reader is in as it was cut at
    /// their place, the few latest "In Short" paragraphs and the latest answers of "Who's This?" — so the same
    /// question at the same place is answered from here, and a changed one is asked again.
    struct Kept: Codable, Equatable {
        var version = StoryRecap.version
        var recaps: [String: String] = [:]
        var partials: [Entry] = []
        var stories: [Entry] = []
        var answers: [Entry] = []

        struct Entry: Codable, Equatable {
            var key: String
            var text: String
        }

        static let partialLimit = 6
        static let storyLimit = 24
        static let answerLimit = 40

        init() {}

        private enum CodingKeys: String, CodingKey { case version, recaps, partials, stories, answers }

        /// Files written before the paragraphs and answers were kept have none of them.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decodeIfPresent(Int.self, forKey: .version) ?? StoryRecap.version
            recaps = try container.decodeIfPresent([String: String].self, forKey: .recaps) ?? [:]
            partials = try container.decodeIfPresent([Entry].self, forKey: .partials) ?? []
            stories = try container.decodeIfPresent([Entry].self, forKey: .stories) ?? []
            answers = try container.decodeIfPresent([Entry].self, forKey: .answers) ?? []
        }

        func partial(for key: String) -> String? { partials.first { $0.key == key }?.text }
        func story(for key: String) -> String? { stories.first { $0.key == key }?.text }
        func answer(for key: String) -> String? { answers.first { $0.key == key }?.text }

        mutating func keepPartial(_ text: String, for key: String) {
            Self.put(Entry(key: key, text: text), into: &partials, limit: Self.partialLimit)
        }

        mutating func forgetPartial(for key: String) { partials.removeAll { $0.key == key } }

        mutating func keepStory(_ text: String, for key: String) {
            Self.put(Entry(key: key, text: text), into: &stories, limit: Self.storyLimit)
        }

        mutating func keepAnswer(_ text: String, for key: String) {
            Self.put(Entry(key: key, text: text), into: &answers, limit: Self.answerLimit)
        }

        /// The latest last; one entry to a key; the oldest go when there are too many.
        private static func put(_ entry: Entry, into list: inout [Entry], limit: Int) {
            list.removeAll { $0.key == entry.key }
            list.append(entry)
            if list.count > limit { list.removeFirst(list.count - limit) }
        }
    }

    /// The recap as text to send on: the book, the story in one paragraph, and each chapter's recap under its name
    /// (what the model would not summarize is left out).
    static func shareText(book: String, story: String?,
                          chapters: [(title: String, summary: String, partial: Bool, declined: Bool)]) -> String {
        var out = "The Story So Far — \(book)"
        if let story = story?.trimmingCharacters(in: .whitespacesAndNewlines), !story.isEmpty { out += "\n\n\(story)" }
        for chapter in chapters where !chapter.declined {
            let summary = chapter.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !summary.isEmpty else { continue }
            let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let heading = title.isEmpty ? "" : (chapter.partial ? "\(title) (so far)" : title) + "\n"
            out += "\n\n\(heading)\(summary)"
        }
        return out
    }

    /// What `summary`'s `ask` throws when the model gave no answer.
    enum Unanswered: Error, Equatable {
        /// More than it can take in one request.
        case tooLong
        /// It would not answer about this text.
        case declined
    }

    /// A chapter in a few sentences, `ask`ing the model (`last`: the request whose answer is the summary, which the
    /// sheet streams): in one request when it fits, else piece by piece and the pieces joined. A piece the model will
    /// not take is tried again in smaller ones and what it will summarize of them is kept, so one scene it balks at
    /// does not cost the whole chapter. Throws `declined` only when it would take none of it.
    static func summary(of text: String, chapter: String, book: String, partial: Bool, narration: Narration? = nil,
                        ask: @escaping @Sendable (_ prompt: String, _ last: Bool) async throws -> String) async throws -> String {
        /// The pieces' summaries in one, or the one there is; nil for none. Too many for one request (a chapter cut
        /// small around what the model refused) are joined in halves and the halves joined.
        func joined(_ parts: [String], last: Bool) async throws -> String? {
            guard parts.count > 1 else { return parts.first }
            do {
                return try await ask(joinPrompt(chapter: chapter, parts: parts, narration: narration), last)
            } catch Unanswered.tooLong where parts.count > 2 {
                let half = parts.count / 2
                let halves = [try await joined(Array(parts[..<half]), last: false),
                              try await joined(Array(parts[half...]), last: false)].compactMap { $0 }
                return try await joined(halves, last: last)
            } catch Unanswered.declined, Unanswered.tooLong {
                return parts.joined(separator: " ")
            }
        }
        func split(_ text: String, limit: Int, last: Bool, before: String? = nil) async throws -> String? {
            var parts: [String] = []
            for piece in pieces(of: text, limit: limit) {
                try Task.checkCancellation()
                // what came just before goes with it, so "she" and "the house" are known for who and what they are
                if let part = try await one(piece, last: false, before: parts.last ?? before) { parts.append(part) }
            }
            return try await joined(parts, last: last)
        }
        func one(_ text: String, last: Bool, before: String? = nil) async throws -> String? {
            do {
                return try await ask(chapterPrompt(book: book, chapter: chapter, text: text, partial: partial, narration: narration,
                                                   before: before), last)
            } catch Unanswered.tooLong where text.count > tooLongFloor {
                // more tokens to the letter than English has (another language, odd text): in halves
                return try await split(text, limit: max(text.count / 2, tooLongFloor), last: last, before: before)
            } catch Unanswered.declined {
                guard text.count > smallestPiece else { return nil }
                return try await split(text, limit: max(text.count / 3, smallestPiece), last: last, before: before)
            }
        }
        let found: String?
        if pieces(of: text).count > 1 {
            found = try await split(text, limit: pieceLength, last: true)
        } else {
            found = try await one(text, last: true)
        }
        guard let found else { throw Unanswered.declined }
        return found
    }

    /// Whether the model's answer is a refusal written out ("I'm sorry, but I can't help with that.") rather than an
    /// answer: a recap or an answer about a book says what happens in it and never starts by speaking of itself.
    static func isRefusal(_ answer: String) -> Bool {
        let start = opening(answer)
        return refusalOpenings.contains { opens(start, with: $0) }
    }

    /// Whether an answer still being written could turn out a refusal: not shown until it is known not to be one.
    static func mayBeRefusal(_ partial: String) -> Bool {
        let start = opening(partial)
        return refusalOpenings.contains { opens(start, with: $0) || $0.hasPrefix(start) }
    }

    /// `text` starts with the words `phrase`, not merely its letters ("as an ai" is not "As an aide").
    private static func opens(_ text: String, with phrase: String) -> Bool {
        guard text.hasPrefix(phrase) else { return false }
        // a phrase that ends in a mark ("sorry,") ends its word itself
        guard let end = phrase.last, end.isLetter || end.isNumber else { return true }
        let next = text.dropFirst(phrase.count).first
        return next.map { !$0.isLetter && !$0.isNumber } ?? true
    }

    private static func opening(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”'‘’*_")))
            .prefix(80).replacingOccurrences(of: "’", with: "'").lowercased()
    }

    private static let refusalOpenings = [
        "i'm sorry", "i am sorry", "sorry,", "sorry but", "i apologize", "i apologise",
        "i can't", "i cannot", "i can not", "i'm unable", "i am unable", "i'm not able", "i am not able",
        "i won't", "i will not", "i must decline", "i'm afraid i", "i am afraid i", "as an ai", "unfortunately, i",
    ]

    // MARK: What the model is told

    static let recapInstructions = """
        You retell parts of a novel for a reader who has just read them and wants to remember what happened. Tell \
        it as a story, not a list: the few events that matter most, in order, who did them and why, and what came \
        of them. Leave out scenery, backstory, passing remarks and small details. Write in the past tense, in the \
        third person, in plain connected sentences, calling each character by the name the text uses. A book told \
        in the first person is told by one of its characters: the narrator is that person, never someone apart \
        from them. Be exact: say who did each thing, and say how people are related (wife, brother, neighbour, \
        friend) only when the text says it. Use only what the text says: add nothing, and never guess at what comes \
        next. Begin with what happened, not with the name of the chapter or the book, and do not comment on the \
        writing. Keep within the length asked. No introduction, heading or bullet points.
        """

    static func chapterPrompt(book: String, chapter: String, text: String, partial: Bool,
                              narration: Narration? = nil, before: String? = nil) -> String {
        let which = partial ? "the part the reader has read so far of \(chapter)" : chapter
        var ask = "What happened in \(which) of “\(book)”?\(told(narration)) Tell what matters in no more than four sentences, under 90 "
            + "words, ending with where things stand at the close of it."
        if let before, !before.isEmpty {
            ask += " This is a later part of the chapter. Before it: \(before) Tell only what happens in the part below."
        }
        // the length is said again after the text: a small model that has just read seven thousand characters of a
        // novel otherwise goes on writing the novel, or forgets how short it was asked to be
        return ask + "\n\n\(text)\n\nRetell what happened above in no more than four sentences, under 90 words."
    }

    static func joinPrompt(chapter: String, parts: [String], narration: Narration? = nil) -> String {
        "These tell, in order, what happened in each part of one chapter, \(chapter).\(told(narration)) Retell the whole chapter as one "
            + "connected account in no more than four sentences, under 90 words, keeping what matters most and how "
            + "one thing led to another.\n\n" + parts.map { "- \($0)" }.joined(separator: "\n")
    }

    /// The request for the story so far from the chapters' recaps. `before` is the story up to the first of them
    /// (`story(book:recaps:narration:ask:)`), when there are more than one request holds; without it, and with too
    /// many, the earliest are dropped.
    static func storyPrompt(book: String, recaps: [(chapter: String, summary: String)], narration: Narration? = nil,
                            before: String? = nil) -> String {
        var lines = recaps.map { "\($0.chapter): \($0.summary)" }
        var dropped = false
        while lines.joined(separator: "\n").count > pieceLength, lines.count > 1 {
            lines.removeFirst()
            dropped = true
        }
        var lead = dropped || before != nil ? "Here are summaries of the latest chapters of “\(book)” the reader has read, in order."
            : "Here are summaries of the chapters of “\(book)” the reader has read, in order."
        lead += told(narration)
        if let before, !before.isEmpty { lead += " The story before these chapters: \(before)" }
        return lead + " Tell the story so far in one paragraph under 170 words: the main threads, how the characters "
            + "got to where they are, and where things stand now. Follow the order of events, weaving together threads "
            + "that run side by side, not chapter by chapter, and keep to what the summaries say."
            + (before == nil ? "" : " Give the earlier story its due, not only these chapters.")
            + "\n\n" + lines.joined(separator: "\n") + "\n\nTell the story so far in one paragraph, under 170 words."
    }

    /// The request that carries the story forward over a run of chapters, for a book with more recaps than one
    /// request holds.
    static func carryPrompt(book: String, recaps: [(chapter: String, summary: String)], narration: Narration? = nil,
                            before: String? = nil) -> String {
        var lead = "Here are summaries of \(before == nil ? "the first" : "the next") chapters of “\(book)”, in order." + told(narration)
        if let before, !before.isEmpty { lead += " The story before these chapters: \(before)" }
        return lead + " Tell the whole story up to the end of these chapters in one paragraph under 150 words: what "
            + "happened, who did it, and where each of the main characters stands. Keep what will matter later, and "
            + "keep to what the summaries say.\n\n" + recaps.map { "\($0.chapter): \($0.summary)" }.joined(separator: "\n")
            + "\n\nTell the story up to here in one paragraph, under 150 words."
    }

    /// The recaps in runs that each fit a request, in order.
    static func runs(of recaps: [(chapter: String, summary: String)], limit: Int = pieceLength - 1_500) -> [[(chapter: String, summary: String)]] {
        var out: [[(chapter: String, summary: String)]] = []
        var size = 0
        for recap in recaps {
            let length = recap.chapter.count + recap.summary.count + 3
            if out.isEmpty || size + length > limit {
                out.append([recap])
                size = length
            } else {
                out[out.count - 1].append(recap)
                size += length
            }
        }
        return out
    }

    /// The story so far from every chapter's recap, however many: in one request when they fit, else carried forward
    /// run by run (`carryPrompt`, each run's story going into the next), so the start of a long book is still in it.
    /// The runs are cut from the start, so those of chapters read long ago are asked the same each time and can be
    /// kept. A run the model will not carry is passed over. `last` marks the request whose answer is the story.
    static func story(book: String, recaps: [(chapter: String, summary: String)], narration: Narration? = nil,
                      ask: @Sendable (_ prompt: String, _ last: Bool) async throws -> String) async throws -> String {
        let runs = runs(of: recaps)
        var before: String?
        for run in runs.dropLast() {
            try Task.checkCancellation()
            do {
                before = try await ask(carryPrompt(book: book, recaps: run, narration: narration, before: before), false)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }
        }
        return try await ask(storyPrompt(book: book, recaps: runs.last ?? [], narration: narration, before: before), true)
    }

    static let whoInstructions = """
        You help a reader remember the people, places and things in a novel they are part way through. Answer only \
        from the passages you are given, which are all the reader has read about it so far: add nothing they do not \
        say, and never guess at what comes later. In three or four plain sentences, in the past tense, say first who \
        or what it is, then what it is to the story: their part in it, how they are tied to the other characters, \
        and the main things they have done or that have happened to them so far. Say how people are related only \
        when a passage says it, and keep each deed with the one who did it. A book told in the first person is told \
        by one of its characters: “I” in a passage is that person, not the one asked about unless they are the \
        same. No introduction, heading or bullet points. If the passages do not make clear what it is, say so in one \
        sentence.
        """

    static func whoPrompt(name: String, book: String, passages: [String], narration: Narration? = nil) -> String {
        var ask = "Who or what is \(name) in “\(book)”, from these passages?"
        // "Maeve", "Fly" and "Maeve Fly" are all the one who tells it
        let asked = Set(name.lowercased().split(separator: " ")), tells = Set((narration?.name ?? "").lowercased().split(separator: " "))
        if !asked.isEmpty, !tells.isEmpty, asked.isSubset(of: tells) || tells.isSubset(of: asked) {
            ask += " \(name) tells the story: “I” in the book is \(name)."
        } else if let teller = narration?.name {
            ask += " The book is told by \(teller): “I” in the passages is \(teller), not \(name)."
        }
        return ask + "\n\n" + passages.map { "- \($0)" }.joined(separator: "\n")
    }

    // MARK: Who tells it

    /// How a book is told, when it is told in the first person: by `name` when the others call the narrator by it
    /// ("Maeve, this is Derek.") or the narrator gives it ("My name is Maeve Fly."). Without it a model writes "the
    /// narrator" and the narrator's name as two people.
    struct Narration: Equatable, Sendable {
        var name: String?
    }

    /// The sentence for a prompt saying who tells the book; empty when it is not told in the first person.
    static func told(_ narration: Narration?) -> String {
        guard let narration else { return "" }
        guard let name = narration.name else { return " It is told in the first person: “I” is one of its characters." }
        return " It is told in the first person by \(name): “I” in it is \(name), so write “\(name)”, never “the narrator”."
    }

    fileprivate static let notVocatives: Set<String> = [
        "yeah", "yes", "no", "well", "okay", "ok", "so", "what", "oh", "sorry", "please", "thanks", "hey", "hi",
        "hello", "look", "listen", "god", "sir", "madam", "mom", "dad", "mum", "mother", "father", "honey", "baby",
        "darling", "man", "dude", "now", "here", "there", "come", "wait", "right", "fine", "good", "sure", "jesus",
    ]

    /// Whether `texts` (what has been read) is told in the first person — "I" outside speech at least once in a hundred
    /// words — and, if it is, the name the others call the narrator by most in speech ("…, Maeve." or "Maeve, …"),
    /// when one stands out. Nil for a book told in the third person.
    static func narration(in texts: [String]) -> Narration? {
        telling(of: [texts.joined(separator: "\n")]).book
    }

    /// Who tells the whole of what has been read (`book`) and each chapter of it (`chapters`, in the same order). A
    /// chapter is judged on its own, so a book whose chapters have different narrators gives each its own; a chapter in
    /// the first person that the others call no one in, or too short to tell, takes the book's narrator — which keeps a
    /// name only when the chapters do not name another.
    struct Telling: Equatable, Sendable {
        var book: Narration?
        var chapters: [Narration?]
    }

    static func telling(of chapters: [String]) -> Telling {
        let whole = Voice(chapters.joined(separator: "\n"))
        let own = chapters.map(Voice.init)
        // a book can have chapters in the first person among others in the third: each is still judged on its own
        guard whole.words >= 200, whole.firstPerson || own.contains(where: { $0.words >= 200 && $0.firstPerson }) else {
            return Telling(book: nil, chapters: chapters.map { _ in nil })
        }
        let names = whole.names
        // only chapters in the first person (or too short to tell, in a book that is) say who "I" is
        let told = own.map { $0.firstPerson || ($0.words < 200 && whole.firstPerson) }
        let picks = zip(own, told).map { voice, told in told ? voice.pick(among: names) : nil }
        let others = Set(picks.compactMap { $0.map(firstName) })
        let telling = Voice(zip(chapters, told).filter(\.1).map(\.0).joined(separator: "\n"))
        var name = telling.pick(among: names)
        if let found = name, others.contains(where: { $0 != firstName(found) }) { name = nil }
        let teller = Narration(name: name)
        let each = zip(told, picks).map { told, pick -> Narration? in
            if let pick { return Narration(name: name.flatMap { firstName($0) == firstName(pick) ? $0 : nil } ?? whole.full[pick] ?? pick) }
            return told ? teller : nil
        }
        return Telling(book: whole.firstPerson ? teller : nil, chapters: each)
    }

    private static func firstName(_ name: String) -> String {
        String(name.split(separator: " ").first ?? Substring(name)).lowercased()
    }

    /// What a stretch of text says about who tells it: how many words lie outside speech and how many of them are "I",
    /// and the names called out in speech (a self-introduction counts three times).
    private struct Voice {
        var words = 0
        var selves = 0
        var called: [String: Int] = [:]
        var full: [String: String] = [:]
        let text: String
        let outside: String

        var firstPerson: Bool { words > 0 && selves * 100 >= words }

        // made once, not for every chapter read
        private static let speech = try? NSRegularExpression(pattern: #"“[^”]*”|"[^"]*""#)
        private static let vocative = try? NSRegularExpression(pattern: #"(?:^[“"]|,\s)(\p{Lu}\p{Ll}+)(?=[,.!?…])"#)
        private static let given = try? NSRegularExpression(
            pattern: #"\b(?:[Mm]y name is|[Cc]all me) (\p{Lu}\p{Ll}+(?: \p{Lu}\p{Ll}+)?)"#)

        init(_ text: String) {
            self.text = text
            let ns = text as NSString
            var outside = ""
            guard let speech = Self.speech, let vocative = Self.vocative, let given = Self.given
            else { self.outside = text; return }
            var at = 0
            var called: [String: Int] = [:]
            speech.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                guard let range = match?.range else { return }
                outside += ns.substring(with: NSRange(location: at, length: range.location - at)) + " "
                let spoken = ns.substring(with: range)
                let inner = spoken as NSString
                vocative.enumerateMatches(in: spoken, range: NSRange(location: 0, length: inner.length)) { hit, _, _ in
                    guard let hit else { return }
                    called[inner.substring(with: hit.range(at: 1)), default: 0] += 1
                }
                at = range.location + range.length
            }
            outside += ns.substring(from: at)
            var full: [String: String] = [:]
            given.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { hit, _, _ in
                guard let hit else { return }
                let name = ns.substring(with: hit.range(at: 1))
                let first = String(name.split(separator: " ")[0])
                called[first, default: 0] += 3
                if name.contains(" ") { full[first] = name }
            }
            let words = outside.split(whereSeparator: \.isWhitespace)
            self.outside = outside
            self.words = words.count
            self.selves = words.filter { $0.hasPrefix("I’") || $0.hasPrefix("I'") || $0.trimmingCharacters(in: .punctuationCharacters) == "I" }.count
            self.called = called
            self.full = full
        }

        /// The names that could be the narrator's: written mid-sentence after a small word or a comma (not "Well" or
        /// "Yeah"), and seldom outside speech, where the narrator is "I" — someone the narrator talks to, or who
        /// introduces themselves, is written about by name all the time ("Kate laughed").
        var names: Set<String> {
            let ns = text as NSString
            let outsideNS = outside as NSString
            return Set(called.sorted { $0.value > $1.value }.prefix(12).filter { name, count in
                guard !StoryRecap.notVocatives.contains(name.lowercased()),
                      let mid = try? NSRegularExpression(pattern: #"[\p{Ll},]\s+"# + NSRegularExpression.escapedPattern(for: name) + #"\b"#),
                      let bare = try? NSRegularExpression(pattern: #"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\b"#)
                else { return false }
                return mid.numberOfMatches(in: text, range: NSRange(location: 0, length: ns.length)) >= 2
                    && bare.numberOfMatches(in: outside, range: NSRange(location: 0, length: outsideNS.length)) <= 2 * count
            }.map(\.key))
        }

        /// The one of `names` called out here at least three times and twice as often as any other, with its whole
        /// name when one was given.
        func pick(among names: Set<String>) -> String? {
            let ranked = called.filter { names.contains($0.key) }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            guard let best = ranked.first, best.value >= 3, best.value >= 2 * (ranked.dropFirst().first?.value ?? 0) else { return nil }
            return full[best.key] ?? best.key
        }
    }

    // MARK: -

    /// Each sentence naming one of `phrases`, with the chapter it is in and — asked for — the sentence after it when
    /// that one names no one of them itself.
    private static func matching(_ phrases: [String], in chapters: [(title: String, text: String)],
                                 context: Bool = false) -> [(chapter: Int, passage: String)] {
        let alternatives = phrases.map { phrase in
            phrase.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\s+"#)
        }
        guard let rx = try? NSRegularExpression(
            pattern: #"(?<![\p{L}\p{N}])(?:"# + alternatives.joined(separator: "|") + #")(?![\p{L}\p{N}])"#,
            options: [.caseInsensitive])
        else { return [] }
        func names(_ sentence: String) -> Bool {
            rx.firstMatch(in: sentence, range: NSRange(location: 0, length: (sentence as NSString).length)) != nil
        }
        func shortened(_ sentence: String, to limit: Int) -> String {
            sentence.count > limit ? String(sentence.prefix(limit - 3)) + "…" : sentence
        }
        var out: [(chapter: Int, passage: String)] = []
        for (index, chapter) in chapters.enumerated() {
            let all = sentences(in: chapter.text)
            for (i, sentence) in all.enumerated() where names(sentence) {
                var passage = "(\(chapter.title)) \(shortened(sentence, to: 320))"
                if context, i + 1 < all.count, !names(all[i + 1]) { passage += " " + shortened(all[i + 1], to: 200) }
                out.append((index, passage))
            }
        }
        return out
    }

    /// The text's sentences, spaces closed up: cut after . ! ? or … (and a closing quote), and at line breaks.
    static func sentences(in text: String) -> [String] {
        var out: [String] = []
        var current = ""
        var previousEnds = false
        for character in text {
            if character.isNewline {
                flush(&current, into: &out)
                previousEnds = false
                continue
            }
            if previousEnds, character.isWhitespace {
                flush(&current, into: &out)
                previousEnds = false
                continue
            }
            current.append(character)
            if ".!?…".contains(character) {
                previousEnds = true
            } else if previousEnds, "\"”’)'".contains(character) {
                previousEnds = true
            } else {
                previousEnds = false
            }
        }
        flush(&current, into: &out)
        return out
    }

    private static func flush(_ current: inout String, into out: inout [String]) {
        let sentence = current.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if !sentence.isEmpty { out.append(sentence) }
        current = ""
    }

    /// Just past the last ". " "! " "? " (or the same before a closing quote) in `text`.
    private static func lastSentenceEnd<S: StringProtocol>(in text: S) -> S.Index? {
        var index = text.endIndex
        while index > text.startIndex {
            let before = text.index(before: index)
            if index < text.endIndex, text[index].isWhitespace, ".!?…\"”’".contains(text[before]) {
                // a quote counts only after a stop
                if "\"”’".contains(text[before]) {
                    guard before > text.startIndex, ".!?…".contains(text[text.index(before: before)]) else {
                        index = before
                        continue
                    }
                }
                return index
            }
            index = before
        }
        return nil
    }
}


/// What "Listen" in The Story So Far says, and whether a voice can say it. Pure, so it is checked on Linux.
enum StoryListen {
    /// A chapter's recap, as the sheet has it.
    struct Chapter: Equatable {
        let id: String
        let title: String
        let summary: String
        /// The chapter the reader is in, cut at their place.
        var partial = false
        /// The model would not summarize it: there is nothing to say.
        var declined = false
    }

    /// One thing said, and the row of the sheet it belongs to (lit while it is).
    struct Block: Equatable, Identifiable {
        let id: String
        let text: String
    }

    /// The row the story in one paragraph is.
    static let storyID = "story"
    /// The row the answer of "Who's This?" is.
    static let whoID = "who"

    /// "Who's This?" as it is said: the name, then what the passages say of them — nothing when there is no answer.
    static func who(name: String, answer: String) -> [Block] {
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let heading = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return [Block(id: whoID, text: heading.isEmpty ? text : "\(endingASentence(heading)) \(text)")]
    }

    /// The recap as it is said: the story in one paragraph, then each chapter's recap under its name. What the model
    /// would not summarize is left out, and a chapter still being read says so.
    static func blocks(story: String?, chapters: [Chapter]) -> [Block] {
        var out: [Block] = []
        if let story = story?.trimmingCharacters(in: .whitespacesAndNewlines), !story.isEmpty {
            out.append(Block(id: storyID, text: story))
        }
        for chapter in chapters where !chapter.declined {
            let summary = chapter.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !summary.isEmpty else { continue }
            let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                out.append(Block(id: chapter.id, text: summary))
                continue
            }
            let heading = chapter.partial ? "\(title), so far" : title
            out.append(Block(id: chapter.id, text: "\(endingASentence(heading)) \(summary)"))
        }
        return out
    }

    /// `heading` as the start of what is said: a full stop after it unless it has some mark already, so a chapter's
    /// name and what happened in it are not one run-on.
    private static func endingASentence(_ heading: String) -> String {
        guard let last = heading.last else { return heading }
        return ".!?:;,".contains(last) ? heading : heading + "."
    }

    /// Whether a voice for `voiceLanguage` can read text in `textLanguage`: the same language, by its first part
    /// ("en-GB", "en_US" and "en" all are "en"). When either is not known the reader's own voice stands.
    static func voiceFits(voiceLanguage: String?, textLanguage: String?) -> Bool {
        guard let voice = base(voiceLanguage), let text = base(textLanguage) else { return true }
        return voice == text
    }

    private static func base(_ tag: String?) -> String? {
        guard let tag, let first = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first else { return nil }
        return first.lowercased()
    }
}
