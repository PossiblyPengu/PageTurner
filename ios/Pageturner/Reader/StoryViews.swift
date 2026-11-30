import SwiftUI

/// "The Story So Far" (More menu): the story in a paragraph, and chapter by chapter, from what has been read —
/// made on the phone by Apple's model (`StoryTeller`), and never from anything past the reader's place. It can be
/// read aloud (`RecapNarrator`), in the voice the reader reads aloud with.
struct StorySoFarSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var teller: StoryTeller
    @ObservedObject private var narrator = RecapNarrator.shared
    private let bookID: UUID
    /// The reader's read-aloud voice (nil: Automatic) and speed, which Listen speaks with.
    private let voiceID: String?
    private let rate: Double
    private let load: () async -> [StoryChapter]
    @State private var chapters: [StoryChapter] = []

    init(bookID: UUID, title: String, voiceID: String? = nil, rate: Double = 1, load: @escaping () async -> [StoryChapter]) {
        let teller = StoryTeller(bookID: bookID, bookTitle: title)
        #if DEBUG
        // the simulator run has no Apple Intelligence: a recap made up, to photograph the sheet
        if let sheet = DebugScenario.readerSheet, ["story", "storylisten"].contains(sheet) { teller.debugFill() }
        #endif
        _teller = StateObject(wrappedValue: teller)
        self.bookID = bookID
        self.voiceID = voiceID
        self.rate = rate
        self.load = load
    }

    /// What Listen says: what the sheet shows, in the order it shows it.
    private var blocks: [StoryListen.Block] {
        StoryListen.blocks(story: teller.story, chapters: teller.recaps.map {
            .init(id: $0.id, title: $0.chapter, summary: $0.summary, partial: $0.partial, declined: $0.declined)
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
            List {
                if let story = teller.story {
                    Section("In Short") {
                        Text(story).textSelection(.enabled)
                            .id(StoryListen.storyID)
                            .listRowBackground(lit(StoryListen.storyID))
                    }
                }
                progress
                if !teller.recaps.isEmpty {
                    Section("Chapter by Chapter") {
                        ForEach(teller.recaps) { recap in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recap.partial ? "\(recap.chapter) (so far)" : recap.chapter)
                                    .font(.subheadline.weight(.semibold))
                                Text(recap.summary)
                                    .font(.subheadline)
                                    .foregroundStyle(recap.declined ? .secondary : .primary)
                            }
                            .padding(.vertical, 2)
                            .id(recap.id)
                            .listRowBackground(lit(recap.id))
                        }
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
                    Text("Made on this iPhone by Apple Intelligence from what you’ve read so far, and nothing after it. It can get things wrong.")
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
                    .disabled(!narrator.active && blocks.isEmpty)
                    .accessibilityLabel(narrator.active ? "Stop listening" : "Listen to the story so far")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                #if DEBUG
                // a made-up recap (see `init`): nothing to load or make; `storylisten` is photographed mid-sentence
                if teller.phase == .done {
                    if DebugScenario.readerSheet == "storylisten", let second = teller.recaps.dropFirst().first {
                        narrator.debugPose(second.id)
                    }
                    return
                }
                #endif
                chapters = await load()
                teller.tell(chapters, fromStart: false)
            }
            .onDisappear {
                teller.cancel()
                narrator.stop()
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
        case let .failed(message):
            Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) }
        case .done:
            EmptyView()
        }
    }
}

/// "Who's This?" (the selection menu): what the passages read so far say about a name, from Apple's model.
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

    init(name: String, book: String, bookID: UUID, voiceID: String? = nil, rate: Double = 1,
         load: @escaping () async -> [StoryChapter]) {
        let teller = WhoTeller()
        #if DEBUG
        // the simulator run has no Apple Intelligence: an answer made up, to photograph the sheet
        if let sheet = DebugScenario.readerSheet, ["who", "wholisten"].contains(sheet) { teller.debugFill() }
        #endif
        _teller = StateObject(wrappedValue: teller)
        self.name = name
        self.book = book
        self.bookID = bookID
        self.voiceID = voiceID
        self.rate = rate
        self.load = load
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
            List {
                switch teller.phase {
                case .looking:
                    ProgressView("Looking through what you’ve read…")
                case let .answered(answer, mentions):
                    Section {
                        Text(answer).textSelection(.enabled)
                            // tinted while it is read to the reader
                            .listRowBackground(narrator.speakingID == StoryListen.whoID ? Color.ptAccent.opacity(0.14) : nil)
                    } footer: {
                        Text("From \(mentions == 1 ? "one passage" : "\(mentions) passages") you’ve read, by Apple Intelligence on this iPhone. Nothing past your place is used. It can get things wrong.")
                    }
                case let .failed(message):
                    Label(message, systemImage: "questionmark.circle").foregroundStyle(.secondary)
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
            .task {
                #if DEBUG
                // a made-up answer (see `init`): nothing to ask; `wholisten` is photographed mid-reading
                if case .answered = teller.phase {
                    if DebugScenario.readerSheet == "wholisten" { narrator.debugPose(StoryListen.whoID) }
                    return
                }
                #endif
                teller.ask(about: name, book: book, chapters: await load())
            }
            .onDisappear {
                teller.cancel()
                narrator.stop()
            }
        }
        .presentationDetents([.medium, .large])
    }
}
