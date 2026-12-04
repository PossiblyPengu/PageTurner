import Foundation

/// What the on-device model is given for "The Story So Far" and "Who's This?" (`StoryRecap`): never past the
/// reader's place, in pieces it can take.
func runStoryRecapChecks() async {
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

    section("Story so far: who tells it")
    let mine = String(repeating: "I walked to the park and I sat down. Then I went home, and I slept. ", count: 30)
        + "Kate waved at me. “Maeve, this is Derek.” She grinned. “Don’t mind her, Maeve.” “Well, Maeve, we should go.” "
        + "I told Derek that Kate was late, and Kate laughed. “Yeah, Kate.” Derek looked at Maeve. Kate and Maeve left."
    check("a book told by its heroine is told by her, named as the others call her",
          StoryRecap.narration(in: [mine]) == StoryRecap.Narration(name: "Maeve"), "\(String(describing: StoryRecap.narration(in: [mine])))")
    check("“my name is” gives the whole name",
          StoryRecap.narration(in: [mine + " My name is Maeve Fly. Kate called to Maeve again."])?.name == "Maeve Fly")
    let theirs = String(repeating: "David walked to the beach and he sat down. “I am tired,” he said. Claire laughed. ", count: 30)
    check("a book told in the third person has no narrator, though they say “I”", StoryRecap.narration(in: [theirs]) == nil)
    check("first person with no name the others use: told so, unnamed",
          StoryRecap.narration(in: [mine.components(separatedBy: "Kate waved")[0]]) == StoryRecap.Narration(name: nil))
    let watson = String(repeating: "I followed Holmes to the door. Holmes knocked, and I waited. Holmes smiled. “Holmes, look,” I said. ", count: 20)
    check("someone the narrator talks to, and the book names all the time, is not the narrator",
          StoryRecap.narration(in: [watson]) == StoryRecap.Narration(name: nil), "\(String(describing: StoryRecap.narration(in: [watson])))")
    let introduced = String(repeating: "I sat at the bar. Then I drank, and I left. ", count: 30)
        + "“My name is Derek,” he said. Derek smiled. Derek left. Derek came back. Derek sat."
    check("…nor someone else who gives their name", StoryRecap.narration(in: [introduced])?.name == nil)
    let alternating = StoryRecap.telling(of: [mine, mine.replacingOccurrences(of: "Maeve", with: "Rosa")])
    check("chapters told by two narrators: each chapter its own, the book no one's name",
          alternating.chapters == [StoryRecap.Narration(name: "Maeve"), StoryRecap.Narration(name: "Rosa")] && alternating.book == StoryRecap.Narration(name: nil), "\(alternating)")
    let single = StoryRecap.telling(of: [mine, String(repeating: "I ran. ", count: 40), theirs])
    check("one narrator: a first-person chapter that names no one is theirs; a third-person one is no one's",
          single.chapters == [StoryRecap.Narration(name: "Maeve"), StoryRecap.Narration(name: "Maeve"), nil] && single.book == StoryRecap.Narration(name: "Maeve"), "\(single)")
    let mixed = StoryRecap.telling(of: Array(repeating: theirs, count: 30) + [mine])
    check("a first-person chapter among many in the third person still has its narrator",
          mixed.chapters.last == StoryRecap.Narration(name: "Maeve") && mixed.chapters.dropLast().allSatisfy { $0 == nil }
              && mixed.book == nil, "\(mixed.book.debugDescription) \(mixed.chapters.last.debugDescription)")
    let calledInThird = String(repeating: "David walked to the beach and he sat down. “Claire, wait,” he said. Claire laughed. ", count: 20)
    let unnamedMine = mine.components(separatedBy: "Kate waved")[0]
    let apart = StoryRecap.telling(of: Array(repeating: theirs, count: 30) + [calledInThird, unnamedMine])
    check("a name called in a third-person chapter names no narrator, there or in the first-person chapter",
          apart.chapters.dropLast().allSatisfy { $0 == nil } && apart.chapters.last == StoryRecap.Narration(name: nil), "\(apart.chapters.suffix(2))")
    check("the prompts say who “I” is",
          StoryRecap.chapterPrompt(book: "B", chapter: "One", text: "x", partial: false, narration: .init(name: "Maeve"))
              .contains("told in the first person by Maeve") && StoryRecap.chapterPrompt(book: "B", chapter: "One", text: "x", partial: false)
              .contains("first person") == false
          && StoryRecap.storyPrompt(book: "B", recaps: [(chapter: "One", summary: "s")], narration: .init(name: "Maeve")).contains("never “the narrator”"))
    check("asked about the narrator, the model is told it is them",
          StoryRecap.whoPrompt(name: "Maeve Fly", book: "B", passages: ["(One) Maeve."], narration: .init(name: "Maeve")).contains("Maeve Fly tells the story")
          && !StoryRecap.whoPrompt(name: "Kate", book: "B", passages: ["(One) Kate."], narration: .init(name: "Maeve")).contains("tells the story"))

    section("Story so far: people in it")
    let tagged = [
        ["Queequeg", "Ishmael", "Captain Ahab", "Queequeg"],
        ["Ahab’s", "Ahab", "Queequeg", "Ishmael", "Starbuck", "Mr. Starbuck", "Mr. Stubb"],
        ["Ned Stark", "Ned", "Ned", "Sansa Stark", "Stark", "Stark", "Chapter", "God"],
    ]
    let people = StoryRecap.people(in: tagged)
    check("the people most named, most first, a title and a possessive taken off",
          people.map(\.name) == ["Ahab", "Ned", "Queequeg", "Ishmael", "Starbuck", "Stark", "Sansa Stark", "Stubb"],
          people.map(\.name).joined(separator: ","))
    check("counted with their chapters", people.first { $0.name == "Queequeg" }.map { ($0.mentions, $0.chapters) } ?? (0, 0) == (3, 2)
          && people.first { $0.name == "Ahab" }.map { ($0.mentions, $0.chapters) } ?? (0, 0) == (3, 2))
    check("a first name and the full name are one person, shown as the form used most",
          people.first { $0.name == "Ned" }?.mentions == 3 && !people.contains { $0.name == "Ned Stark" })
    check("a surname two names share is left alone, and one named once is a person too",
          people.contains { $0.name == "Stark" } && people.contains { $0.name == "Stubb" }
              && people.contains { $0.name == "Sansa Stark" })
    check("not a chapter or a god", !people.contains { ["Chapter", "God"].contains($0.name) })
    // a letter each: past Z the fixture's own "Person[" and "Person^" would clean to one name and count 26, not 30
    func person(_ n: Int) -> String { "Person" + String(UnicodeScalar(64 + n)!) }
    let crowd = (1 ... 26).map { [person($0), person($0)] }
    check("everyone found is listed, and a limit cuts the list",
          StoryRecap.people(in: crowd).count == 26 && StoryRecap.people(in: crowd, limit: 3).count == 3)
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
    check("a copyright notice, epigraphs, a publisher's page and a note are not the story either",
          ["Copyright Notice", "Epigraphs", "Author’s Note", "Foreword", "Content Warning"].allSatisfy {
              StoryRecap.isFrontMatter(title: $0, text: String(repeating: "x ", count: 800))
          } && StoryRecap.isFrontMatter(title: "Maeve Fly", text: "Begin Reading\nTable of Contents\nThank you for buying this ebook.")
              && StoryRecap.isFrontMatter(title: "Section 4", text: "I am a sick man, I am a spiteful man.\n—Fyodor Dostoyevsky, Notes from Underground")
              && StoryRecap.isFrontMatter(title: "Section 62", text: "CONTENTS\n\nTitle Page\nChaper I\nChaper II")
              && StoryRecap.isFrontMatter(title: "72", text: "About the Author\n\nBorn in Portsmouth, England, he lives by the sea.")
              && !StoryRecap.isFrontMatter(title: "9", text: "ZOE\n\n“Keep running!” Zoe pulled on her arm.")
              && !StoryRecap.isFrontMatter(title: "XLI", text: "Silence.")
              && !StoryRecap.isFrontMatter(title: "Section 4", text: "He ran—Peter did—down the hill. Then he stopped. “Who is it?” he said."))
    check("a site's stamp and what closes the file in capitals are not the story; a heading at the top is",
          StoryRecap.story(in: "ZOE\n\n“Stop!” Zoe ran.\n\nShe waited her turn.\n\nCOMING SOON\n\nSODOM\n\nOceanofPDF.com") == "ZOE\n\n“Stop!” Zoe ran.\n\nShe waited her turn."
              && StoryRecap.story(in: "He ran.\nwww.example.org/books\n“NO!”") == "He ran.\n“NO!”"
              && StoryRecap.story(in: "PART ONE") == "PART ONE" && StoryRecap.story(in: "") == ""
              && StoryRecap.story(in: "The screen lit up.\n\nHELP ME") == "The screen lit up.\n\nHELP ME"
              && StoryRecap.story(in: "She waited.\n\nComing Soon\n\nSODOM") == "She waited."
              && StoryRecap.isFrontMatter(title: "Section 2", text: "Maeve Fly\nTable of Contents\nChaper I\nChaper II")
              && !StoryRecap.isFrontMatter(title: "Chapter 4", text: "FOUR\nInterview with the Witness\nHe sat down and began to talk.")
              && !StoryRecap.isFrontMatter(title: "Chapter 9", text: "“Did you sign up for it?” she said. He had not.")
              && StoryRecap.whoPrompt(name: "Fly", book: "B", passages: ["(One) Fly."], narration: .init(name: "Maeve Fly")).contains("Fly tells the story"),
          StoryRecap.story(in: "ZOE\n\n“Stop!” Zoe ran.\n\nShe waited her turn.\n\nCOMING SOON\n\nSODOM\n\nOceanofPDF.com"))
    check("what the model wrote is shown without its marks, its lead-in or a sentence cut short",
          StoryRecap.polished("Here is the summary:\n\n**Maeve** went home. She slept.\nThen she wo") == "Maeve went home. She slept."
              && StoryRecap.polished("- Maeve went home.\n- She slept.") == "Maeve went home. She slept."
              && StoryRecap.polished("Maeve went home") == "Maeve went home" && StoryRecap.polished("") == "",
          StoryRecap.polished("Here is the summary:\n\n**Maeve** went home. She slept.\nThen she wo"))
    let manyRecaps = (1 ... 40).map { (chapter: "Chapter \($0)", summary: String(repeating: "Things happened. ", count: 20)) }
    let asked = Asked()
    let carried = try? await StoryRecap.story(book: "Dune", recaps: manyRecaps) { prompt, last in
        asked.add(prompt, last)
        return last ? "The story." : "Carried \(asked.count)."
    }
    check("a long book's story is carried forward run by run, the start still in it",
          carried == "The story." && asked.count > 2 && asked.prompts[0].contains("the first chapters") && asked.prompts[0].contains("Chapter 1:")
              && asked.prompts[1].contains("The story before these chapters: Carried 1.") && asked.lasts == Array(repeating: false, count: asked.count - 1) + [true]
              && asked.prompts.last!.contains("Chapter 40:") && asked.prompts.last!.contains("The story before these chapters: Carried \(asked.count - 1).")
              && asked.prompts.allSatisfy { $0.count < StoryRecap.pieceLength + 600 }, "\(asked.count) requests")
    let few = Asked()
    _ = try? await StoryRecap.story(book: "Dune", recaps: Array(manyRecaps.prefix(3))) { prompt, last in few.add(prompt, last); return "S" }
    check("a short one is one request", few.count == 1 && few.prompts[0] == StoryRecap.storyPrompt(book: "Dune", recaps: Array(manyRecaps.prefix(3))))
    check("a fingerprint is the same each time and differs by text",
          StoryRecap.fingerprint("a") == "af63dc4c8601ec8c" && StoryRecap.fingerprint("") == "cbf29ce484222325"
              && StoryRecap.fingerprint("ab") != StoryRecap.fingerprint("ba"))
    var kept = StoryRecap.Kept()
    kept.recaps["c1"] = "He went to sea."
    for i in 1 ... StoryRecap.Kept.storyLimit + 2 { kept.keepStory("story \(i)", for: "k\(i)") }
    check("only the latest paragraphs are kept", kept.stories.count == StoryRecap.Kept.storyLimit && kept.story(for: "k1") == nil
          && kept.story(for: "k3") == "story 3" && kept.story(for: "k\(StoryRecap.Kept.storyLimit + 2)") != nil)
    kept.keepStory("again", for: "k3")
    check("a paragraph made again replaces the one before and is the latest",
          kept.stories.count == StoryRecap.Kept.storyLimit && kept.story(for: "k3") == "again" && kept.stories.last?.key == "k3")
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

    await runStoryDeclineChecks()
}

