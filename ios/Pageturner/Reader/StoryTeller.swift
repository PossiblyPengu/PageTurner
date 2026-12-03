import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What writes "The Story So Far" and "Who's This?", only when asked. Apple's model (iOS 26 with Apple Intelligence)
/// goes first, on the phone. Where it refuses — novels have sex and violence, and even its permissive mode turns some
/// of it down — or where it isn't there, the server (`StoryServer`) answers instead, if the reader allows it and
/// BookMaster is linked. Where neither can answer the two are not offered at all.
enum StoryAI {
    static var appleIsAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    @MainActor static var isAvailable: Bool { appleIsAvailable || StoryServer.key != nil }

    enum Failure: Error, Equatable {
        case unavailable
        case appleIntelligenceNotEnabled
        case deviceNotEligible
        case modelNotReady
        /// More text than the model can take in one request.
        case tooLong
        /// The model would not answer about this text.
        case declined
        case other(String)
    }

    /// One answer to `prompt`, the model told `instructions` first — a session of its own each time, so one
    /// request's text never crowds the next one's out of the model's window. With `onPartial` the answer is
    /// streamed: it is called with the text so far as the model writes it, so the sheet fills in instead of waiting.
    static func ask(_ prompt: String, instructions: String, length: Int = 220, temperature: Double = 0.3,
                    onPartial: (@MainActor @Sendable (String) -> Void)? = nil) async throws -> String {
        let key = await StoryServer.key
        var appleDeclined = false
        if appleIsAvailable {
            do {
                return try await askApple(prompt, instructions: instructions, length: length, temperature: temperature,
                                          onPartial: onPartial)
            } catch Failure.declined where key != nil {
                Log.event("story", "Apple's model declined; the server is asked")
                appleDeclined = true
            } catch Failure.tooLong {
                // StoryRecap retries this with smaller pieces; a server fallback would hide that signal.
                throw Failure.tooLong
            } catch is CancellationError {
                throw CancellationError()
            } catch let failure as Failure {
                guard key != nil else { throw failure }
                Log.event("story", "Apple's model failed; the server is asked: \(failure)")
            } catch {
                guard key != nil else {
                    throw Failure.other("Apple Intelligence couldn’t complete this request. Try again later, or link BookMaster and turn on Summarize What Apple Won’t in Settings → Reading.")
                }
                Log.error("story", "Apple's model failed; the server is asked: \(error.localizedDescription)")
            }
        }
        guard let key else { throw Failure.unavailable }
        let text: String
        do {
            text = try answer(await StoryServer.ask(prompt, instructions: instructions, length: length,
                                                    temperature: temperature, key: key))
        } catch Failure.other(let message) where appleDeclined {
            // offline or the server down: still Apple's refusal, so the recap goes on without this part
            Log.event("story", "the server couldn't answer: \(message)")
            throw Failure.declined
        }
        await onPartial?(text)
        return text
    }

    private static func askApple(_ prompt: String, instructions: String, length: Int, temperature: Double,
                                 onPartial: (@MainActor @Sendable (String) -> Void)?) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            // the permissive mode, made for transforming text the reader brought (a summary), refuses least
            let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
            if let failure = availabilityFailure(model.availability) { throw failure }
            let session = LanguageModelSession(model: model, instructions: instructions)
            let options = GenerationOptions(temperature: temperature, maximumResponseTokens: length)
            do {
                if let onPartial {
                    var latest = ""
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        latest = snapshot.content
                        if !StoryRecap.mayBeRefusal(latest) { await onPartial(latest) }
                    }
                    let text = latest.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { return try answer(text) }
                }
                let response = try await session.respond(to: prompt, options: options)
                return try answer(response.content.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch let error as LanguageModelSession.GenerationError {
                switch error {
                case .exceededContextWindowSize: throw Failure.tooLong
                case .guardrailViolation, .refusal: throw Failure.declined
                default:
                    Log.error("story", "Foundation Models generation failed (availability: \(model.availability)): \(error.localizedDescription)")
                    throw Failure.other("Apple Intelligence couldn’t complete this request. Try again later, or link BookMaster and turn on Summarize What Apple Won’t in Settings → Reading.")
                }
            }
        }
        #endif
        throw Failure.unavailable
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func availabilityFailure(_ availability: SystemLanguageModel.Availability) -> Failure? {
        switch availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled: return .appleIntelligenceNotEnabled
            case .deviceNotEligible: return .deviceNotEligible
            case .modelNotReady: return .modelNotReady
            @unknown default: return .unavailable
            }
        @unknown default:
            return .unavailable
        }
    }
    #endif

    /// A refusal can come written ("I can't help with that") instead of thrown: it is one all the same, never kept.
    private static func answer(_ text: String) throws -> String {
        if StoryRecap.isRefusal(text) { throw Failure.declined }
        return StoryRecap.polished(text)
    }
}

