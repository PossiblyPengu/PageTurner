import Foundation

/// Deciding whether a catalogue record is the book we asked about.
///
/// Every metadata source answers a query it cannot satisfy with whatever it
/// considers closest rather than with nothing, so results have to be checked
/// instead of trusted in order. This is BookMaster's `shared/matching.ts`
/// ported line for line, so a cover chosen here is chosen on exactly the
/// same terms as one chosen there. Pure Foundation so the Linux checks run it.
enum BookMatch {
    /// Reduce a title or a name to the part worth comparing.
    ///
    /// Goodreads titles carry series notes — "Ender's Game (Ender's Saga, #1)" —
    /// that other catalogues do not, and any two sources may differ in accents,
    /// case or punctuation. Stripping all of that leaves words to compare.
    static func fold(_ value: String) -> String {
        var s = withoutMarks(value).lowercased()
        s = replacing(#"\([^)]*\)|\[[^\]]*\]"#, in: s, with: " ")
        // "Pride & Prejudice" is "Pride and Prejudice" under another typesetter.
        s = s.replacingOccurrences(of: "&", with: " and ")
        // Apostrophes are dropped rather than spaced out, so that "Ender's
        // Game" folds to "enders game" and not to "ender s game".
        s = replacing(#"['‘’]"#, in: s, with: "")
        s = replacing(#"[^\p{L}\p{N}]+"#, in: s, with: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// NFD, then the combining marks out — "Alas de ónix" folds beside "onix".
    static func withoutMarks(_ value: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in value.decomposedStringWithCanonicalMapping.unicodeScalars
        where !(0x300 ... 0x36F).contains(Int(scalar.value)) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    private static let wordNumbers: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
    ]

    /// Patterns compiled once: matching and ranking run them for every title of every result, and compiling each
    /// time was most of the cost of a bulk lookup.
    private static let compiledLock = NSLock()
    private static var compiled: [String: NSRegularExpression] = [:]

    static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(options.rawValue)|\(pattern)"
        compiledLock.lock()
        defer { compiledLock.unlock() }
        if let hit = compiled[key] { return hit }
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        compiled[key] = re
        return re
    }

    /// `pattern` replaced in `s` (the template is literal text: no `$` groups are used here).
    static func replacing(_ pattern: String, in s: String, with template: String,
                          options: NSRegularExpression.Options = []) -> String {
        guard let re = regex(pattern, options) else { return s }
        return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    /// The first capture group of `pattern` in `s`, when it matches.
    private static func group(_ pattern: String, in s: String, options: NSRegularExpression.Options = []) -> String? {
        guard let re = regex(pattern, options),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s)
        else { return nil }
        return String(s[r])
    }

    /// Whether `pattern` matches anywhere in `s`.
    static func matches(_ pattern: String, in s: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> Bool {
        guard let re = regex(pattern, options) else { return false }
        return re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Which volume of a series a title refers to, if it says.
    ///
    /// Three shapes turn up: Goodreads' "(Zodiac Academy, #5)", a spelled-out
    /// "Volume Four", and Open Library's habit of ending the title with the
    /// bare number, as in "Zodiac Academy 5".
    static func volumeOf(_ title: String) -> Int? {
        if let hash = group(#"#(\d+)"#, in: title) { return Int(hash) }

        if let vol = group(#"\bvol(?:ume)?\.?\s+(\d+|[a-z]+)\b"#, in: title, options: [.caseInsensitive]) {
            let raw = vol.lowercased()
            if let n = Int(raw) { return n }
            if let n = wordNumbers[raw] { return n }
        }

        let bare = replacing(#"\([^)]*\)"#, in: title, with: " ")
            .trimmingCharacters(in: .whitespaces)
        if let trailing = group(#"\s(\d{1,2})$"#, in: bare) { return Int(trailing) }
        return nil
    }

    /// Whether a candidate is the same volume as the book asked about.
    ///
    /// Series records are the one place a title check is not enough. Open
    /// Library holds a single "Tales from the Gas Station", and it matched all
    /// four volumes on a real shelf — so three of them would have been handed
    /// the wrong artwork with full confidence. A record carrying no number is
    /// taken to be the first volume, which is what it invariably turns out to
    /// be.
    ///
    /// `position` is the candidate's place in its series where the catalogue
    /// says so outright — Hardcover does — rather than in its title. And a book
    /// whose number comes only from Goodreads' series note, under a title of
    /// its own, is matched by that title: "Cursed Fates (Zodiac Academy, #5)" is
    /// the only book called Cursed Fates, and the catalogues file it as plain
    /// "Cursed Fates". That does not hold when the title is the series' own
    /// name, which is the Gas Station case again.
    static func volumesAgree(_ want: String, _ got: String, position: Double? = nil) -> Bool {
        guard let a = volumeOf(want) else { return true }
        if let b = volumeOf(got) { return a == b }
        let placed = position.map(\.isFinite) ?? false
        if placed, position == Double(a) { return true }
        // a position from another series the book also belongs to — Discworld's City Watch against Discworld
        // itself — does not outvote a title of its own
        let bare = bareTitle(want)
        let series = group(#"\(([^,)#]+?)[,\s]*#[\d.]+\)"#, in: want) ?? ""
        if volumeOf(bare) == nil, fold(bare) == fold(got), fold(series) != fold(bare) { return true }
        return !placed && a <= 1
    }

    /// The phrasings worth trying for a title, best first.
    ///
    /// A catalogue is not a search engine: an over-specified title matches
    /// nothing rather than matching loosely. Measured against a real shelf,
    /// asking for "Tales from the Gas Station: Volume One" returned nothing
    /// while "Tales from the Gas Station" returned four records — and a series
    /// volume is often filed under the series name and its number rather than
    /// its own title, which shares no words at all with what Goodreads calls
    /// it.
    static func titleQueries(_ title: String) -> [String] {
        var out: [String] = []
        func add(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty, !out.contains(trimmed) { out.append(trimmed) }
        }

        let bare = bareTitle(title)
        add(bare)
        add(String(bare.split(separator: ":").first ?? ""))
        // Some titles carry the alternative after a comma rather than a colon —
        // "The Hobbit, or There and Back Again" is catalogued as just "The
        // Hobbit".
        add(String(bare.split(separator: ",").first ?? ""))

        if let m = regex(#"\(([^,)#]+?)[,\s]*#([\d.]+)\)"#)?
            .firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let series = Range(m.range(at: 1), in: title),
           let number = Range(m.range(at: 2), in: title) {
            add("\(title[series].trimmingCharacters(in: .whitespaces)) \(title[number])")
        }

        return out
    }

    /// A title with its series note removed, which is what to search on.
    static func bareTitle(_ title: String) -> String {
        let stripped = replacing(#"\s+"#, in: replacing(#"\([^)]*\)"#, in: title, with: " "), with: " ")
            .trimmingCharacters(in: .whitespaces)
        return stripped.isEmpty ? title : stripped
    }

    /// A title up to where its subtitle starts: "Dune" of "Dune: Book One",
    /// "Babel" of "Babel, or The Necessity of Violence".
    static func mainTitle(_ title: String) -> String {
        let plain = replacing(#"\([^)]*\)|\[[^\]]*\]"#, in: title, with: " ")
        guard let re = regex(#"\s*:\s*|\s+[-–—]+\s+|\s*[–—]\s*|\s*--\s*|,\s+(?=or\s)"#, [.caseInsensitive]),
              let m = re.firstMatch(in: plain, range: NSRange(plain.startIndex..., in: plain)),
              let r = Range(m.range, in: plain)
        else { return plain.trimmingCharacters(in: .whitespaces) }
        let head = plain[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
        return head.isEmpty ? plain : head
    }

    /// What an edition adds to a title without making it another book.
    private static let editionWords: Set<String> = [
        "a", "an", "novel", "edition", "anniversary", "illustrated", "deluxe", "special", "collectors", "collector",
        "unabridged", "paperback", "hardcover", "hardback", "ebook", "reprint", "classic", "classics", "revised",
        "expanded", "updated", "international",
    ]

    /// Whether two titles name the same book.
    ///
    /// Editions disagree about subtitles — "Dune" against "Dune: Book One" — so a
    /// title counts when it is the other's main title, the part before the
    /// colon (or the dash, or ", or"). Words simply carried on after it do not:
    /// "It" is not "It Ends with Us", "The Shining" is not "The Shining
    /// Collection", and "The Hobbit" is not "The Hobbit & The Lord of the Rings"
    /// — the three of them found on Hardcover for exactly those searches. The
    /// one run-on allowed is an edition's own description of itself: "Dune
    /// Deluxe Edition", "Circe: A Novel".
    static func titlesMatch(_ want: String, _ got: String) -> Bool {
        let a = fold(want), b = fold(got)
        if a.isEmpty || b.isEmpty { return false }
        if a == b { return true }
        if fold(mainTitle(want)) == b || a == fold(mainTitle(got)) { return true }
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        guard long.hasPrefix(short + " ") else { return false }
        return long.dropFirst(short.count + 1).split(separator: " ").allSatisfy { word in
            editionWords.contains(String(word)) || matches(#"^\d+(st|nd|rd|th)$"#, in: String(word))
        }
    }

    /// Split a credit that names several people into the individual names.
    ///
    /// Open Library returns authors as an array; Apple returns "Caroline
    /// Peckham & Susanne Valenti" in one string, and reading that whole phrase
    /// as a single name puts the surname at "Valenti" and loses the co-author
    /// entirely.
    static func splitAuthors(_ credit: String) -> [String] {
        replacing(#"\s*&\s*|\s+and\s+"#, in: credit, with: "\u{1}", options: [.caseInsensitive])
            .split(separator: "\u{1}")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// A name reduced to a first initial and a surname.
    ///
    /// Enough to let "J.R.R. Tolkien" meet "J. R. R. Tolkien" without keeping a
    /// list of initial spellings, while still separating relatives who write in
    /// the same series — Brian Herbert is not Frank Herbert, and a surname on
    /// its own would happily hand one of them the other's cover.
    private static func nameKey(_ value: String) -> String? {
        let parts = fold(value).split(separator: " ").map(String.init)
        guard let first = parts.first, let last = parts.last else { return nil }
        return "\(first.prefix(1)) \(last)"
    }

    /// Whether any of a record's credited authors is the one we are looking for.
    static func authorsMatch(_ want: String, _ credits: [String]) -> Bool {
        guard let a = nameKey(want) else { return false }
        return credits.contains { credit in
            splitAuthors(credit).contains { nameKey($0) == a }
        }
    }

    /// The people a credit line names. Apple writes "A & B", Hardcover, Google
    /// and Audible "A, B" — but "Herbert, Frank" is one person, surname first,
    /// the way an EPUB's file-as name and a library catalogue write it.
    static func people(_ credit: String) -> [String] {
        let parts = replacing(#"\s*;\s*|\s*&\s*|\s+and\s+"#, in: credit, with: "\u{1}", options: [.caseInsensitive])
            .split(separator: "\u{1}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.flatMap { part -> [String] in
            let pieces = part.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard pieces.count >= 2 else { return [part] }
            if pieces.allSatisfy({ $0.contains(" ") }) { return pieces }
            if pieces.count == 2, !pieces[0].contains(" ") { return ["\(pieces[1]) \(pieces[0])"] }
            return [part]
        }
    }

    /// Whether a credit line names the person (or one of the people) asked for, however each side writes them.
    static func creditsAgree(_ want: String, _ credit: String) -> Bool {
        let got = Set(people(credit).compactMap(nameKey))
        return people(want).contains { nameKey($0).map(got.contains) ?? false }
    }

    // MARK: - Offshoots and translations

    /// Words that mark an omnibus rather than the book itself.
    static let bundle =
        #"\b(box(ed)?[\s-]?set|collection set|books? set|\d+[\s-]books?|omnibus|bundle|trilogy set|series set)\b"#

    /// Study aids and companions that ride on a bestseller's title.
    static let studyAid =
        #"\b(summary|summaries|study guide|analysis|workbook|sparknotes|cliffsnotes|quicklet|movie guide|reader'?s guide|after reading|unofficial)\b"#

    /// What a record says about itself when it is not the book but something made from it, sold beside it or bound
    /// up with it, in families. A family is only held against a record when the book's own title has none of it —
    /// "The Notebook" is a novel, "Circe: Madeline Miller Notebook" is stationery, and a box set asked for may be
    /// listed as "Books 1-7".
    private static let offshoot: [[String]] = [
        // several books in one
        [
            bundle,
            #"\b(books?|volumes?|vols?\.?|parts?)\s*\d+\s*(-|–|—|to|through|and|&)\s*\d+\b"#,
            #"\b(collection|omnibus|anthology|trilogy|duology|quartet|complete series|series collection)\b"#,
        ],
        // written about it
        [
            studyAid,
            #"\b(spark ?notes|cliff'?s? ?notes|conversation starters|discussion (guide|questions)|book club (guide|kit)|lesson plans?|teacher'?s guide|literature guide)\b"#,
            #"\bthe (art|making|science|world|worlds|philosophy|unofficial|official) of\b"#,
        ],
        // sold beside it
        [#"\b(companion|colou?ring|activity book|sticker book|quiz|trivia|puzzles?|cookbook|notebook|journal|planner|calendar)\b"#],
        // retold in another form
        [#"\b(graphic novel|manga|comics?|dramati[sz]ed|full[- ]cast|radio (play|drama)|audio drama|screenplay|novelization|picture book|board book|young readers'? edition|adapted for)\b"#],
        // a taste of it
        [#"\b(sampler|excerpt|sneak peek|preview|first \d+ chapters)\b"#],
        // one half of an audiobook split in two: "Part 1 of 2", "It [1/2]"
        [#"\bpart \d+ of \d+\b"#, #"\b\d{1,2}\s*/\s*\d{1,2}\b"#],
    ]

    /// A title with Goodreads' series note taken out, the rest kept as written.
    private static func plainTitle(_ title: String) -> String {
        withoutMarks(replacing(#"\(([^)]*?)(#\s*[\d.]+|\bbook\s+\d+|\bvol(ume)?\.?\s*\d+)\s*\)"#,
                               in: title, with: " ", options: [.caseInsensitive]))
    }

    /// Whether a record is something made from the book rather than the book: a box set or a two-in-one, a summary,
    /// a graphic novel, a colouring book, half of a split audiobook, or a title that names the book's author in the
    /// third person ("Stieg Larsson's The Girl with the Dragon Tattoo: A Graphic Novel"). The title check lets these
    /// through whenever their main title is the book's own — Hardcover answered "Harry Potter and the Sorcerer's
    /// Stone" with "…: Spark Notes", crediting J.K. Rowling beside SparkNotes, so the author check passed as well.
    static func isOffshoot(_ want: String, author: String, _ got: String) -> Bool {
        let a = plainTitle(want), b = plainTitle(got)
        func has(_ title: String, _ family: [String]) -> Bool { family.contains { matches($0, in: title) } }
        if offshoot.contains(where: { has(b, $0) && !has(a, $0) }) { return true }
        // two titles bound as one: "The Silent Patient / The Maidens"
        if matches(#"\s[/+]\s"#, in: b), !matches(#"\s[/+]\s"#, in: a) { return true }

        let surname = fold(people(author).first ?? "").split(separator: " ").last.map(String.init) ?? ""
        guard surname.count >= 3 else { return false }
        let name = NSRegularExpression.escapedPattern(for: surname)
        let named = #"\b("# + name + #"['’]s|by\s+(\S+\s+){0,3}"# + name + #")\b"#
        return matches(named, in: b.lowercased()) && !matches(named, in: a.lowercased())
    }

    /// A title that says it is a translation: "It (Spanish Edition)", "Verity (Edición en español)", "Onyx Storm –
    /// Deutsche Ausgabe". The title check cannot see these — the bracket folds away and the rest is the English title.
    private static let foreignEdition =
        #"\b((spanish|french|german|italian|portuguese|brazilian|dutch|polish|russian|japanese|chinese|korean|turkish|swedish|norwegian|danish|finnish|czech|hungarian|greek|hebrew|arabic|hindi|catalan|romanian|ukrainian|vietnamese|indonesian|thai)\s+(edition|version|language|translation)|edicion en espanol|en espanol|version espanola|deutsche ausgabe|auf deutsch|edition francaise|en francais|edizione italiana|in italiano|edicao (em )?portugues|em portugues|nederlandse editie|wydanie polskie)\b"#

    /// Words common in English prose and rare elsewhere.
    private static let englishWords: Set<String> = Set((
        "the and of to with his her she he that for from this who their they when into has " +
        "have are were been would which what after about its you your but not by him them " +
        "there out new one").split(separator: " ").map(String.init))

    /// Words common in the languages a translation of an English book is most often in, and rare in English:
    /// Spanish, French, German, Italian, Portuguese, Dutch, the Scandinavian languages and Polish.
    private static let otherWords: Set<String> = Set((
        "el la los las y que del una por con para es su sus se lo como mas pero sobre entre " +
        "cuando muy tambien ya este esta anos vida " +
        "le les et est une des du dans qui sur avec au aux ce cette il elle sont pas ne sa ses " +
        "mais tout etre fait " +
        "der die das und ist nicht ein eine einen einem einer sie mit dem zu auf fur sich " +
        "auch von wird werden sein seine ihr ihre nach wie aus bei oder noch nur uber wenn zum " +
        "zur im vom " +
        "di che gli della delle dei per un non sono nel nella alla lei lui suo sua anche ma " +
        "piu questo " +
        "os da dos uma nao em ele ela seu ao na pelo pela " +
        "het een van en niet dat zijn op voor ook naar maar hij zij haar wordt deze " +
        "och att det som ar pa med av inte har og af til ikke jeg hun han " +
        "sie nie ze jest jak dla jego jej przez oraz").split(separator: " ").map(String.init))

    private static func count(_ pattern: String, in s: String) -> Int {
        regex(pattern)?.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s)) ?? 0
    }

    /// Whether a passage is plainly not in English: mostly in a script other than Latin, or prose whose common words
    /// are another language's. Too short to tell is not foreign.
    static func looksForeign(_ text: String?) -> Bool {
        let plain = replacing("<[^>]*>", in: text ?? "", with: " ")
        let letters = count(#"\p{L}"#, in: plain)
        if letters >= 10, Double(count(#"\p{Latin}"#, in: plain)) / Double(letters) < 0.5 { return true }
        let words = fold(plain).split(separator: " ").map(String.init)
        guard words.count >= 8 else { return false }
        var english = 0, other = 0
        for word in words {
            if englishWords.contains(word) { english += 1 } else if otherWords.contains(word) { other += 1 }
        }
        return other >= 3 && Double(other) / Double(words.count) >= 0.12 && other > english * 2
    }

    /// Whether a record is a translation: its catalogue says so, its title says so, or its blurb is in another
    /// language. Both readers read in English, and a German blurb or a Spanish jacket on an English book is the
    /// language mix-up readers keep reporting.
    static func isForeign(title: String, description: String? = nil, language: String? = nil) -> Bool {
        let code = (language ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if !code.isEmpty, !matches(#"^(en|eng|english)([-_].*)?$"#, in: code) { return true }
        if matches(foreignEdition, in: plainTitle(title).lowercased()) { return true }
        return looksForeign(title) || looksForeign(description)
    }

    /// Whether a catalogue record is the book asked about: the same title and author, the same volume of a run, the
    /// book itself and not something made from it, and in English — BookMaster's `sameBook`. `authors` are the
    /// record's credit lines; `phrase` is the title as it was searched for, when a shorter phrasing found the record.
    static func sameBook(title: String, author: String, foundTitle: String, authors: [String],
                         position: Double? = nil, description: String? = nil, language: String? = nil,
                         phrase: String? = nil) -> Bool {
        titlesMatch(phrase ?? bareTitle(title), foundTitle)
            && authors.contains { creditsAgree(author, $0) }
            && volumesAgree(title, foundTitle, position: position)
            && !isOffshoot(title, author: author, foundTitle)
            && !isForeign(title: foundTitle, description: description, language: language)
    }
}