/// A model that will not summarize a passage naming "Gore", and keeps count of what it was asked.
private final class FakeModel: @unchecked Sendable {
    private let lock = NSLock()
    private var _asked: [(prompt: String, last: Bool)] = []
    var asked: [(prompt: String, last: Bool)] { lock.withLock { _asked } }
    let declineJoin: Bool
    let tooLongOver: Int
    /// The most parts a join can take.
    let joinLimit: Int

    init(declineJoin: Bool = false, tooLongOver: Int = .max, joinLimit: Int = .max) {
        self.declineJoin = declineJoin
        self.tooLongOver = tooLongOver
        self.joinLimit = joinLimit
    }

    func ask(_ prompt: String, _ last: Bool) throws -> String {
        lock.withLock { _asked.append((prompt, last)) }
        if prompt.hasPrefix("These tell") {
            if declineJoin { throw StoryRecap.Unanswered.declined }
            if prompt.components(separatedBy: "\n- ").count - 1 > joinLimit { throw StoryRecap.Unanswered.tooLong }
            return "joined"
        }
        if prompt.count > tooLongOver { throw StoryRecap.Unanswered.tooLong }
        if prompt.contains("Gore") { throw StoryRecap.Unanswered.declined }
        let text = prompt.components(separatedBy: "\n\n").dropFirst().joined(separator: "\n\n")
        return "about " + (text.split(separator: " ").first.map(String.init) ?? "")
    }
}