/// How many of a chapter's requests the model refused (they run one after another; the lock is for the compiler).
private final class RefusalCount: @unchecked Sendable {
    private let lock = NSLock()
    private var refused = 0
    func add() { lock.lock(); refused += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return refused }
}

/// A chapter of the book up to the reader's place: the current one cut there.
struct StoryChapter: Sendable {
    /// The chapter's file in the book — what its recap is kept under.
    let href: String
    let title: String
    let text: String
    /// The chapter the reader is in, cut at their place: its recap is made each time, not kept.
    let partial: Bool
}

/// "The Story So Far": a few sentences on each chapter read — the latest made now, the earlier ones kept from
/// before (`Recaps/<book>.json`), all of them on asking — and the story in one paragraph from those. What the model
/// writes fills the sheet as it goes (`draft`, `story`), and what was made for the same text before is not made
/// again: the chapter the reader is in, the paragraph and the answers of "Who's This?" are kept by what they were
/// asked (`StoryRecap.Kept`), so opening it twice at one place is instant.
@MainActor
final class StoryTeller: ObservableObject {
    struct Recap: Identifiable, Equatable {
        let id: String
        let chapter: String
        let summary: String
        /// The model would not summarize it: shown as such, never kept.
        var declined = false
        var partial = false
    }

    enum Phase: Equatable {
        case idle
        case reading(done: Int, of: Int)
        case telling
        /// One chapter's recap is being made again (`remake`).
        case remaking
        case done
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var recaps: [Recap] = []
    @Published private(set) var story: String?
    /// Chapters read whose recap was neither kept nor made this time (`tell(fromStart: false)`).
    @Published private(set) var skipped = 0
    /// Something no model would take was left out (a scene of a chapter, a chapter, the paragraph): the sheet says
    /// why (the server is off, unlinked or out of reach).
    @Published private(set) var leftOut = false
    /// Who tells the book, found in what has been read (`StoryRecap.narration`): put to the model with each request.
    private var narration: StoryRecap.Narration?
    /// The recap being made, as far as the model has written it.
    @Published private(set) var draft: Recap?

    private let bookID: UUID
    private let bookTitle: String
    private var task: Task<Void, Never>?

    /// How many of the latest chapters are recapped by default; the rest only when kept from before, or on asking.
    static let recent = 3

    init(bookID: UUID, bookTitle: String) {
        self.bookID = bookID
        self.bookTitle = bookTitle
    }

    var isWorking: Bool {
        switch phase {
        case .reading, .telling, .remaking: return true
        default: return false
        }
    }

    /// What the sheet lists: the recaps made, with the one being written in its place (a recap made again) or at the
    /// end (the next chapter).
    var shown: [Recap] {
        guard let draft else { return recaps }
        var out = recaps
        if let i = out.firstIndex(where: { $0.id == draft.id }) { out[i] = draft } else { out.append(draft) }
        return out
    }

    #if DEBUG
    /// A recap made up, for the simulator run's photograph of the sheet (no model there).
    func debugFill() {
        phase = .done
        story = "Ishmael, short of money and restless, takes ship from Nantucket on a whaler. He shares a bed with Queequeg, a harpooner from the South Seas, and they become close friends before the Pequod sails under a captain nobody has yet seen."
        recaps = [
            Recap(id: "c1", chapter: "Chapter 1", summary: "Ishmael explains why he goes to sea whenever the gloom sets in, and decides to ship as a sailor."),
            Recap(id: "c2", chapter: "Chapter 3", summary: "At the Spouter-Inn he is told he must share a bed with a harpooner who has not come in yet."),
            Recap(id: "c3", chapter: "Chapter 4", summary: "He wakes to find Queequeg’s arm thrown over him, and the two begin to understand one another.", partial: true),
        ]
    }
    #endif

