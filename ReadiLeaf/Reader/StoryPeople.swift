import Foundation
import NaturalLanguage

/// "People So Far": the people named in what has been read, found on the phone by NaturalLanguage's name tagger (no
/// model needed, nothing sent anywhere) and ranked by `StoryRecap.people`. Each opens Who's This?.
/// A tagger is not a reader: it sometimes lists a place and misses a name (one that follows a title, "Captain Ahab",
/// is added by `StoryRecap.titledNames`), and for a language it has no names for it finds none — then the row is
/// simply not shown.
enum StoryPeople {
    /// The most text looked through, and the most from one chapter: a long book's names recur, and the tagger takes a
    /// second or two for every few hundred thousand letters. Every chapter gets an even share of it, so a character
    /// named only early in a long book is still found — the latest chapters alone used to take the whole budget.
    private static let totalLimit = 500_000
    private static let chapterLimit = 30_000

    /// `limit` is the most chips the row lists — 0 (the default) for everyone found: ten of them left the rest of a
    /// book's cast out of the row, as did every character named only once.
    static func find(in chapters: [StoryChapter], limit: Int = 0) async -> [StoryRecap.Person] {
        let texts = chapters.map(\.text)
        return await Task.detached(priority: .utility) {
            let people = StoryRecap.people(in: names(in: texts), limit: limit)
            #if DEBUG
            NSLog("PTPeople %d chapters -> %@", texts.count, people.map { "\($0.name)×\($0.mentions)/\($0.chapters)" }.joined(separator: ", "))
            #endif
            return people
        }.value
    }

    /// The personal names found in each chapter's text — an even share of the budget each, so every chapter read is
    /// looked through, however many there are.
    private static func names(in texts: [String]) -> [[String]] {
        guard !texts.isEmpty else { return [] }
        let share = min(chapterLimit, max(totalLimit / texts.count, 1))
        return texts.map { $0.isEmpty ? [] : tagged(String($0.prefix(share))) }
    }

    private static func tagged(_ text: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var found: [String] = []
        tagger.enumerateTags(in: text.startIndex ..< text.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .omitOther, .joinNames]) { tag, range in
            if tag == .personalName { found.append(String(text[range])) }
            return true
        }
        // a name the tagger missed but a title gives away ("Captain Ahab"): every time it is named counts
        let known = Set(found.compactMap(StoryRecap.cleanName))
        for (name, count) in StoryRecap.titledNames(in: text) where !known.contains(name) {
            found.append(contentsOf: repeatElement(name, count: count))
        }
        return found
    }

    #if DEBUG
    /// A few chapters of made-up prose, for the simulator run: the seeded book repeats three paragraphs and names no one.
    static let debugChapters: [StoryChapter] = [
        ("Loomings", "Call me Ishmael. Some years ago I thought I would sail about a little. I went to the Spouter-Inn, where Peter Coffin kept the house. Queequeg had not yet come in, and Ishmael waited by the fire."),
        ("The Counterpane", "Ishmael woke to find Queequeg’s arm thrown over him. Queequeg dressed slowly, and Ishmael watched him. Queequeg smiled, and Ishmael began to like the harpooner."),
        ("Wheelbarrow", "Queequeg took Ishmael to Nantucket. Captain Peleg and Captain Bildad owned the Pequod. Peleg asked Ishmael what he knew of whaling, and Bildad asked about his soul."),
        ("The Ship", "Captain Ahab had not yet been seen. Starbuck, the chief mate, spoke of him with care. Stubb laughed at Starbuck, and Queequeg sharpened his harpoon. Ahab kept to his cabin."),
        ("The Quarter-Deck", "Ahab came on deck at last. Starbuck and Stubb stood by. Ahab nailed a gold doubloon to the mast, and Queequeg watched the sea. Ishmael listened to Ahab."),
    ].enumerated().map { StoryChapter(href: "debug-\($0.offset)", title: $0.element.0, text: $0.element.1, partial: $0.offset == 4) }
    #endif
}