private func runStoryDeclineChecks() async {
    func paragraph(_ name: String) -> String { "\(name) " + String(repeating: "walked on. ", count: 90) }
    func summary(_ text: String, _ model: FakeModel) async -> Result<String, StoryRecap.Unanswered> {
        do {
            return .success(try await StoryRecap.summary(of: text, chapter: "One", book: "Book", partial: false) { prompt, last in
                try model.ask(prompt, last)
            })
        } catch let error as StoryRecap.Unanswered {
            return .failure(error)
        } catch {
            return .failure(.tooLong)
        }
    }

    let fine = FakeModel()
    check("a short chapter is one request, and it is the one streamed",
          await summary(paragraph("Ann"), fine) == .success("about Ann") && fine.asked.count == 1 && fine.asked[0].last)

    // one scene the model balks at, in a chapter that fits one request: the rest is still summarized
    let scene = ["Ann", "Bob", "Gore", "Cat"].map(paragraph).joined(separator: "\n\n")
    let model = FakeModel()
    let result = await summary(scene, model)
    check("a chapter refused whole is summarized from the parts the model takes", result == .success("joined"), "\(result)")
    let parts = model.asked.filter { !$0.prompt.hasPrefix("These tell") }
    check("…every part but the refused one is in the join",
          model.asked.last.map { $0.prompt.contains("about Ann") && $0.prompt.contains("about Bob") && $0.prompt.contains("about Cat")
              && !$0.prompt.contains("Gore") && $0.last } == true, model.asked.last?.prompt ?? "")
    check("…and only the first try and the join are streamed",
          model.asked.first?.last == true && model.asked.dropFirst().dropLast().allSatisfy { !$0.last } && parts.count > 2)
    check("…the pieces tried are never smaller than the floor, bar the end of the text",
          parts.dropFirst().allSatisfy { $0.prompt.count < scene.count })

    let lone = FakeModel()
    let one = await summary(["Ann", "Gore"].map(paragraph).joined(separator: "\n\n"), lone)
    check("one part taken is the summary as it is, with no join", one == .success("about Ann"), "\(one)")

    let small = FakeModel()
    check("a short passage refused is not cut up", await summary(paragraph("Gore"), small) == .failure(.declined) && small.asked.count == 1)
    let all = FakeModel()
    let gore = ["Gore", "Gore", "Gore"].map(paragraph).joined(separator: "\n\n")
    let lead = StoryRecap.chapterPrompt(book: "Book", chapter: "One", text: "", partial: false).count
    check("a chapter the model takes none of is declined", await summary(gore, all) == .failure(.declined))
    check("…after trying it smaller, but not below the floor", all.asked.count > 2
              && all.asked.dropFirst().allSatisfy { $0.prompt.count - lead <= StoryRecap.smallestPiece }, "\(all.asked.map { $0.prompt.count - lead })")

    let noJoin = FakeModel(declineJoin: true)
    check("a join the model refuses is the parts side by side",
          await summary(["Ann", "Gore", "Bob"].map(paragraph).joined(separator: "\n\n"), noJoin) == .success("about Ann about Bob"))

    // a long chapter, one piece of it refused whole
    let long = (0 ..< 12).map { paragraph($0 == 4 ? "Gore" : "P\($0)") }.joined(separator: "\n\n")
    let longModel = FakeModel()
    check("a long chapter with a refused piece still has a summary", await summary(long, longModel) == .success("joined"))
    check("…from every other paragraph", (0 ..< 12).filter { $0 != 4 }.allSatisfy { i in
        longModel.asked.contains { $0.prompt.contains("P\(i) walked") } })

    let crowded = FakeModel(joinLimit: 3)
    let many = (0 ..< 12).map { paragraph($0 % 3 == 1 ? "Gore" : "P\($0)") }.joined(separator: "\n\n")
    let manyResult = await summary(many, crowded)
    let joins = crowded.asked.filter { $0.prompt.hasPrefix("These tell") }
    check("parts too many for one join are joined in halves, and the halves joined", manyResult == .success("joined")
              && joins.count > 2 && joins.last?.last == true && joins.dropLast().allSatisfy { !$0.last }, "\(manyResult) \(joins.count)")
    let cramped = FakeModel(joinLimit: 1)
    check("…and parts that will not join at all are kept side by side",
          await summary(["Ann", "Bob", "Cat"].map(paragraph).joined(separator: "\n\n") + "\n\n" + paragraph("Gore"), cramped)
              == .success("about Ann about Bob about Cat"))

    let tight = FakeModel(tooLongOver: 2_000)
    check("too long for the model is still cut in halves", await summary(paragraph("Ann") + "\n\n" + paragraph("Bob"), tight) == .success("joined"),
          "\(tight.asked.map { $0.prompt.count })")

    let refusals = ["I'm sorry, but I can't help with that.", "I’m sorry, I can’t assist with that request.", "I cannot summarize this content.",
                    "“I can't provide a summary of this text.”", "Sorry, I can't help with that.", "Sorry,I can't summarize this.", "As an AI, I must decline.",
                    "  I apologize, but I can’t continue.", "Unfortunately, I can't summarize this chapter."]
    check("a refusal being written is held back from the start, an answer is not",
          ["I", "I’m", "I'm sor", "Sorry,", "As an"].allSatisfy(StoryRecap.mayBeRefusal)
              && !["Maeve", "In the", "Iris was"].contains(where: StoryRecap.mayBeRefusal))
    check("a refusal written out is one", refusals.allSatisfy(StoryRecap.isRefusal), "\(refusals.filter { !StoryRecap.isRefusal($0) })")
    let answers = ["Maeve worked her shift at the park and went home to her grandmother.", "Ishmael took ship on the Pequod.",
                   "It isn't clear from these passages who Kai is.", "Isabel cannot sleep and walks the halls.",
                   "Iris was sorry she had come.", "Sorry Bob, Ann's dog, ran off.", "As an aide to the king, Kai kept the seal.", ""]
    check("…and an answer is not, even one about a sorry soul", !answers.contains(where: StoryRecap.isRefusal),
          "\(answers.filter(StoryRecap.isRefusal))")
}

/// The prompts a check's fake model was asked, in order.
private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var prompts: [String] = []
    private(set) var lasts: [Bool] = []
    var count: Int { prompts.count }
    func add(_ prompt: String, _ last: Bool) { lock.lock(); prompts.append(prompt); lasts.append(last); lock.unlock() }
}