    func tell(_ chapters: [StoryChapter], fromStart: Bool) {
        task?.cancel()
        story = nil
        recaps = []
        draft = nil
        skipped = 0
        leftOut = false
        guard !chapters.isEmpty else {
            phase = .failed("There’s nothing read in this book yet to tell.")
            return
        }
        let book = bookTitle
        let id = bookID
        task = Task { [weak self] in
            let telling = await Task.detached { StoryRecap.telling(of: chapters.map(\.text)) }.value
            self?.narration = telling.book
            var made: [Recap] = []
            // read once for the whole book, for lookups only: each chapter used to read the file on its own — dozens
            // of disk round-trips for a long book. Nothing here writes this copy back; a fresh recap goes through
            // `update` (which re-reads), so an answer saved while the recap runs is not undone by it.
            var stored = Self.kept(id)
            let fresh = fromStart ? chapters.count : min(Self.recent, chapters.count)
            let firstFresh = chapters.count - fresh
            var skipped = 0
            for (i, chapter) in chapters.enumerated() {
                guard !Task.isCancelled, let self else { return }
                self.phase = .reading(done: i, of: chapters.count)
                let narration = telling.chapters[i]
                if !chapter.partial, let summary = stored.recaps[chapter.href] {
                    made.append(Recap(id: chapter.href, chapter: chapter.title, summary: summary))
                    self.recaps = made
                    continue
                }
                // the chapter the reader is in, cut at the same place as before: as it was made then
                let key = Self.partialKey(chapter, book: book, narration: narration)
                if chapter.partial, let summary = stored.partial(for: key) {
                    made.append(Recap(id: chapter.href, chapter: chapter.title, summary: summary, partial: true))
                    self.recaps = made
                    continue
                }
                guard i >= firstFresh else {
                    skipped += 1
                    continue
                }
                do {
                    let (summary, whole) = try await Self.summarize(chapter, book: book, narration: narration) { [weak self] text in
                        self?.draft = Recap(id: chapter.href, chapter: chapter.title, summary: text, partial: chapter.partial)
                    }
                    guard !Task.isCancelled else { return }
                    made.append(Recap(id: chapter.href, chapter: chapter.title, summary: summary, partial: chapter.partial))
                    // a recap with a scene left out is not kept, so it is made whole once a model would take the scene
                    if whole {
                        // Laid over the file as it is now, not written from the copy read at the start: an answer of
                        // "Who's This?" saved while this runs would otherwise be wiped by the next write. Only the
                        // fresh chapters are written (three by default), so the re-read costs little; the copy kept
                        // for lookups takes the same change, so what is looked up afterwards is not stale.
                        Self.update(id) { kept in
                            if chapter.partial { kept.keepPartial(summary, for: key) } else { kept.recaps[chapter.href] = summary }
                        }
                        if chapter.partial { stored.keepPartial(summary, for: key) } else { stored.recaps[chapter.href] = summary }
                    } else {
                        self.leftOut = true
                    }
                } catch StoryAI.Failure.declined {
                    self.leftOut = true
                    made.append(Recap(id: chapter.href, chapter: chapter.title,
                                      summary: "The model wouldn’t summarize this part.", declined: true, partial: chapter.partial))
                } catch {
                    guard !Task.isCancelled else { return }
                    self.draft = nil
                    self.phase = .failed(Self.describe(error))
                    self.recaps = made
                    return
                }
                self.draft = nil
                self.recaps = made
            }
            guard !Task.isCancelled, let self else { return }
            self.skipped = skipped
            await self.tellStory(from: made)
            guard !Task.isCancelled else { return }
            self.phase = .done
        }
    }

