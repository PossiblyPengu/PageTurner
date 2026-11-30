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
