import SwiftUI

/// A name tapped in the People row, to be asked about.
private struct PickedName: Identifiable {
    let id = UUID()
    let name: String
}

/// "The Story So Far" (More menu): the story in a paragraph, the people in it, and chapter by chapter, from what has
/// been read — made on the phone by Apple's model (`StoryTeller`), and never from anything past the reader's place.
/// It fills in as the model writes it. A name opens Who's This? over it; a chapter's recap goes to that chapter, or is
/// made again from its menu; the whole of it can be shared, or read aloud (`RecapNarrator`) in the voice the reader
/// reads aloud with.
struct StorySoFarSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var teller: StoryTeller
    @ObservedObject private var narrator = RecapNarrator.shared
    private let bookID: UUID
    private let bookTitle: String
    /// The reader's read-aloud voice (nil: Automatic) and speed, which Listen speaks with.
    private let voiceID: String?
    private let rate: Double
    private let load: () async -> [StoryChapter]
    /// Takes the reader to the chapter whose file is named.
    private let jump: (String) -> Void
    @State private var chapters: [StoryChapter] = []
    @State private var people: [StoryRecap.Person] = []
    @State private var asking: PickedName?

    init(bookID: UUID, title: String, voiceID: String? = nil, rate: Double = 1,
         jump: @escaping (String) -> Void = { _ in }, load: @escaping () async -> [StoryChapter]) {
        let teller = StoryTeller(bookID: bookID, bookTitle: title)
        #if DEBUG
        // the simulator run has no model: a recap made up, to photograph the sheet
        if let sheet = DebugScenario.readerSheet, ["story", "storylisten"].contains(sheet) { teller.debugFill() }
        #endif
        _teller = StateObject(wrappedValue: teller)
        self.bookID = bookID
        self.bookTitle = title
        self.voiceID = voiceID
        self.rate = rate
        self.jump = jump
        self.load = load
    }

    /// What Listen says: what the sheet shows, in the order it shows it.
    private var blocks: [StoryListen.Block] {
        StoryListen.blocks(story: teller.story, chapters: teller.recaps.map {
            .init(id: $0.id, title: $0.chapter, summary: $0.summary, partial: $0.partial, declined: $0.declined)
        })
    }

    /// What Share sends: the same, as text.
    private var shareText: String {
        StoryRecap.shareText(book: bookTitle, story: teller.story, chapters: teller.recaps.map {
            (title: $0.chapter, summary: $0.summary, partial: $0.partial, declined: $0.declined)
        })
    }

    private func toggleListening() {
        if narrator.active {
            narrator.stop()
        } else {
            narrator.play(blocks, voiceID: voiceID, rate: rate, book: bookID)
        }
    }

    /// The row being read to is tinted.
    private func lit(_ id: String) -> Color? {
        narrator.speakingID == id ? Color.ptAccent.opacity(0.14) : nil
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            PTList {
                if let note = StoryServerSection.note(afterRefusal: teller.leftOut || teller.recaps.contains { $0.declined }) {
                    Section { Label(note, systemImage: "info.circle").font(.subheadline).foregroundStyle(.secondary) }
                }
                if let story = teller.story {
                    Section("In Short") {
                        Text(story).textSelection(.enabled)
                            .id(StoryListen.storyID)
                            .listRowBackground(lit(StoryListen.storyID))
                    }
                }
                progress
                peopleRow
                if !teller.shown.isEmpty {
                    Section {
                        ForEach(teller.shown) { recap in row(recap) }
                    } header: {
                        Text("Chapter by Chapter")
                    } footer: {
                        Text("Tap a chapter to go there. Hold one to make its recap again.")
                    }
                }
                if teller.skipped > 0, !teller.isWorking {
                    Section {
                        Button("Recap From the Beginning") {
                            narrator.stop()
                            teller.tell(chapters, fromStart: true)
                        }
                    } footer: {
                        Text(teller.skipped == 1
                             ? "One earlier chapter isn’t recapped yet. Recaps are kept, so this is quicker next time."
                             : "\(teller.skipped) earlier chapters aren’t recapped yet. That takes a while the first time; recaps are kept, so it is quicker after.")
                    }
                }
                Section {
                } footer: {
                    Text("Made from what you’ve read so far, and nothing after it. It can get things wrong.")
                }
            }
            // the paragraph being read is kept in view
            .onChange(of: narrator.speakingID) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
            }
            .navigationTitle("The Story So Far")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { toggleListening() } label: {
                        Image(systemName: narrator.active ? "stop.fill" : "speaker.wave.2.fill")
                    }
                    .disabled(!narrator.active && (teller.isWorking || blocks.isEmpty))
                    .accessibilityLabel(narrator.active ? "Stop listening" : "Listen to the story so far")
                }
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: shareText) { Image(systemName: "square.and.arrow.up") }
                        .disabled(teller.isWorking || teller.recaps.isEmpty)
                        .accessibilityLabel("Share the story so far")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $asking) { pick in
                WhoSheet(name: pick.name, book: bookTitle, bookID: bookID, voiceID: voiceID, rate: rate) { chapters }
                    .preferredColorScheme(colorScheme)
            }
            .task(id: StoryServerSection.isReady) {
                #if DEBUG
                // a made-up recap (see `init`): nothing to make; the people are found in made-up prose by the real
                // tagger; `storylisten` is photographed mid-sentence
                if teller.phase == .done {
                    chapters = StoryPeople.debugChapters
                    people = await StoryPeople.find(in: chapters)
                    if DebugScenario.readerSheet == "storylisten", let second = teller.recaps.dropFirst().first {
                        narrator.debugPose(second.id)
                    }
                    return
                }
                #endif
                chapters = await load()
                if StoryServerSection.isReady { teller.tell(chapters, fromStart: false) }
                people = await StoryPeople.find(in: chapters)
            }
            .onDisappear {
                teller.cancel()
                narrator.stop()
            }
        }
    }

    /// A chapter's recap: tap to go to the chapter, hold to make it again (or, one the model would not make, to try).
    private func row(_ recap: StoryTeller.Recap) -> some View {
        Button {
            narrator.stop()
            jump(recap.id)
            dismiss()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(recap.partial ? "\(recap.chapter) (so far)" : recap.chapter)
                        .font(.subheadline.weight(.semibold))
                    Text(recap.summary)
                        .font(.subheadline)
                        .foregroundStyle(recap.declined ? .secondary : .primary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 3)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(recap.id)
        .listRowBackground(lit(recap.id))
        .contextMenu {
            if !teller.isWorking, teller.draft == nil {
                Button {
                    narrator.stop()
                    teller.remake(recap.id, among: chapters)
                } label: {
                    Label(recap.declined ? "Try Again" : "Make Again", systemImage: "arrow.clockwise")
                }
            }
        }
        .accessibilityHint("Goes to this chapter")
    }

    /// The people named in what has been read: a name opens Who's This?.
    @ViewBuilder
    private var peopleRow: some View {
        if !people.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(people) { person in
                            Button {
                                narrator.stop()
                                asking = PickedName(name: person.name)
                            } label: {
                                Text(person.name)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(Color.ptAccent.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(person.name)
                            .accessibilityHint("Who’s this? Named in \(person.chapters == 1 ? "one chapter" : "\(person.chapters) chapters")")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            } header: {
                Text("People So Far")
            } footer: {
                Text("Tap a name for who they are. Found on this iPhone; a place can slip in.")
            }
        }
    }

    @ViewBuilder
    private var progress: some View {
        switch teller.phase {
        case .idle:
            Section { ProgressView("Gathering what you’ve read…") }
        case let .reading(done, total):
            Section {
                ProgressView(value: Double(done), total: Double(max(total, 1))) {
                    Text("Reading chapter \(min(done + 1, total)) of \(total)…")
                }
            }
        case .telling:
            Section { ProgressView("Putting the story together…") }
        case .remaking:
            Section { ProgressView("Making this one again…") }
        case let .failed(message):
            Section {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                Button {
                    narrator.stop()
                    teller.tell(chapters, fromStart: false)
                } label: {
                    Label("Try Again", systemImage: "arrow.clockwise")
                }
                .disabled(chapters.isEmpty)
            }
        case .done:
            EmptyView()
        }
    }
}

/// "Who's This?" (the selection menu, and a name in The Story So Far): what the passages read so far say about a name
/// — a person, a place, a thing — from Apple's model, written out as the model writes it, and under it where the
/// book first met and last saw them. Read from the book's own text, not made by the model.
struct WhoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var teller: WhoTeller
    @ObservedObject private var narrator = RecapNarrator.shared
    let name: String
    let book: String
    private let bookID: UUID
    /// The reader's read-aloud voice (nil: Automatic) and speed, which Listen speaks with.
    private let voiceID: String?
    private let rate: Double
    let load: () async -> [StoryChapter]
    @State private var chapters: [StoryChapter] = []

    init(name: String, book: String, bookID: UUID, voiceID: String? = nil, rate: Double = 1,
         load: @escaping () async -> [StoryChapter]) {
        let teller = WhoTeller(bookID: bookID)
        #if DEBUG
        // the simulator run has no model: an answer made up, to photograph the sheet; where they were
        // met is read from made-up prose by the real code
        if let sheet = DebugScenario.readerSheet, ["who", "wholisten"].contains(sheet) {
            teller.debugFill(trail: StoryRecap.found(name, in: StoryPeople.debugChapters.map { (title: $0.title, text: $0.text) }).trail)
        }
        #endif
        _teller = StateObject(wrappedValue: teller)
        self.name = name
        self.book = book
        self.bookID = bookID
        self.voiceID = voiceID
        self.rate = rate
        self.load = load
    }

    private var refused: Bool {
        if case let .failed(message) = teller.phase { return message == StoryTeller.describe(StoryAI.Failure.declined) }
        return false
    }

    /// What Listen says: the name and then the answer, once there is one.
    private var blocks: [StoryListen.Block] {
        if case let .answered(answer, _) = teller.phase { return StoryListen.who(name: name, answer: answer) }
        return []
    }

    private func toggleListening() {
        if narrator.active {
            narrator.stop()
        } else {
            narrator.play(blocks, voiceID: voiceID, rate: rate, book: bookID)
        }
    }

    var body: some View {
        NavigationStack {
            PTList {
                if let note = StoryServerSection.note(afterRefusal: refused) {
                    Section { Label(note, systemImage: "info.circle").font(.subheadline).foregroundStyle(.secondary) }
                }
                if let trail = teller.trail {
                    Section {
                        Label(trail, systemImage: "book.pages")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                switch teller.phase {
                case .looking:
                    ProgressView("Looking through what you’ve read…")
                case let .writing(answer, mentions), let .answered(answer, mentions):
                    Section {
                        Text(answer).textSelection(.enabled)
                            // tinted while it is read to the reader
                            .listRowBackground(narrator.speakingID == StoryListen.whoID ? Color.ptAccent.opacity(0.14) : nil)
                    } footer: {
                        Text("From \(mentions == 1 ? "one passage" : "\(mentions) passages") you’ve read. Nothing past your place is used. It can get things wrong.")
                    }
                case let .failed(message):
                    Section {
                        Label(message, systemImage: "questionmark.circle")
                            .foregroundStyle(.secondary)
                        Button {
                            teller.ask(about: name, book: book, chapters: chapters)
                        } label: {
                            Label("Try Again", systemImage: "arrow.clockwise")
                        }
                        .disabled(chapters.isEmpty)
                    }
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { toggleListening() } label: {
                        Image(systemName: narrator.active ? "stop.fill" : "speaker.wave.2.fill")
                    }
                    .disabled(!narrator.active && blocks.isEmpty)
                    .accessibilityLabel(narrator.active ? "Stop listening" : "Listen to the answer")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: StoryServerSection.isReady) {
                #if DEBUG
                // a made-up answer (see `init`): nothing to ask; `wholisten` is photographed mid-reading
                if case .answered = teller.phase {
                    if DebugScenario.readerSheet == "wholisten" { narrator.debugPose(StoryListen.whoID) }
                    return
                }
                #endif
                guard StoryServerSection.isReady else { return }
                let loaded = await load()
                guard !Task.isCancelled else { return }
                chapters = loaded
                teller.ask(about: name, book: book, chapters: loaded)
            }
            .onDisappear {
                teller.cancel()
                narrator.stop()
            }
        }
        .presentationDetents([.medium, .large])
    }
}