    /// One chapter's recap made again — a bad one, or one the model would not make — and the story put together
    /// afresh from it. A little less careful than the first time, so that it does not come out the same.
    func remake(_ id: String, among chapters: [StoryChapter]) {
        guard !isWorking, let chapter = chapters.first(where: { $0.href == id }), recaps.contains(where: { $0.id == id }) else { return }
        task?.cancel()
        let book = bookTitle
        let bookID = bookID
        phase = .remaking
        task = Task { [weak self] in
            let telling = await Task.detached { StoryRecap.telling(of: chapters.map(\.text)) }.value
            guard !Task.isCancelled, let self else { return }
            self.narration = telling.book
            let narration = chapters.firstIndex(where: { $0.href == id }).flatMap { telling.chapters[$0] }
            let key = Self.partialKey(chapter, book: book, narration: narration)
            // Nothing is dropped before the model answers. This used to clear the kept recap (and its partial) up
            // front, so a refusal or a failed call left the chapter with no recap at all — the remake is only worth
            // making if it can improve on what is there. A successful one writes over both below.
            let recap: Recap
            do {
                let (summary, whole) = try await Self.summarize(chapter, book: book, narration: narration, temperature: 0.8) { [weak self] text in
                    self?.draft = Recap(id: id, chapter: chapter.title, summary: text, partial: chapter.partial)
                }
                guard !Task.isCancelled else { return }
                recap = Recap(id: id, chapter: chapter.title, summary: summary, partial: chapter.partial)
                if whole {
                    Self.update(bookID) { kept in
                        if chapter.partial { kept.keepPartial(summary, for: key) } else { kept.recaps[id] = summary }
                    }
                } else {
                    leftOut = true
                }
            } catch StoryAI.Failure.declined {
                leftOut = true
                recap = Recap(id: id, chapter: chapter.title, summary: "The model wouldn’t summarize this part.",
                              declined: true, partial: chapter.partial)
            } catch {
                guard !Task.isCancelled else { return }
                self.draft = nil
                self.phase = .failed(Self.describe(error))
                return
            }
            self.draft = nil
            if let i = self.recaps.firstIndex(where: { $0.id == id }) { self.recaps[i] = recap }
            await self.tellStory(from: self.recaps)
            guard !Task.isCancelled else { return }
            self.phase = .done
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        draft = nil
        if isWorking { phase = .idle }
    }

    // MARK: -

    /// The story in one paragraph from the recaps: the one kept for the same recaps if there is one, else made, and
    /// shown as it is written. The chapters stand without it when the model will not.
    private func tellStory(from made: [Recap]) async {
        phase = .telling
        let usable = made.filter { !$0.declined }.map { (chapter: $0.chapter, summary: $0.summary) }
        guard !usable.isEmpty else { return }
        do {
            let text = try await StoryRecap.story(book: bookTitle, recaps: usable, narration: narration) {
                [weak self] (prompt: String, last: Bool) async throws -> String in
                guard let self else { throw CancellationError() }
                return try await self.storyAnswer(to: prompt, shown: last)
            }
            guard !Task.isCancelled else { return }
            story = text
        } catch {
            guard !Task.isCancelled else { return }
            story = nil
            if error as? StoryAI.Failure == .declined { leftOut = true }
        }
    }

    /// One request on the way to the story, kept by what was asked: the runs of chapters read long ago are not asked
    /// again. `shown`: it is the story itself, shown as it is written.
    private func storyAnswer(to prompt: String, shown: Bool) async throws -> String {
        let key = StoryRecap.fingerprint(StoryRecap.recapInstructions + "\n" + prompt)
        if let kept = Self.kept(bookID).story(for: key) { return kept }
        var onPartial: (@MainActor @Sendable (String) -> Void)?
        if shown { onPartial = { [weak self] (text: String) in self?.story = text } }
        let text = try await StoryAI.ask(prompt, instructions: StoryRecap.recapInstructions, length: 320, onPartial: onPartial)
        Self.update(bookID) { $0.keepStory(text, for: key) }
        return text
    }

    /// What a chapter's recap is kept under when the chapter is cut at the reader's place: what was asked of the model.
    private static func partialKey(_ chapter: StoryChapter, book: String, narration: StoryRecap.Narration?) -> String {
        StoryRecap.fingerprint(StoryRecap.recapInstructions + "\n"
            + StoryRecap.chapterPrompt(book: book, chapter: chapter.title, text: chapter.text, partial: chapter.partial,
                                       narration: narration))
    }

    /// A chapter in a few sentences (`StoryRecap.summary`); the final request is streamed to `onPartial`. `whole` is
    /// false when a piece the model refused was left out of it.
    private static func summarize(_ chapter: StoryChapter, book: String, narration: StoryRecap.Narration?,
                                  temperature: Double = 0.3,
                                  onPartial: (@MainActor @Sendable (String) -> Void)? = nil) async throws -> (summary: String, whole: Bool) {
        let refused = RefusalCount()
        do {
            let summary = try await StoryRecap.summary(of: chapter.text, chapter: chapter.title, book: book, partial: chapter.partial,
                                                       narration: narration) { prompt, last in
                do {
                    return try await StoryAI.ask(prompt, instructions: StoryRecap.recapInstructions, temperature: temperature,
                                                 onPartial: last ? onPartial : nil)
                } catch StoryAI.Failure.tooLong {
                    throw StoryRecap.Unanswered.tooLong
                } catch StoryAI.Failure.declined {
                    refused.add()
                    throw StoryRecap.Unanswered.declined
                }
            }
            return (summary, refused.count == 0)
        } catch StoryRecap.Unanswered.declined {
            throw StoryAI.Failure.declined
        } catch StoryRecap.Unanswered.tooLong {
            throw StoryAI.Failure.tooLong
        }
    }

    static func describe(_ error: Error) -> String {
        switch error as? StoryAI.Failure {
        case .unavailable:
            return "Apple Intelligence isn’t available here. Link BookMaster and turn on Summarize What Apple Won’t (Settings → Reading) to use the server."
        case .appleIntelligenceNotEnabled:
            return "Turn on Apple Intelligence in Settings, or link BookMaster and turn on Summarize What Apple Won’t (Settings → Reading)."
        case .deviceNotEligible:
            return "This device can’t use Apple Intelligence. Link BookMaster and turn on Summarize What Apple Won’t (Settings → Reading) to use the server."
        case .modelNotReady:
            return "Apple Intelligence is still getting ready. Try again later, or link BookMaster and turn on Summarize What Apple Won’t (Settings → Reading)."
        case .tooLong: return "That was more than the model can read at once."
        case .declined: return "The model wouldn’t answer about this part of the book."
        case .other(let message): return message
        case nil: return error.localizedDescription
        }
    }

    // MARK: Kept recaps

    private static func keptURL(_ id: UUID) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Recaps", isDirectory: true).appendingPathComponent("\(id.uuidString).json")
    }

