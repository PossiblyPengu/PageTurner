import Foundation

/// The kept recaps file (`RecapFile`): a recap and a "Who's This?" answer saved at the same moment, with the tell
/// loop holding the file it read once for its lookups. `StoryTeller` cannot be built on Linux (UIKit's world), so the
/// part of it a race could lose a chapter's recap or an answer in lives in `RecapFile`, and is run here.
func runRecapFileChecks() {
    section("The kept recaps file")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("recap-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let book = UUID()

    let empty = RecapFile.load(book, from: folder)
    check("nothing kept for a book not recapped before", empty.recaps.isEmpty && empty.answers.isEmpty)

    RecapFile.update(book, in: folder) { $0.recaps["ch1"] = "Ishmael goes to sea whenever the gloom sets in." }
    // the tell loop reads the file once, for its lookups…
    let readOnce = RecapFile.load(book, from: folder)
    check("a fresh recap is kept", readOnce.recaps["ch1"] == "Ishmael goes to sea whenever the gloom sets in.")

    // …a Who's This? answer is saved while the recaps are being made…
    RecapFile.update(book, in: folder) { $0.keepAnswer("A harpooner from the South Seas.", for: "who-1") }
    check("the copy read before the answer does not have it", readOnce.answer(for: "who-1") == nil)

    // …and the next fresh recap is laid over the file as it is now, not written from that copy
    RecapFile.update(book, in: folder) { $0.recaps["ch2"] = "He shares a bed with Queequeg at the Spouter-Inn." }
    let after = RecapFile.load(book, from: folder)
    check("a recap saved with an answer in between keeps both",
          after.recaps["ch1"] == "Ishmael goes to sea whenever the gloom sets in."
            && after.recaps["ch2"] == "He shares a bed with Queequeg at the Spouter-Inn."
            && after.answer(for: "who-1") == "A harpooner from the South Seas.",
          "\(after)")

    // the other way round: an answer saved after a recap
    RecapFile.update(book, in: folder) { $0.keepAnswer("Tattooed from head to foot.", for: "who-2") }
    let both = RecapFile.load(book, from: folder)
    check("an answer saved after a recap keeps the recap",
          both.recaps.count == 2 && both.answer(for: "who-2") == "Tattooed from head to foot.")

    // the chapter the reader is in (kept by its place), the story in one paragraph, and a later answer
    let place = StoryRecap.fingerprint("cut at the reader's place")
    RecapFile.update(book, in: folder) { $0.keepPartial("So far: the inn and the bed.", for: place) }
    RecapFile.update(book, in: folder) { $0.keepStory("Ishmael ships on a whaler.", for: "story-1") }
    RecapFile.update(book, in: folder) { $0.keepAnswer("An answer made later.", for: "who-3") }
    let mixed = RecapFile.load(book, from: folder)
    check("the partial recap and the story keep alongside a later answer",
          mixed.partial(for: place) == "So far: the inn and the bed."
            && mixed.story(for: "story-1") == "Ishmael ships on a whaler."
            && mixed.answer(for: "who-3") == "An answer made later." && mixed.recaps.count == 2,
          "\(mixed)")

    // the old way, for what it was worth: the copy read before the answer, written back, loses it — the reason
    // `update` is the only way to write
    let stale = UUID()
    RecapFile.update(stale, in: folder) { $0.recaps["ch1"] = "A recap." }
    let copy = RecapFile.load(stale, from: folder)
    RecapFile.update(stale, in: folder) { $0.keepAnswer("An answer saved while the recap ran.", for: "who-stale") }
    try? JSONEncoder().encode(copy).write(to: RecapFile.url(stale, in: folder))
    check("a copy read before an answer, written back, wipes it",
          RecapFile.load(stale, from: folder).answer(for: "who-stale") == nil)

    // a file written by an older wording of what the model is asked
    let older = UUID()
    var old = StoryRecap.Kept()
    old.version = StoryRecap.version - 1
    old.recaps["ch1"] = "A recap from the older wording."
    old.keepAnswer("An answer worth keeping.", for: "who-old")
    try? JSONEncoder().encode(old).write(to: RecapFile.url(older, in: folder))
    let reloaded = RecapFile.load(older, from: folder)
    check("a file from an older wording drops its recaps and keeps its answers",
          reloaded.recaps.isEmpty && reloaded.answer(for: "who-old") == "An answer worth keeping.")

    // a file that is not one of ours
    let broken = UUID()
    try? Data("not a recap".utf8).write(to: RecapFile.url(broken, in: folder))
    check("a file that cannot be read is nothing kept", RecapFile.load(broken, from: folder).recaps.isEmpty)
    RecapFile.update(broken, in: folder) { $0.recaps["ch1"] = "Made again." }
    check("writing over one starts again", RecapFile.load(broken, from: folder).recaps["ch1"] == "Made again.")
}
