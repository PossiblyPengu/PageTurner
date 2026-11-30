import Foundation

/// What the on-device model is given for "The Story So Far" and "Who's This?" (`StoryRecap`): never past the
/// reader's place, in pieces it can take.
func runStoryRecapChecks() {
    section("Story so far and who's this")
    let text = "Paul woke early. The house was quiet! Jessica watched him? He said nothing. Then the duke came."
    let half = StoryRecap.upTo(0.5, of: text)
    check("cut at the reader's place, after the last whole sentence", half == "Paul woke early. The house was quiet!", half)
    check("all of it at the end, none at the start", StoryRecap.upTo(1, of: text) == text && StoryRecap.upTo(0, of: text) == "")
    let quoted = StoryRecap.upTo(0.6, of: "“Go now.” She went. And then the night fell over them all.")
    check("a closing quote stays with its sentence", quoted == "“Go now.” She went.", quoted)

    let paragraphs = (1 ... 30).map { "Paragraph \($0) " + String(repeating: "word ", count: 60) }.joined(separator: "\n\n")
    let pieces = StoryRecap.pieces(of: paragraphs, limit: 2_000)
    check("pieces no longer than asked", pieces.allSatisfy { $0.count <= 2_000 }, "\(pieces.map(\.count))")
    check("cut between paragraphs", pieces.dropLast().allSatisfy { $0.hasSuffix("word") } && pieces.count > 1)
    check("nothing lost", pieces.joined(separator: " ").split(separator: " ").count == paragraphs.split(whereSeparator: \.isWhitespace).count)
    let unbroken = String(repeating: "a", count: 5_000)
    check("text with nowhere to cut is still cut", StoryRecap.pieces(of: unbroken, limit: 2_000).map(\.count) == [2_000, 2_000, 1_000])
    check("a short text is one piece", StoryRecap.pieces(of: "Short.") == ["Short."])

    let chapters = [
        (title: "One", text: "Ned Stark rode north. The wolves howled. Ned was tired."),
        (title: "Two", text: "Arya asked about Ned. Nedra smiled. The king rode south."),
    ]
    let ned = StoryRecap.mentions(of: "Ned", in: chapters)
    check("the sentences that name them, with their chapter", ned == ["(One) Ned Stark rode north.", "(One) Ned was tired.", "(Two) Arya asked about Ned."],
          ned.joined(separator: " | "))
    let full = StoryRecap.mentions(of: "Ned Stark", in: chapters)
    check("a full name met once is looked for by its words too", full.count == 3, full.joined(separator: " | "))
    check("not inside another name", !ned.contains { $0.contains("Nedra") })
    let many = (1 ... 50).map { (title: "C\($0)", text: "Ned did thing \($0).") }
    let picked = StoryRecap.mentions(of: "Ned", in: many, limit: 9)
    check("the first few and then the latest", picked.count == 9 && picked.first == "(C1) Ned did thing 1." && picked.last == "(C50) Ned did thing 50."
          && picked[3] == "(C45) Ned did thing 45.", picked.joined(separator: " | "))

    let recaps = (1 ... 40).map { (chapter: "Chapter \($0)", summary: String(repeating: "Things happened. ", count: 20)) }
    let story = StoryRecap.storyPrompt(book: "Dune", recaps: recaps)
    check("too many recaps for one request: the latest are kept", story.contains("Chapter 40:") && !story.contains("Chapter 1:")
          && story.contains("latest chapters") && story.count < StoryRecap.pieceLength + 400)
    check("a few recaps go whole", StoryRecap.storyPrompt(book: "Dune", recaps: Array(recaps.prefix(2))).contains("Chapter 1:"))
    check("sentences, spaces closed up", StoryRecap.sentences(in: "One.  Two!\nThree   four? “Five.” Six") == ["One.", "Two!", "Three four?", "“Five.”", "Six"],
          StoryRecap.sentences(in: "One.  Two!\nThree   four? “Five.” Six").joined(separator: "|"))

    section("Who's this: where they were met, what the model is given")
    let book = [
        (title: "One", text: "Queequeg sat down. He was tattooed from head to foot. The fire burned. Queequeg smiled."),
        (title: "Two", text: "Ishmael slept. Then Queequeg woke."),
    ]
    let found = StoryRecap.found("Queequeg", in: book)
    check("a mention comes with the sentence after it, when that one names no one",
          found.passages == ["(One) Queequeg sat down. He was tattooed from head to foot.", "(One) Queequeg smiled.", "(Two) Then Queequeg woke."],
          found.passages.joined(separator: " | "))
    check("…and none of it with the old call",
          StoryRecap.mentions(of: "Queequeg", in: book) == ["(One) Queequeg sat down.", "(One) Queequeg smiled.", "(Two) Then Queequeg woke."])
    check("counted from every sentence: how many, in how many chapters, first and last",
          found.total == 3 && found.chapters == 2 && found.first == "One" && found.last == "Two", "\(found)")
    check("the trail says where they were first met and last seen",
          found.trail == "First met in One · last seen in Two · named 3 times", found.trail ?? "nil")
    check("named in one chapter only", StoryRecap.found("Ishmael", in: book).trail == "Named once, in Two"
          && StoryRecap.found("Queequeg", in: [book[0]]).trail == "Named twice, in One")
    check("no one named, no trail", StoryRecap.found("Ahab", in: book).trail == nil && StoryRecap.found("", in: book).trail == nil)
    let long = (1 ... 40).map { (title: "C\($0)", text: "Ned did thing \($0) in a long and winding way that takes up room in the window.") }
    let fitted = StoryRecap.found("Ned", in: long, limit: 30, context: true, budget: 1_000)
    check("the passages fit what the model can take, the first and the latest kept",
          fitted.passages.reduce(0) { $0 + $1.count } <= 1_000 && fitted.passages.first?.hasPrefix("(C1) ") == true
              && fitted.passages.last?.hasPrefix("(C40) ") == true && fitted.total == 40 && fitted.chapters == 40,
          "\(fitted.passages.count) passages, \(fitted.passages.reduce(0) { $0 + $1.count }) letters")
    check("it asks about places and things too", StoryRecap.whoPrompt(name: "the Pequod", book: "Moby-Dick", passages: ["(One) The Pequod sailed."])
          .hasPrefix("Who or what is the Pequod") && StoryRecap.whoInstructions.contains("places"))

    section("Story so far: people in it")
    let tagged = [
        ["Queequeg", "Ishmael", "Captain Ahab", "Queequeg"],
        ["Ahab’s", "Ahab", "Queequeg", "Ishmael", "Starbuck", "Mr. Starbuck", "Mr. Stubb"],
        ["Ned Stark", "Ned", "Ned", "Sansa Stark", "Stark", "Stark", "Chapter", "God"],
    ]
    let people = StoryRecap.people(in: tagged)
    check("the people most named, most first, a title and a possessive taken off",
          people.map(\.name) == ["Ahab", "Ned", "Queequeg", "Ishmael", "Starbuck", "Stark"], people.map(\.name).joined(separator: ","))
    check("counted with their chapters", people.first { $0.name == "Queequeg" }.map { ($0.mentions, $0.chapters) } ?? (0, 0) == (3, 2)
          && people.first { $0.name == "Ahab" }.map { ($0.mentions, $0.chapters) } ?? (0, 0) == (3, 2))
    check("a first name and the full name are one person, shown as the form used most",
          people.first { $0.name == "Ned" }?.mentions == 3 && !people.contains { $0.name == "Ned Stark" })
    check("a surname two names share is left alone; one named once is not listed",
          people.contains { $0.name == "Stark" } && !people.contains { $0.name == "Stubb" } && !people.contains { $0.name == "Sansa Stark" })
    check("not a chapter or a god", !people.contains { ["Chapter", "God"].contains($0.name) })
    let crowd = (1 ... 30).map { ["Person\(String(UnicodeScalar(64 + $0)!))", "Person\(String(UnicodeScalar(64 + $0)!))"] }
    check("at most ten", StoryRecap.people(in: crowd).count == 10 && StoryRecap.people(in: crowd, limit: 3).count == 3)
    check("nothing tagged, no one", StoryRecap.people(in: []).isEmpty && StoryRecap.people(in: [[], []]).isEmpty)
    check("a name made clean: possessive, title, particles",
          StoryRecap.cleanName("Captain Ahab’s") == "Ahab" && StoryRecap.cleanName("Mr. Darcy") == "Darcy"
              && StoryRecap.cleanName("Ludwig van Beethoven") == "Ludwig van Beethoven" && StoryRecap.cleanName("Jean-Luc Picard") == "Jean-Luc Picard"
              && StoryRecap.cleanName("O'Brien") == "O'Brien")
    check("…and what is not one is refused",
          StoryRecap.cleanName("the whale") == nil && StoryRecap.cleanName("A") == nil && StoryRecap.cleanName("Captain") == nil
              && StoryRecap.cleanName("One Two Three Four Five") == nil && StoryRecap.cleanName("Mr. ") == nil && StoryRecap.cleanName("") == nil)

    let titled = StoryRecap.titledNames(in: "Captain Ahab had not yet been seen. Ahab kept to his cabin. Mrs. Bennet sighed; Bennet was tired. The captain waved to captain Smith. Dr. Watson and Holmes. She went to St. Louis. Mr. Fitzwilliam Darcy bowed. Captain Hook’s hook, and Hook.")
    check("a name that follows a title is a person, counted wherever it is named",
          titled["Ahab"] == 2 && titled["Bennet"] == 2 && titled["Watson"] == 1 && titled["Hook"] == 2 && titled["Fitzwilliam Darcy"] == 1, "\(titled)")
    check("…and a title in lower case, a saint's, or no title at all is not",
          titled["Smith"] == nil && titled["Louis"] == nil && titled["Holmes"] == nil && titled.count == 5, "\(titled)")
    check("no text, no titled names", StoryRecap.titledNames(in: "").isEmpty && StoryRecap.titledNames(in: "No one here.").isEmpty)

    section("Story so far: front matter, what is kept, sharing")
    check("a contents page, a dedication, the copyright page and a title page are not the story",
          ["Contents", "Table of Contents", "Copyright Page", "Title Page", "Dedication", "Map of Westeros", "Praise for the Novel", "Also by Frank Herbert",
           "Epigraph", "Cast of Characters"].allSatisfy { StoryRecap.isFrontMatter(title: $0, text: String(repeating: "x ", count: 800)) })
    check("a chapter is, whatever it is called",
          !["Chapter 1", "Prologue", "The Index Card", "The Dedication of the Temple", "Loomings", "Section 4"].contains {
              StoryRecap.isFrontMatter(title: $0, text: String(repeating: "x ", count: 800))
          })
    check("a short page that says all rights reserved is, whatever it is called",
          StoryRecap.isFrontMatter(title: "Section 2", text: "Copyright © 2020. All rights reserved. ISBN 978-0-00-000000-0.")
              && !StoryRecap.isFrontMatter(title: "Section 2", text: String(repeating: "All rights reserved, said the king. ", count: 60)))
    check("a fingerprint is the same each time and differs by text",
          StoryRecap.fingerprint("a") == "af63dc4c8601ec8c" && StoryRecap.fingerprint("") == "cbf29ce484222325"
              && StoryRecap.fingerprint("ab") != StoryRecap.fingerprint("ba"))
    var kept = StoryRecap.Kept()
    kept.recaps["c1"] = "He went to sea."
    for i in 1 ... 8 { kept.keepStory("story \(i)", for: "k\(i)") }
    check("the latest six paragraphs are kept", kept.stories.count == 6 && kept.story(for: "k1") == nil && kept.story(for: "k3") == "story 3"
          && kept.story(for: "k8") == "story 8")
    kept.keepStory("again", for: "k3")
    check("a paragraph made again replaces the one before and is the latest",
          kept.stories.count == 6 && kept.story(for: "k3") == "again" && kept.stories.last?.key == "k3")
    for i in 1 ... 45 { kept.keepAnswer("a\(i)", for: "w\(i)") }
    check("the latest forty answers are kept", kept.answers.count == 40 && kept.answer(for: "w5") == nil && kept.answer(for: "w6") == "a6")
    for i in 1 ... 8 { kept.keepPartial("part \(i)", for: "p\(i)") }
    kept.forgetPartial(for: "p8")
    check("the latest six recaps of a chapter being read are kept, and one can be forgotten",
          kept.partials.count == 5 && kept.partial(for: "p2") == nil && kept.partial(for: "p3") == "part 3" && kept.partial(for: "p8") == nil)
    let again = (try? JSONDecoder().decode(StoryRecap.Kept.self, from: JSONEncoder().encode(kept)))
    check("what is kept comes back as it was", again == kept)
    let old = (try? JSONDecoder().decode(StoryRecap.Kept.self, from: Data(#"{"version":1,"recaps":{"a":"b"}}"#.utf8)))
    check("a file written before paragraphs and answers were kept still reads",
          old?.recaps == ["a": "b"] && old?.partials.isEmpty == true && old?.stories.isEmpty == true && old?.answers.isEmpty == true
              && old?.version == 1)
    let share = StoryRecap.shareText(book: "Moby-Dick", story: " A whaler's tale. ", chapters: [
        (title: "Chapter 1", summary: "He goes to sea.", partial: false, declined: false),
        (title: "Chapter 2", summary: "—", partial: false, declined: true),
        (title: "Chapter 3", summary: "He meets Queequeg.", partial: true, declined: false),
        (title: "", summary: "A chapter with no name.", partial: false, declined: false),
    ])
    check("the recap as text to share", share == "The Story So Far — Moby-Dick\n\nA whaler's tale.\n\nChapter 1\nHe goes to sea.\n\nChapter 3 (so far)\nHe meets Queequeg.\n\nA chapter with no name.", share)

    section("Story so far: listening")
    let one = StoryListen.blocks(story: "  A whaler's tale begins.  ", chapters: [
        .init(id: "c1", title: "Chapter 1", summary: "Ishmael goes to sea."),
        .init(id: "c2", title: "The Carpet-Bag", summary: "He meets Queequeg.", partial: true),
        .init(id: "c3", title: "Chapter 3", summary: "—", declined: true),
        .init(id: "c4", title: "Chapter 4", summary: "   "),
        .init(id: "c5", title: "", summary: "A chapter with no name."),
        .init(id: "c6", title: "Why?", summary: "A question first."),
    ])
    check("the story first, trimmed, then each chapter under its name",
          one.first == .init(id: StoryListen.storyID, text: "A whaler's tale begins.")
              && one[1] == .init(id: "c1", text: "Chapter 1. Ishmael goes to sea."), "\(one)")
    check("a chapter being read says so", one[2].text == "The Carpet-Bag, so far. He meets Queequeg.", one[2].text)
    check("what the model would not summarize, and an empty recap, are not said",
          !one.contains { $0.id == "c3" || $0.id == "c4" }, "\(one.map(\.id))")
    check("a chapter with no name is said without one, and a name with its mark keeps it",
          one.first { $0.id == "c5" }?.text == "A chapter with no name."
              && one.first { $0.id == "c6" }?.text == "Why? A question first.")
    check("nothing to say is no blocks", StoryListen.blocks(story: nil, chapters: []).isEmpty
              && StoryListen.blocks(story: "  ", chapters: []).isEmpty)
    check("a voice fits text in its own language, whatever the region or the spelling of the tag",
          StoryListen.voiceFits(voiceLanguage: "en-GB", textLanguage: "en")
              && StoryListen.voiceFits(voiceLanguage: "en_US", textLanguage: "en-AU")
              && StoryListen.voiceFits(voiceLanguage: "FR", textLanguage: "fr-CA"))
    check("…and not text in another", !StoryListen.voiceFits(voiceLanguage: "fr-FR", textLanguage: "en")
              && !StoryListen.voiceFits(voiceLanguage: "de", textLanguage: "en-US"))
    check("when a language is not known the reader's voice stands",
          StoryListen.voiceFits(voiceLanguage: nil, textLanguage: "en") && StoryListen.voiceFits(voiceLanguage: "en", textLanguage: nil)
              && StoryListen.voiceFits(voiceLanguage: "", textLanguage: "en"))
    let who = StoryListen.who(name: "Queequeg", answer: "  A harpooner from the South Seas.  ")
    check("who's this is said as the name, then the answer",
          who == [.init(id: StoryListen.whoID, text: "Queequeg. A harpooner from the South Seas.")], "\(who)")
    check("…with no answer, nothing; with no name, the answer alone; a name's own mark is kept",
          StoryListen.who(name: "Queequeg", answer: " ").isEmpty
              && StoryListen.who(name: " ", answer: "A harpooner.").first?.text == "A harpooner."
              && StoryListen.who(name: "Who is she?", answer: "Unknown.").first?.text == "Who is she? Unknown.")
}