    /// What is kept for the book. Recaps made by an older wording of what the model is asked are dropped; the
    /// answers of "Who's This?" are filed under their own question's fingerprint, so they stay.
    static func kept(_ id: UUID) -> StoryRecap.Kept {
        guard let data = try? Data(contentsOf: keptURL(id)),
              let kept = try? JSONDecoder().decode(StoryRecap.Kept.self, from: data)
        else { return StoryRecap.Kept() }
        guard kept.version == StoryRecap.version else {
            var fresh = StoryRecap.Kept()
            fresh.answers = kept.answers
            return fresh
        }
        return kept
    }

    /// Read, changed and written back in one go — nothing waits in between, so a recap and an answer made at the
    /// same moment do not undo each other.
    static func update(_ id: UUID, _ change: (inout StoryRecap.Kept) -> Void) {
        var current = kept(id)
        change(&current)
        save(current, for: id)
    }

    /// Write a `Kept` whole. Only `update` calls this, with the copy it has just read and changed: writing a copy
    /// read earlier would undo whatever was saved in between (a recap and an answer made at the same time).
    static func save(_ kept: StoryRecap.Kept, for id: UUID) {
        let url = keptURL(id)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(kept) { try? data.write(to: url, options: .atomic) }
    }
}

/// "Who's This?": what the passages read so far say about a name — a person, a place or a thing — from the model,
/// and, from the book's own text, where they were first met and last seen (`trail`).
@MainActor
final class WhoTeller: ObservableObject {
    enum Phase: Equatable {
        case looking
        /// The model is writing the answer: what it has so far.
        case writing(String, mentions: Int)
        case answered(String, mentions: Int)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .looking
    /// "First met in Chapter 3 · last seen in Chapter 12 · named 47 times", known as soon as the passages are found.
    @Published private(set) var trail: String?
    private let bookID: UUID
    private var task: Task<Void, Never>?

    init(bookID: UUID) {
        self.bookID = bookID
    }

    #if DEBUG
    /// An answer made up, for the simulator run's photograph of the sheet (no model there).
    func debugFill(trail: String?) {
        self.trail = trail
        phase = .answered("Queequeg is a harpooner from the South Seas whom Ishmael meets at the Spouter-Inn. He is tattooed from head to foot, and after a wary first night he and Ishmael become close friends.", mentions: 6)
    }
    #endif

    func ask(about name: String, book: String, chapters: [StoryChapter]) {
        task?.cancel()
        phase = .looking
        trail = nil
        let bookID = bookID
        task = Task { [weak self] in
            let read = chapters.map { (title: $0.title, text: $0.text) }
            let (found, narration) = await Task.detached { (StoryRecap.found(name, in: read), StoryRecap.telling(of: read.map(\.text)).book) }.value
            guard !Task.isCancelled, let self else { return }
            guard !found.passages.isEmpty else {
                self.phase = .failed("“\(name)” hasn’t come up in what you’ve read so far.")
                return
            }
            self.trail = found.trail
            let mentions = found.passages.count
            let prompt = StoryRecap.whoPrompt(name: name, book: book, passages: found.passages, narration: narration)
            let key = StoryRecap.fingerprint(StoryRecap.whoInstructions + "\n" + prompt)
            if let kept = StoryTeller.kept(bookID).answer(for: key) {
                self.phase = .answered(kept, mentions: mentions)
                return
            }
            do {
                let answer = try await StoryAI.ask(prompt, instructions: StoryRecap.whoInstructions, length: 200) { [weak self] text in
                    self?.phase = .writing(text, mentions: mentions)
                }
                guard !Task.isCancelled else { return }
                self.phase = .answered(answer, mentions: mentions)
                StoryTeller.update(bookID) { $0.keepAnswer(answer, for: key) }
            } catch {
                guard !Task.isCancelled else { return }
                self.phase = .failed(StoryTeller.describe(error))
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}
