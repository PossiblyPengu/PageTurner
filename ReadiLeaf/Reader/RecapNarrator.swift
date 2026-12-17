import AVFoundation
import NaturalLanguage

/// Reads "The Story So Far" and a "Who's This?" answer aloud, in the voice the reader reads aloud with. The recap is a few paragraphs, said one
/// after another (`StoryListen.blocks`): a device voice is given them all at once and goes on without a gap; a neural
/// voice makes the next while it says the one before, so there is no silence between chapters.
///
/// One for the whole app (like `SpeechPreview`): an `AVSpeechSynthesizer` must not be freed while iOS is still calling
/// back into it, and only one thing speaks at a time. An audiobook or read-aloud in progress gives way when it starts
/// (`AudioFocus`), as it does for a voice sample.
@MainActor
final class RecapNarrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = RecapNarrator()

    /// Listening is under way: from the press of the button, before the first word — a neural voice makes the first
    /// paragraph first.
    @Published private(set) var active = false
    /// The paragraph being said (`StoryListen.Block.id`), which the sheet lights.
    @Published private(set) var speakingID: String?

    private nonisolated static let owner = "story-recap"

    private let synthesizer = AVSpeechSynthesizer()
    /// What a device voice has been given and has not finished, each with its block. Held, so that a late callback
    /// for an older one is told from this run's by identity.
    private var queued: [(utterance: AVSpeechUtterance, id: String)] = []
    private var neuralTask: Task<Void, Never>?
    /// The run being listened to: a neural run that outlives its stop is not this one's.
    private var run = 0

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    private enum Chosen {
        case neural(NeuralVoiceIndex.Entry)
        case device(AVSpeechSynthesisVoice?)
    }

    /// Say `blocks` in `voiceID`'s voice (nil: Automatic) at `rate`. `book` is whose taught pronunciations apply.
    func play(_ blocks: [StoryListen.Block], voiceID: String?, rate: Double, book: UUID) {
        stop()
        // the words the reader taught the voice (a character's name) go in before the text is cleaned for speech
        PronunciationStore.shared.reading(book)
        let spoken = blocks.map { (id: $0.id, text: SpeechText.spoken($0.text)) }.filter { !$0.text.isEmpty }
        guard !spoken.isEmpty else { return }
        let language = NLLanguageRecognizer.dominantLanguage(for: blocks.map(\.text).joined(separator: " "))?.rawValue
        run += 1
        begin()
        active = true
        switch Self.choose(voiceID, language: language) {
        case let .neural(entry): speakNeural(spoken, entry: entry, rate: rate, language: language, token: run)
        case let .device(voice): speakDevice(spoken, voice: voice, rate: rate)
        }
    }

    func stop() {
        guard active else { return }
        run += 1
        neuralTask?.cancel()   // which also silences the player
        neuralTask = nil
        queued.removeAll()
        synthesizer.stopSpeaking(at: .immediate)
        finish()
    }

    // MARK: Which voice

    /// The reader's voice — when it speaks the language the recap is in (the model may well answer in English for a
    /// book in French, which a French voice would mangle) — else the phone's own for that language. Automatic goes to
    /// a downloaded neural voice for the language, as the reader's does.
    private static func choose(_ id: String?, language: String?) -> Chosen {
        let store = NeuralVoiceStore.shared
        if let id {
            if let voice = store.catalog.voice(withID: id), store.isInstalled(voice),
               StoryListen.voiceFits(voiceLanguage: voice.language, textLanguage: language),
               let entry = store.index.entry(forID: voice.id(withSpeaker: NeuralVoice.speaker(fromID: id) ?? 0))
            {
                return .neural(entry)
            }
            if let device = SystemVoices.installed().first(where: { $0.id == id }),
               StoryListen.voiceFits(voiceLanguage: device.language, textLanguage: language)
            {
                return .device(AVSpeechSynthesisVoice(identifier: id))
            }
        } else if let base = language.map(SpeechVoices.baseLanguage),
                  let entry = store.index.all
                      .filter({ SpeechVoices.baseLanguage($0.voice.language) == base })
                      .max(by: { $0.voice.quality < $1.voice.quality })
        {
            return .neural(entry)
        }
        return .device(SystemVoices.automatic(for: language))
    }

    // MARK: A device voice

    private func speakDevice(_ blocks: [(id: String, text: String)], voice: AVSpeechSynthesisVoice?, rate: Double) {
        for block in blocks {
            let utterance = AVSpeechUtterance(string: block.text)
            utterance.voice = voice
            utterance.rate = SpeechRateMap.avRate(forMultiplier: rate)
            // a breath between the story and a chapter, and between chapters
            utterance.postUtteranceDelay = 0.5
            queued.append((utterance, block.id))
            synthesizer.speak(utterance)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in self.began(utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended(utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended(utterance) }
    }

    private func began(_ utterance: AVSpeechUtterance) {
        if let hit = queued.first(where: { $0.utterance === utterance }) { speakingID = hit.id }
    }

    private func ended(_ utterance: AVSpeechUtterance) {
        // not one of this run's (stopped, or an older run): nothing to say about it
        guard let i = queued.firstIndex(where: { $0.utterance === utterance }) else { return }
        queued.remove(at: i)
        if queued.isEmpty { finish() }
    }

    // MARK: A neural voice

    private func speakNeural(_ blocks: [(id: String, text: String)], entry: NeuralVoiceIndex.Entry, rate: Double,
                             language: String?, token: Int) {
        neuralTask = Task { [weak self] in
            func make(_ i: Int, ahead: Bool) -> Task<NeuralSynth.Audio?, Never> {
                Task {
                    try? await NeuralSynth.shared.generate(
                        text: blocks[i].text, directory: entry.directory, info: entry.info, sid: entry.sid, ahead: ahead)
                }
            }
            var next: Task<NeuralSynth.Audio?, Never>? = make(0, ahead: false)
            for i in blocks.indices {
                guard !Task.isCancelled else { break }
                guard let audio = await next?.value else {
                    // the voice could not make this paragraph (its files, or no room to work in): the phone's own voice
                    // reads from here, rather than the button going quiet with nothing said
                    if !Task.isCancelled, let self, self.run == token {
                        self.neuralTask = nil
                        self.speakDevice(Array(blocks[i...]), voice: SystemVoices.automatic(for: language), rate: rate)
                        return
                    }
                    break
                }
                // the next is made while this one is said
                next = i + 1 < blocks.count ? make(i + 1, ahead: true) : nil
                guard let self, self.run == token, !Task.isCancelled else { break }
                self.speakingID = blocks[i].id
                NeuralPlayer.shared.speed = rate
                _ = await withTaskCancellationHandler {
                    await NeuralPlayer.shared.play(audio.samples, sampleRate: audio.sampleRate)
                } onCancel: {
                    Task { @MainActor in NeuralPlayer.shared.stop() }
                }
                // a breath between one paragraph and the next
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            next?.cancel()
            guard let self, self.run == token else { return }
            self.neuralTask = nil
            self.finish()
        }
    }

    // MARK: Audio session

    private func finish() {
        active = false
        speakingID = nil
        AudioFocus.shared.unregister(Self.owner)
        guard AudioFocus.shared.isIdle else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// An audiobook or read-aloud in progress gives way, and the sound is allowed on the silent switch.
    private func begin() {
        AudioFocus.shared.register(Self.owner, pause: { [weak self] in self?.stop() })
        AudioFocus.shared.claim(Self.owner)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
    }

    #if DEBUG
    /// The simulator run's photograph of the sheet while it is being read to: no sound, only the state.
    func debugPose(_ id: String) {
        active = true
        speakingID = id
    }
    #endif
}
