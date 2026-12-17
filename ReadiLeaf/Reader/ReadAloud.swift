import AVFoundation
import Combine
import MediaPlayer
import ReadiumNavigator
import ReadiumShared
import UIKit

/// Tunes every utterance a system voice is asked to say (the engines have no rate
/// setting, and asking iOS for "a voice for this language" answers with the compact
/// default even when a better one is installed).
final class SpeechTuning {
    /// 1 = the voice's normal pace.
    var multiplier: Double = 1.0
    /// The voice the reader picked, if any: the one thing never to second-guess.
    var chosenVoiceID: String?
    private lazy var installed = SystemVoices.installed()

    func tune(_ utterance: AVSpeechUtterance) {
        utterance.rate = SpeechRateMap.avRate(forMultiplier: multiplier)
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0
        // Not the chosen voice (no choice, or a voice for another language than this
        // passage): "Automatic" — the best Enhanced/Premium voice for its language.
        guard let voice = utterance.voice, voice.identifier != chosenVoiceID,
              let better = SpeechVoices.upgrade(
                  for: voice.language, among: installed, preferred: Locale.preferredLanguages),
              better.id != voice.identifier,
              let upgraded = AVSpeechSynthesisVoice(identifier: better.id)
        else { return }
        utterance.voice = upgraded
    }
}

/// Read-aloud on `SpeechSynthesizer` (Readium's play loop, kept to the main thread) and the system or neural voices.
/// Speech runs through AVSpeechSynthesizer on a .playback audio session, so it
/// keeps going with the screen locked and shows on the lock screen.
@MainActor
final class ReadAloud: NSObject, ObservableObject {
    @Published private(set) var isActive = false   // controls shown
    @Published private(set) var isPlaying = false
    @Published private(set) var rate: Double
    /// Seconds left on the sleep timer, nil when unset.
    @Published private(set) var sleepRemaining: TimeInterval?
    /// Estimated seconds of narration left in the book, once enough of it has
    /// played to judge; nil before that.
    @Published private(set) var estimatedRemaining: TimeInterval?
    /// How far through the book the voice is, 0…1 — what the read-aloud bar and the strip draw their line from.
    /// Taken from the sentence being said, so it moves with the voice; the reader's saved place
    /// (`book.progression`) is written at most every 20 s while it reads and lags behind it.
    @Published private(set) var progression: Double?

    private let publication: Publication
    private weak var navigator: VisualNavigator?
    private let synthesizer: SpeechSynthesizer
    private let tuning: SpeechTuning
    private let neural: NeuralTTSEngine
    private let composite: CompositeTTSEngine
    private let startup = AudioStartup()
    /// The library record's values — the publication's own metadata can name
    /// a different edition than the title the user edited.
    private let displayTitle: String
    private let displayAuthor: String

    /// What is being said now: the sentence, and the word in it.
    private struct Spoken: Equatable {
        var sentence: Locator?
        var word: Locator?

        /// The "word" is the whole of a sentence of several: the voice (or a neural voice told to follow
        /// only the sentence) named no word. That is no word to mark, and no line.
        var wordIsTheSentence: Bool {
            guard let said = word?.text.highlight, said == sentence?.text.highlight else { return false }
            return SpokenWords.words(in: said).count > 1
        }
    }

    /// Not `@Published`: it changes with every word, and nothing drawn in SwiftUI shows it — published, the
    /// controls and the now-playing strip were laid out again three or four times a second for nothing.
    private let spokenSubject = CurrentValueSubject<Spoken, Never>(Spoken())
    private var spoken: Spoken {
        get { spokenSubject.value }
        set {
            let wasSaying = spokenSubject.value.sentence
            spokenSubject.send(newValue)
            // the book's own progress, once per sentence (the word changes three times a second and moves nothing)
            if newValue.sentence != wasSaying, let place = newValue.sentence?.locations.totalProgression {
                let shown = NarrationProgress.fraction(place)
                if shown != progression { progression = shown }
            }
        }
    }
    /// Sentences said since the voice last started — for the memory line in the log.
    private var sentencesSaid = 0
    /// The look taken ten seconds after the app is back in front (`checkUpSoon`).
    private var checkUpTask: Task<Void, Never>?
    /// The sentence a voice has named a word of, and the wait for it to: a voice that never does
    /// (some don't) would leave the first word lit for the whole sentence.
    private var namedAWordIn: Locator?
    private var wordTimeout: Task<Void, Never>?
    /// What is lit while it reads.
    @Published private(set) var highlights: ReadAloudHighlights
    /// Where a paged book is turned to, to follow the narration: the word being said.
    private let followTarget = PassthroughSubject<Locator, Never>()
    /// The sentence being said in a scrolling book, sent with every word: the page is kept with the spoken line
    /// (`followScrolling`), not jumped to each sentence.
    private let scrollNudge = PassthroughSubject<Locator, Never>()
    /// The last sentence a scrolling book was jumped to, so a page with no mark to measure is not jumped again with
    /// every word of it.
    private var scrolledTo: Locator?
    /// The reader has scrolled a scrolling book away from the line being said: the page is left where they put it,
    /// and the reader shows "Back to Narration" (`resumeFollowing`). Scrolling back to the line lets go of it too.
    @Published private(set) var followHeld = false
    /// "Back to Narration" was tapped while a nudge was on its way: it runs when that one is done, and what that
    /// one measured (the page still off the line) does not hold the follow again.
    private var recenterNext = false
    /// Where the follow is taking the page next; the newest send wins — a
    /// swallowed jump waits here for the retry, not back in the subject where
    /// removeDuplicates would drop it.
    private var pendingFollow: Locator?
    private var isTurning = false
    /// The page has just come back to the front and is waking: nothing moves it until `afterSettling` does.
    private var settling = false
    private var settleTask: Task<Void, Never>?
    /// The next move of the page is the one that catches it up after waking: made without the slide.
    private var followQuietly = false
    private var consecutiveFailures = 0
    private var subscriptions: Set<AnyCancellable> = []
    private var sleepTimer: Timer?
    private var sleepDeadline: Date?
    /// "Stop at the end of the chapter": the chapter armed when asked. Armed while no
    /// sentence has named one yet — the first that does takes it.
    private var sleepChapterID: String?
    /// How far into the book the armed chapter was when it was armed: only a sentence past it rings the bell, so a
    /// step back into the chapter before (and on again) does not stop the voice.
    private var sleepChapterFrom: Double?
    /// The chapter a locator is in — wired by the reader, which knows the contents.
    var chapterID: ((Locator) -> String?)?
    /// A chapter-end bell is armed (the countdown kind publishes `sleepRemaining` instead).
    @Published private(set) var sleepAtChapterEnd = false
    /// The navigator that takes decorations — kept so a Low Power Mode change
    /// can repaint without waiting for the next spoken thing.
    private var decorable: DecorableNavigator?
    private var lowPowerObserver: NSObjectProtocol?
    /// A voice model is the biggest single thing the app holds (~60 MB): a memory
    /// warning gives it back at once; the next sentence loads it again.
    private var memoryObserver: NSObjectProtocol?
    /// A call or Siri taking the session makes iOS cancel the utterance — and Readium's
    /// AVTTSEngine reports a cancel as finished, so without this the synthesizer walks
    /// silently through sentences nobody hears, and three of those read as failures that
    /// drop the chosen voice. The session's interruption notice is the real signal.
    private var interruptionObserver: NSObjectProtocol?
    /// Headphones pulled out, a Bluetooth speaker gone: the voice pauses rather than carry on out of the phone's
    /// speaker. The audiobook player and the neural voice's own player did; a device voice (AVSpeechSynthesizer) read
    /// on out loud.
    private var routeObserver: NSObjectProtocol?
    /// When an interruption that paused mid-sentence narration began: `.ended` resumes
    /// only a pause this made while speaking, and only if it wasn't an age ago.
    private var interruptedWhilePlaying: Date?
    /// Seconds actually spoken this session (pauses don't count) — the lock
    /// screen's clock is estimated from how fast the narration moves.
    private var playedSeconds: TimeInterval = 0
    private var lastTickAt: Date?
    /// Where narration began, for the estimate's progress baseline.
    private var startProgression: Double?
    private var currentProgression: Double = 0
    /// Estimated seconds the whole book takes to read aloud, once enough of it
    /// has played to judge; nil before that.
    private var estimatedDuration: TimeInterval?
    private var artworkItem: MPMediaItemArtwork?
    /// A failed cover fetch doesn't retry every sentence — once is enough.
    private var artworkTried = false

    /// Surfaces problems the caller should show (e.g. utterances keep failing).
    var onError: ((String) -> Void)?
    /// Called when the session ends, however it ended (the reader, the sleep timer, repeated failures).
    var onStopped: (() -> Void)?
    /// Called when a chosen voice proved unusable and was dropped for the
    /// automatic one — the caller should clear its persisted voice setting.
    var onVoiceFallback: (() -> Void)?
    /// Called for each sentence begun while the page is not on screen — the narration has carried the reader's
    /// place to it, and nothing else will say so.
    var onNarrated: ((Locator) -> Void)?
    /// Called with each stretch the voice spoke: its seconds, the speed it was said at, and where in the book (0…1)
    /// it went from and to — the reader keeps them with its sitting (`VoiceTally`), on screen or not.
    var onSpoke: ((_ seconds: TimeInterval, _ rate: Double, _ from: Double, _ to: Double) -> Void)?
    /// The page is in front of the reader. Left (to another tab, or the library) the narration goes on, but
    /// nothing is chased, painted or measured per word on a page nobody sees; coming back catches the page up.
    private(set) var onScreen = true
    private var lastNarrated: Locator?
    /// Called once the page has been taken to the voice after the reader came back to the front: a page that was
    /// moved behind a locked screen is repainted then, when there is something to paint.
    var onPageCaughtUp: (() -> Void)?

    /// The one voice the app has. A second `begin` stops it first, whoever holds it — a voice whose reader was torn
    /// down with it still speaking is no one's to stop, and starting again beside it was two voices at once.
    private static var current: ReadAloud?
    /// The reader that holds this voice; nil once that reader is gone.
    weak var owner: AnyObject?
    /// The book being read, so another reader of it can tell the voice is its own.
    var bookID: UUID?
    /// The sentence being said now.
    var sentence: Locator? { spoken.sentence }

    #if DEBUG
    /// The app's one voice, for the simulator's checks (`ReadAloudHost.debugState`).
    static var debugCurrent: ReadAloud? { current }
    /// Whether the page is being kept with the voice, for the simulator's Open-in runs: marks sent keep rising while it is.
    var debugMarks: String {
        "marks=\(marksSent) skipped=\(marksSkipped) onScreen=\(onScreen) settling=\(settling) syncing=\(syncing) mark=\(markState)"
    }
    #endif

    /// A voice still going whose reader is gone: nobody's controls show it, and only whoever finds it can stop it.
    static var stray: ReadAloud? {
        guard let current, current.isActive, current.owner == nil else { return nil }
        return current
    }

    /// What the log should say of the voice, for the line written when the app comes back to the front.
    static var summary: String {
        guard let current else { return "no voice" }
        let state = current.isPlaying ? "speaking" : "paused"
        let reader = current.owner == nil ? ", no reader" : ""
        return state + reader
    }

    static func canSpeak(_ publication: Publication) -> Bool {
        SpeechSynthesizer.canSpeak(publication: publication)
    }

    init?(publication: Publication, navigator: VisualNavigator, settings: ReaderSettings,
          displayTitle: String, displayAuthor: String)
    {
        let tuning = SpeechTuning()
        tuning.multiplier = settings.speechRate
        tuning.chosenVoiceID = settings.voiceIdentifier
        // the voices iOS ships with, and the neural ones that have been downloaded
        let neural = NeuralTTSEngine(index: NeuralVoiceStore.shared.index)
        neural.speed = settings.speechRate
        // Low Power Mode drops the per-word work entirely: no word schedule,
        // no 30Hz playhead report, no mark repainted for every word
        neural.reportsWords = settings.highlights.needsWords && !LowPower.on
        let composite = CompositeTTSEngine(system: SystemTTSEngine(tuning: tuning), neural: neural)
        // the play loop on the main thread: Readium's ran it on a background one, racing read-aloud's reads of its state
        guard SpeechSynthesizer.canSpeak(publication: publication) else { return nil }
        let synthesizer = SpeechSynthesizer(
            publication: publication,
            config: .init(voiceIdentifier: settings.voiceIdentifier),
            engine: composite,
            tokenizerFactory: makeReadingTokenizer)

        self.publication = publication
        self.navigator = navigator
        self.synthesizer = synthesizer
        self.tuning = tuning
        self.neural = neural
        self.composite = composite
        // Automatic: a downloaded neural voice is the best voice there is for its language
        composite.preferNeural = settings.voiceIdentifier == nil
        self.displayTitle = displayTitle
        self.displayAuthor = displayAuthor
        rate = settings.speechRate
        highlights = settings.highlights
        super.init()
        synthesizer.delegate = self
        // the next sentences are made while this one is said: ask the book what they are
        let lookahead = SentenceLookahead(publication: publication)
        neural.upcoming = { [weak self] text in
            guard let self, case let .playing(utterance, range: _) = self.synthesizer.state, utterance.text == text else { return [] }
            return await lookahead.sentences(after: utterance, count: 2)
        }

        // light the sentence, the line and the word being spoken, as chosen
        if let decorable = navigator as? DecorableNavigator {
            self.decorable = decorable
            Publishers.CombineLatest(spokenSubject, $highlights)
                .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 }
                .sink { [weak self] _, _ in
                    // a page still waking is painted once, by `afterSettling`, with what is being said by then
                    guard let self, self.onScreen, !self.settling else { return }
                    self.syncMarks()
                }
                .store(in: &subscriptions)
            // iOS toggling Low Power Mode mid-book adds or drops the word marks
            // on the next repaint rather than the next open
            lowPowerObserver = NotificationCenter.default.addObserver(
                forName: LowPower.changed, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.updateWordReporting()
                    if self.onScreen { self.syncMarks() }
                }
            }
        }

        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { MemoryProbe.log("memory warning during read-aloud") }
            NeuralSynth.shared.unload()
        }

        // a call or an alarm takes the audio session: iOS cancels the utterance, which
        // AVTTSEngine passes on as finished — hold a real pause instead, then resume
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }
            let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            MainActor.assumeIsolated {
                guard let self else { return }
                switch type {
                case .began:
                    guard self.isActive else { return }
                    let wasPlaying = self.isPlaying
                    self.pauseForOtherAudio()
                    self.interruptedWhilePlaying = wasPlaying ? Date() : nil
                    Log.event("readaloud", "interrupted" + (wasPlaying ? " while speaking" : "") + Self.interruptionDetail(note))
                case .ended:
                    // a call, Siri or an alarm that is over: carry on, unless it has been so
                    // long that the reader has surely moved on (or they paused meanwhile)
                    defer { self.interruptedWhilePlaying = nil }
                    guard self.isActive, let at = self.interruptedWhilePlaying else {
                        Log.event("readaloud", "interruption over — not resuming: it wasn't speaking")
                        return
                    }
                    let after = Int(Date().timeIntervalSince(at))
                    guard options.contains(.shouldResume) else {
                        // iOS's call (music started elsewhere, say): the reader resumes by hand
                        Log.event("readaloud", "interruption over after \(after)s — not resuming: iOS didn't say to")
                        return
                    }
                    guard after < 300 else {
                        Log.event("readaloud", "interruption over after \(after)s — not resuming: too long")
                        return
                    }
                    Log.event("readaloud", "interruption over after \(after)s — resuming")
                    // resumed already (by hand, or from the lock screen): a toggle here would pause it
                    self.playPauseIfPaused()
                @unknown default: break
                }
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
            else { return }
            MainActor.assumeIsolated {
                guard let self, self.isActive, self.synthesizer.state.isPlaying else { return }
                Log.event("readaloud", "paused: the headphones or speaker it was playing through went away")
                self.pauseForOtherAudio()
            }
        }

        // follow the narration, turning pages mid-sentence when needed. The main queue, not the run loop: a
        // run-loop timer in the default mode stalls while a finger is on the page.
        followTarget
            .removeDuplicates()
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] locator in
                guard let self, self.onScreen else { return }
                self.pendingFollow = locator
                self.follow()
            }
            .store(in: &subscriptions)
        // a scrolling book keeps the spoken line on screen as it moves down the page
        scrollNudge
            .throttle(for: .milliseconds(300), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] sentence in
                guard let self, self.onScreen else { return }
                self.followScrolling(sentence)
            }
            .store(in: &subscriptions)
    }

    // MARK: - Following

    /// Turn the page to `pendingFollow`, newest target first. The navigator
    /// refuses a `go` while it is mid-jump or mid-turn — exactly when narration
    /// crosses a chapter — and a refused jump is what leaves the page a chapter
    /// behind the marks, so a no just waits a moment and goes again. A fresh
    /// target arriving meanwhile replaces the stale one rather than queueing.
    private func follow() {
        // the page was just brought back: the catch-up (`afterSettling`) moves it, once, to where the voice is now
        guard !settling, !isTurning, let navigator else { return }
        // the first move after waking is made without the slide: a chapter slid into a view that is still waking
        // was the blank page
        let woke = followQuietly
        followQuietly = false
        isTurning = true
        Task { @MainActor in
            var quiet = woke
            var attempts = 0
            while let locator = pendingFollow, attempts < 15 {
                pendingFollow = nil
                attempts += 1
                // the slide is for a turn that is going well: a page that has been hard to turn is moved without it
                // (a long smooth scroll to catch up left the web view half painted)
                let slide = !quiet && goFailures == 0
                // the wait is bounded: a webview suspended behind a locked screen can leave
                // a go unanswered for good, which would hold the follow shut on isTurning
                if await bounded(8, { await navigator.go(to: locator, options: NavigatorGoOptions(animated: slide)) }) == true {
                    attempts = 0
                    quiet = false
                    goFailures = 0
                } else {
                    goFailures += 1
                    pendingFollow = pendingFollow ?? locator
                    // Readium refuses every move while one it began has not finished, and a move that never finishes
                    // (its page never loaded, its web view stopped answering) refuses them all for good
                    if goFailures >= 6 { pageIsStuck("\(goFailures) turns in a row were refused or never answered") }
                    try? await Task.sleep(nanoseconds: 400_000_000)
                }
            }
            isTurning = false
            if woke { onPageCaughtUp?() }
        }
    }

    /// The reader has just come back to the front (the phone was unlocked, or another tab left): the page's web views
    /// are still waking, and a page moved the instant the app is active — a chapter loaded into a view nobody has
    /// painted — is the blank one. So the catch-up waits a moment, and only the newest place is gone to.
    private func afterSettling(_ work: @escaping @MainActor () -> Void) {
        settleTask?.cancel()
        settling = true
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self else { return }
            self.settling = false
            guard self.onScreen else { return }
            work()
        }
    }

    /// A scrolling book: keep the line being said on screen. While the voice is in the chapter on screen the page
    /// is only nudged — when the spoken line nears the top or bottom it is brought up to a little above the middle,
    /// so the page moves in steps the eye can follow rather than with every sentence. A reader who has just
    /// touched the page is left where they are for a few seconds. The voice in another chapter (or no mark of it on
    /// this page) is jumped to, and the line then put in the middle.
    ///
    /// Readium's `evaluateJavaScript` hands back what a script returns there and then — it does not wait for a
    /// promise — so the script measures and scrolls in one go, and the waiting for a mark to be painted is done here.
    private func followScrolling(_ sentence: Locator, recenter: Bool = false) {
        guard !settling, !isTurning, let epub = navigator as? EPUBNavigatorViewController else { return }
        isTurning = true
        Task { @MainActor in
            defer {
                isTurning = false
                if recenterNext, onScreen, let sentence = spoken.sentence {
                    recenterNext = false
                    followScrolling(sentence, recenter: true)
                }
            }
            if epub.currentLocation?.href.isEquivalentTo(sentence.href) == true {
                for attempt in 0 ..< 3 {
                    // a mark is painted a frame or two after the voice moves on
                    if attempt > 0 { try? await Task.sleep(nanoseconds: 120_000_000) }
                    switch await bounded(5, { await self.keepSpokenInView(on: epub, center: recenter) }) ?? "none" {
                    case "none": continue
                    case "held":
                        if !recenterNext { followHeld = true }
                        return
                    case "wait": return
                    default: followHeld = false; return
                    }
                }
            }
            // a reader who has scrolled away is not taken to the next chapter either
            guard !followHeld || recenter else { return }
            guard sentence != scrolledTo, let place = sentence.followable,
                  await bounded(8, { await epub.go(to: place, options: NavigatorGoOptions(animated: false)) }) == true
            else { return }
            scrolledTo = sentence
            followHeld = false
            for _ in 0 ..< 10 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if await bounded(5, { await self.keepSpokenInView(on: epub, center: true) }) != "none" { return }
            }
            // no mark to measure (every highlight is off): `go` left the sentence at the very top
            _ = await bounded(3, { await epub.evaluateJavaScript("window.scrollBy({ top: -window.innerHeight * 0.4 })") })
        }
    }

    /// "Back to Narration": the page goes to the line being said, and follows it again.
    func resumeFollowing() {
        followHeld = false
        guard let sentence = spoken.sentence else { return }
        scrolledTo = nil
        // a nudge under way would drop this one (and answer "held" for the page as it was): it runs after
        if isTurning {
            recenterNext = true
            return
        }
        followScrolling(sentence, recenter: true)
    }

    /// The spoken line's mark, measured and — if it is near an edge, or `center` asks — scrolled to 40% down the
    /// screen. Answers "none" (no mark on this page), "held" (the reader has scrolled the page off the spoken line),
    /// "wait" (they are on it, finger still busy), "moved" or "shown". The mark queried is the band — painted first
    /// in its group, or the word's when no band is on — not the decoration's own wrapper: a group container holds a
    /// plain div per item that sits at the end of the document; only the absolutely-positioned children carry
    /// `data-writing-mode`.
    private func keepSpokenInView(on navigator: EPUBNavigatorViewController, center: Bool) async -> String {
        let script = """
        (function() {
          var w = window;
          if (!w.__ptFollow) {
            w.__ptFollow = { touched: 0 };
            var note = function() { w.__ptFollow.touched = Date.now(); };
            ['touchstart', 'touchmove', 'touchend'].forEach(function(name) {
              document.addEventListener(name, note, { passive: true, capture: true });
            });
          }
          var el = document.querySelector('[data-group="tts-word"] [data-writing-mode]')
                || document.querySelector('[data-group="tts"] [data-writing-mode]');
          if (!el) { return 'none'; }
          var center = \(center ? "true" : "false");
          var h = window.innerHeight, r = el.getBoundingClientRect(), mid = r.top + r.height / 2;
          if (center) {
            w.__ptFollow.resumed = Date.now();
          } else if (w.__ptFollow.touched > (w.__ptFollow.resumed || 0)) {
            // the reader has moved the page: off the spoken line, it stays where they put it; back on it (and the
            // finger lifted a moment), following takes over again
            if (mid < h * 0.1 || mid > h * 0.9) { return 'held'; }
            if (Date.now() - w.__ptFollow.touched < 1500) { return 'wait'; }
            w.__ptFollow.resumed = Date.now();
          }
          if (center || mid < h * 0.15 || mid > h * 0.7) {
            window.scrollBy({ top: mid - h * 0.4, behavior: center ? 'auto' : 'smooth' });
            return 'moved';
          }
          return 'shown';
        })()
        """
        return ((try? await navigator.evaluateJavaScript(script).get()) as? String) ?? "none"
    }

    // MARK: - Controls

    var isFollowingNarration: Bool { isTurning }

    private func registerAudio() {
        AudioFocus.shared.register(
            "readaloud", pause: { [weak self] in self?.pauseForOtherAudio() },
            remote: RemoteControls.Handlers(
                play: { [weak self] in self?.playPauseIfPaused() },
                pause: { [weak self] in self?.pauseForOtherAudio() },
                toggle: { [weak self] in self?.playPause() },
                next: { [weak self] in self?.next() },
                previous: { [weak self] in self?.previous() },
                refresh: { [weak self] in self?.publishNowPlaying() }))
    }

    private func playPauseIfPaused() {
        guard !synthesizer.state.isPlaying else { return }
        playPause()
    }

    /// Another sound claimed the stage (or the voice sheet opened): hold the narration where it is.
    private func pauseForOtherAudio() {
        startup.cancel()
        synthesizer.pause()
    }

    /// Start from the first sentence on screen.
    func start() {
        begin(locate: { [weak self] in
            guard let self else { return nil }
            return await self.firstOnScreen() ?? self.navigator?.currentLocation
        })
    }

    /// The ask `firstOnScreen` is waiting on, woken without an answer when the page is left.
    private var askingPage: PendingBox<Locator?>?
    /// How long a page in front is given to say where its first sentence is.
    private nonisolated static let askLimit: Double = 12

    /// The first sentence the page has on screen — asked only of a page in front, and given up on when the reader is
    /// left (or the phone locked) while the page has not answered. Readium waits for the page to finish loading and
    /// then for its script, and a page out of the window may answer only once it is back: Play pressed with the page
    /// still loading, then Back, was a voice that never began — the strip offering Play, and Play asking the hidden
    /// page again. The navigator's own place (the start of the page) stands in then.
    private func firstOnScreen() async -> Locator? {
        guard onScreen, navigator != nil else { return nil }
        let box = PendingBox<Locator?>()
        askingPage = box
        Task { @MainActor [weak self] in
            box.value = await self?.navigator?.firstVisibleElementLocator()
            box.answered = true
            box.wake()
        }
        if !box.answered {
            let limit = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(Self.askLimit * 1_000_000_000))
                box.wake()
            }
            // a start cancelled meanwhile (Stop, or Play again) stops waiting too
            await withTaskCancellationHandler {
                await withCheckedContinuation { box.waiter = $0 }
            } onCancel: {
                Task { @MainActor in box.wake() }
            }
            limit.cancel()
        }
        if askingPage === box { askingPage = nil }
        guard box.answered else {
            if Task.isCancelled { return nil }
            Log.event("readaloud", onScreen
                ? "the page didn't say where its first sentence is in \(Int(Self.askLimit)) s — starting at the page's place"
                : "the reader was left before the page said where its first sentence is — starting at the page's place")
            return nil
        }
        return box.value ?? nil
    }

    /// Start at a locator the reader picked (a text selection) rather than the screen's first.
    func start(from locator: Locator) {
        begin(locate: { locator })
    }

    private func begin(locate: @escaping @MainActor () async -> Locator?) {
        interruptedWhilePlaying = nil
        // one voice: another one still going (an earlier session of this reader's, or one whose reader is gone) is
        // stopped before this one speaks, so two never overlap
        if let other = Self.current, other !== self {
            Log.event("readaloud", "another voice was still going (\(Self.summary)) — stopped before this one began")
            #if DEBUG
            NSLog("PTSecondVoice %@", Self.summary)
            #endif
            other.stop()
        }
        Self.current = self
        // the words taught for this book, over every book's
        PronunciationStore.shared.reading(bookID)
        startStallWatch()
        rearmChapterBell()
        registerAudio()
        AudioFocus.shared.claim("readaloud")
        isActive = true
        // a neural voice's model takes a moment to load — have it ready before the first ask
        composite.warmVoice(
            synthesizer.config.voiceIdentifier,
            bookLanguage: publication.metadata.language?.code.bcp47)
        startup.start(locate: locate, play: { [weak self] start in
            self?.synthesizer.start(from: start)
        })
        publishNowPlaying()
    }

    func playPause() {
        // the reader has taken over: an interruption ending later is not theirs to undo
        interruptedWhilePlaying = nil
        switch synthesizer.state {
        case .stopped:
            start()
        case .playing:
            pauseForOtherAudio()
        case .paused:
            // about to speak again: take focus from anything else
            AudioFocus.shared.claim("readaloud")
            synthesizer.resume()
        }
    }

    /// Skipping while paused speaks — take the stage back first.
    func next() {
        interruptedWhilePlaying = nil
        AudioFocus.shared.claim("readaloud")
        synthesizer.next()
    }

    func previous() {
        interruptedWhilePlaying = nil
        AudioFocus.shared.claim("readaloud")
        synthesizer.previous()
    }

    deinit {
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    }

    func stop() {
        startup.cancel()
        checkUpTask?.cancel()
        interruptedWhilePlaying = nil
        // the sound is the app's one voice's: a voice that was replaced already (its stop reported late) must not cut
        // off the one that replaced it
        let theVoice = Self.current === self || Self.current == nil
        if Self.current === self { Self.current = nil }
        logSession("session ended")
        stallWatch?.cancel()
        stallWatch = nil
        markState = "none"
        clearInPage()
        // the next session asks the page afresh
        refusals = 0
        refusedSentence = nil
        synthesizer.stop()
        // cut here and now, not left to the cancelled sentence's own hop to the player: a voice started straight
        // after must not find the old one's audio still queued
        if theVoice {
            NeuralPlayer.shared.stop()
            SystemTTSEngine.silence()
        }
        // the synthesizer tells us it has stopped in a moment — by then this may be gone, and the
        // marks would stay on the page
        wordTimeout?.cancel()
        namedAWordIn = nil
        progression = nil
        spoken = Spoken()
        // taken off here, on screen or not: the painting sink skips a page nobody is looking at, and a
        // stop behind a locked screen (the sleep timer) left the marks there for the unlock
        if let decorable {
            decorable.apply(decorations: [], in: "tts")
            decorable.apply(decorations: [], in: "tts-word")
            painted = ([], [])
        }
        pendingFollow = nil
        neural.reset()
        NeuralSynth.shared.unload()   // the model's memory back
        AudioFocus.shared.unregister("readaloud")
        isActive = false
        setSleepTimer(minutes: nil)
        onStopped?()
    }

    // MARK: - Sleep timer

    /// Stop read-aloud after the given number of minutes; nil cancels — and cancels a
    /// chapter-end bell too: only one bell is ever set. One bell rung once at the
    /// deadline — the label refreshes on each spoken sentence (`noteProgression`).
    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepChapterID = nil
        sleepChapterFrom = nil
        sleepAtChapterEnd = false
        guard let minutes, minutes > 0 else {
            sleepDeadline = nil
            sleepRemaining = nil
            return
        }
        let deadline = Date().addingTimeInterval(TimeInterval(minutes) * 60)
        sleepDeadline = deadline
        sleepRemaining = deadline.timeIntervalSinceNow
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let deadline = self.sleepDeadline, Date() >= deadline else { return }
                self.stop()   // stop() also clears the timer
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sleepTimer = timer
    }

    /// Stop read-aloud when the chapter ends — the one being read now, or the first the
    /// voice names if none has started yet. A timed bell is cancelled by it (and it by one).
    func setSleepTimer(atChapterEnd: Bool) {
        setSleepTimer(minutes: nil)
        guard atChapterEnd else { return }
        sleepChapterID = spoken.sentence.flatMap { chapterID?($0) }
        sleepChapterFrom = spoken.sentence?.locations.totalProgression
        sleepAtChapterEnd = true
    }

    /// A start from somewhere new (a selection, the screen): the chapter-end bell is for the chapter read from there.
    private func rearmChapterBell() {
        guard sleepAtChapterEnd else { return }
        sleepChapterID = nil
        sleepChapterFrom = nil
    }

    /// Takes effect from the next sentence.
    func setRate(_ value: Double) {
        let was = rate
        rate = value
        tuning.multiplier = value
        neural.speed = value
        guard was != value else { return }
        // the time left follows the new speed at once (twice as fast, half as long), and the measuring starts again
        // from here: time spoken at the old speed says nothing of the new one
        estimatedDuration = NarrationProgress.rescaled(estimatedDuration, from: was, to: value)
        estimatedRemaining = estimatedDuration.map { max($0 * (1 - currentProgression), 0) }
        startProgression = nil
        playedSeconds = 0
        if lastTickAt != nil { lastTickAt = Date() }
        if isActive { publishNowPlaying() }
    }

    /// What is lit changes at once, even in the middle of a sentence.
    func setHighlights(_ value: ReadAloudHighlights) {
        guard value != highlights else { return }
        highlights = value
        updateWordReporting()
    }

    /// Per-word work is for a page that is looked at: not in Low Power Mode, and not with the reader left.
    private func updateWordReporting() {
        neural.reportsWords = highlights.needsWords && !LowPower.on
        neural.watched = onScreen
        composite.setWatched(onScreen)
    }

    /// The reader was left with the narration going on, or came back to it.
    func setOnScreen(_ shown: Bool) {
        guard shown != onScreen else { return }
        onScreen = shown
        updateWordReporting()
        if !shown {
            // a jump in flight is a jump nobody will see
            pendingFollow = nil
            lastNarrated = nil
            settleTask?.cancel()
            settling = false
            markState = "none"
            logSession("page left")
            // a start still asking the page where to begin begins without it (`firstOnScreen`)
            askingPage?.wake()
            return
        }
        guard isActive else { return }
        // the marks and the page catch up to what is being said now — once the page has had a moment to wake, and to
        // wherever the voice has got to by then, not to where it was at the instant of the unlock
        afterSettling { [weak self] in
            guard let self else { return }
            if let decorable = self.decorable {
                // painted afresh: what the page holds may be a page that was reloaded behind the lock
                self.painted = ([], [])
                self.markState = "none"
                self.pageSentence = nil
                self.paint(self.spoken, as: self.highlights, on: decorable, marks: !self.inPage)
                // the page's own mark may have gone while nobody was looking (it lets go of one left alone)
                self.syncMarks()
            }
            if self.scrolls {
                if let sentence = self.spoken.sentence {
                    self.scrolledTo = nil
                    self.followHeld = false
                    self.followScrolling(sentence, recenter: true)
                }
            } else if let place = (self.spoken.word ?? self.spoken.sentence)?.followable {
                self.pendingFollow = place
                self.followQuietly = true
                self.follow()
            }
        }
    }

    // MARK: - Back in front

    /// Ten seconds after the app comes back to the front with a voice going, the log says whether the page is being kept
    /// with it: what the voice is doing, how many sentences it began and how many marks went to the page meanwhile, and
    /// whether sound is going out — the line to read first when the voice and the page disagree after another app was
    /// used. A reader in front that was left hidden from its own voice, or a page sent nothing while the voice spoke on
    /// it, is taken up again there and then.
    static func checkUpSoon() {
        guard let current, current.isActive else { return }
        current.checkUp()
    }

    private func checkUp() {
        checkUpTask?.cancel()
        let marksBefore = marksSent, saidBefore = sentencesSaid
        checkUpTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self, self.isActive, UIApplication.shared.applicationState == .active else { return }
            // the counts start again when the page is left, so a page left meanwhile counts from zero
            let marks = max(self.marksSent - marksBefore, 0)
            let said = max(self.sentencesSaid - saidBefore, 0)
            let sounding = NeuralPlayer.shared.isSounding
            let front = ReadAloudHost.shared.inFront
            let mineInFront = front != nil && front === self.owner
            var parts = [
                self.isPlaying ? "speaking" : "paused",
                "\(said) sentences begun",
                "\(marks) marks sent",
                self.onScreen ? "its page watched" : "its page not watched",
                "the page's mark \(self.markState)",
            ]
            if sounding { parts.append("the neural voice sounding") }
            if self.owner == nil {
                parts.append("no reader")
            } else if front == nil {
                parts.append("its reader away")
            } else if !mineInFront {
                parts.append("another reader in front")
            }
            let line = "10 s back in front: " + parts.joined(separator: ", ")
            if !self.isPlaying, sounding {
                Log.error("readaloud", line + " — the controls say paused while the voice is heard")
            } else if mineInFront, !self.onScreen {
                Log.error("readaloud", line + " — its reader is in front: the page is given back to the voice")
                self.setOnScreen(true)
            } else if self.isPlaying, self.onScreen, self.decorable != nil, said >= 2, marks == 0 {
                Log.error("readaloud", line + " — the page was sent nothing: its marks are taken up again")
                self.takeUpPage()
            } else {
                Log.event("readaloud", line)
            }
        }
    }

    /// The page's marks and its following started afresh: whatever held them (a settle or an update never finished) is let go.
    private func takeUpPage() {
        settleTask?.cancel()
        settling = false
        syncing = false
        syncAgain = false
        painted = ([], [])
        pageSentence = nil
        markState = "none"
        syncMarks()
        if !scrolls, let place = (spoken.word ?? spoken.sentence)?.followable {
            pendingFollow = place
            followQuietly = true
            follow()
        }
    }

    var availableVoices: [TTSVoice] { synthesizer.availableVoices }

    /// What the log should say about an interruption's start: iOS's reason, and whether other audio is playing — the
    /// difference between a call, a navigation prompt and another app taking over, when narration stops by itself.
    private static func interruptionDetail(_ note: Notification) -> String {
        var parts: [String] = []
        if let raw = note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt,
           let reason = AVAudioSession.InterruptionReason(rawValue: raw)
        {
            switch reason {
            case .default: parts.append("reason: another app or a call")
            case .builtInMicMuted: parts.append("reason: microphone muted")
            case .routeDisconnected: parts.append("reason: audio route disconnected")
            default: parts.append("reason \(raw)")
            }
        }
        let session = AVAudioSession.sharedInstance()
        if session.isOtherAudioPlaying { parts.append("other audio playing") }
        if let output = session.currentRoute.outputs.first { parts.append("to \(output.portType.rawValue)") }
        return parts.isEmpty ? "" : " (" + parts.joined(separator: ", ") + ")"
    }

    func setVoice(_ identifier: String?) {
        // called with every settings change (a slider's drag): the same voice is no change, and warming it again
        // reloaded a model a memory warning had just given back
        guard identifier != synthesizer.config.voiceIdentifier else { return }
        synthesizer.config.voiceIdentifier = identifier
        tuning.chosenVoiceID = identifier
        composite.preferNeural = identifier == nil
        // a freshly chosen neural voice is loaded now, not when its first sentence comes
        if let id = identifier { composite.warmVoice(id, bookLanguage: nil) }
    }

    // MARK: - Highlights

    /// Whether the book is laid out as one long scrolling page.
    private var scrolls: Bool {
        (navigator as? EPUBNavigatorViewController)?.settings.scroll ?? false
    }

    /// If the voice has named no word of `sentence` in a moment, it won't: stop marking the first.
    private func waitForAWord(in sentence: Locator) {
        wordTimeout?.cancel()
        wordTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self, self.spoken.sentence == sentence, self.namedAWordIn != sentence else { return }
            self.spoken.word = nil
        }
    }

    /// What is on the page now, so that only what changed is sent to it. The marks that move per
    /// word — the band and the word — share a group, so a word's step is one call to the page.
    private var painted: (sentence: [Decoration], marks: [Decoration]) = ([], [])

    // MARK: - Keeping the page with the voice

    /// One update of the page at a time. The web view runs what it is sent in order, and a mark per word, each
    /// anchoring its text in the chapter, can come faster than a long chapter's page answers: the marks then fall behind
    /// the voice by more and more, and the page is turned late too, its `go` queued behind them. So a mark is sent only
    /// once the page has taken the last one; the words said meanwhile are skipped, and the next mark is the word being
    /// said then.
    private var syncing = false
    private var syncAgain = false
    /// What the last look at the page said of the voice's mark: "on" the page, "off" it (on another page of the
    /// chapter), or "none" (not found: in another chapter, not drawn yet, or not drawn at all).
    private var markState = "none"
    /// The page is turned the moment its mark is seen off the page — unless that has not worked (below).
    private var fastFollowAllowed = true
    private var lastFastFollow: Date?
    private var sawMarkOnSinceFollow = true
    private var fastFollowMisses = 0
    // What the log says at the end of a session (`logSession`) — where the time went, if the highlighting lagged.
    private var marksSent = 0
    private var marksSkipped = 0
    private var slowestLook: TimeInterval = 0
    private var slowLooks = 0
    private var longestStall: TimeInterval = 0
    private var stallWatch: Task<Void, Never>?
    private var lastSlowLog: Date?
    /// The playback state last given to the lock screen.
    private var toldPlayback: MPNowPlayingPlaybackState?
    /// How the page's turns are going: answers that were no, or never came, one after another.
    private var goFailures = 0
    /// Since when the voice's mark has been seen off the page, without once being seen on it.
    private var offSince: Date?
    private var lastPageReload: Date?
    /// The page cannot be got to follow the voice: the reader should lay its pages out again.
    var onPageStuck: (() -> Void)?

    /// Whether the page itself has said the voice's mark is on it — then the page is right, whatever else.
    private var pageHasTheMark: Bool {
        fastFollowAllowed && markState == "on" && hasMarks && !scrolls
    }

    // The word and its line, drawn by the page itself (`SpokenMarkScript`) where it can be.

    /// The page holds marks of its own drawing.
    private var inPage = false
    /// The sentence the page was last given, the number it knows it by, and the look it was told.
    private var pageSentence: (locator: Locator, id: Int, look: SpokenMarkScript.Look)?
    private var pageSentenceCount = 0
    /// A sentence the page could not find: its marks are Readium's.
    private var refusedSentence: Locator?
    /// Sentences refused one after another. A book the page cannot do this for at all (fixed layout, vertical
    /// writing) is not asked again with every sentence.
    private var refusals = 0
    private var inPageAllowed: Bool { refusals < 4 }

    /// A mark moves per word, in the page or by Readium.
    private var hasMarks: Bool { inPage || !painted.marks.isEmpty }

    /// The first mark the voice has painted (the line's band, else the word's, else the sentence's), and whether it is
    /// inside the page's width: the page of a paginated chapter is a column, and the ones beyond it lie off to a side.
    private nonisolated static let markScript = """
    (function() {
      var el = document.querySelector('[data-group="tts-word"] [data-writing-mode]')
            || document.querySelector('[data-group="tts"] [data-writing-mode]');
      if (!el) { return 'none'; }
      var r = el.getBoundingClientRect(), w = window.innerWidth;
      if (r.width === 0 && r.height === 0) { return 'none'; }
      return (r.right <= 1 || r.left >= w - 1) ? 'off' : 'on';
    })()
    """

    /// Paint what is being said, and look at the page. Asked for with every change of word; only one runs, and
    /// whoever asks while it does is answered by its next round with the newest word.
    private func syncMarks() {
        guard onScreen, !settling, let decorable else { return }
        if syncing {
            syncAgain = true
            marksSkipped += 1
            return
        }
        syncing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            var rounds = 0
            repeat {
                syncAgain = false
                rounds += 1
                marksSent += 1
                await putOnPage(decorable)
            } while syncAgain && onScreen && !settling && isActive && rounds < 500
            syncing = false
        }
    }

    /// The sentence is Readium's to mark. The word and its line the page draws itself, and says in the same answer
    /// whether they are on the page being shown; where it cannot, they are Readium's too and the page is asked after.
    private func putOnPage(_ decorable: DecorableNavigator) async {
        let spoken = spoken, highlights = highlights
        paint(spoken, as: highlights, on: decorable, marks: false, clearing: false)
        if let answer = await markInPage(spoken, highlights) {
            // Readium's word marks, if the last word had them, go
            paint(spoken, as: highlights, on: decorable, marks: false)
            markState = answer
            // the page lets go of a mark nobody moves for half a minute — not of one the voice is paused on
            if !isPlaying, let epub = navigator as? EPUBNavigatorViewController {
                _ = await bounded(3, { await epub.evaluateJavaScript(SpokenMarkScript.hold) })
            }
            act(on: answer)
            return
        }
        paint(spoken, as: highlights, on: decorable)
        await lookAtPage()
    }

    /// Have the page mark the word. Answers "on", "off" or "none" as `markScript` does; nil when this word is not
    /// the page's to mark (no word marks wanted, the voice in another chapter, a sentence the page cannot find).
    private func markInPage(_ spoken: Spoken, _ highlights: ReadAloudHighlights) async -> String? {
        guard inPageAllowed, !LowPower.on, highlights.line || highlights.word, !spoken.wordIsTheSentence,
              let epub = navigator as? EPUBNavigatorViewController,
              let sentence = spoken.sentence, let word = spoken.word, sentence != refusedSentence,
              epub.currentLocation?.href.isEquivalentTo(sentence.href) == true,
              let text = sentence.text.highlight, let said = word.text.highlight,
              let at = SpokenMarkScript.offsets(sentence: text, before: sentence.text.before, word: said, beforeWord: word.text.before)
        else {
            clearInPage()
            return nil
        }
        let look = SpokenMarkScript.Look(
            word: highlights.word ? UIColor.systemOrange.cssRGBA(alpha: HTMLDecorationTemplate.spokenWordAlpha) : nil,
            line: highlights.line ? HTMLDecorationTemplate.spokenLineOpacity : nil)
        let known = pageSentence.flatMap { $0.locator == sentence && $0.look == look ? $0.id : nil }
        let id: Int
        if let known {
            id = known
        } else {
            pageSentenceCount += 1
            id = pageSentenceCount
            pageSentence = (sentence, id, look)
        }
        let started = Date()
        func ask(_ script: String) async -> SpokenMarkScript.Answer? {
            await bounded(3, {
                ((try? await epub.evaluateJavaScript(script).get()) as? String).flatMap(SpokenMarkScript.Answer.init(rawValue:)) ?? .missing
            })
        }
        func give(install: Bool) -> String {
            let anchored = sentence.anchorable
            return SpokenMarkScript.give(
                .init(id: id, text: text, before: sentence.text.before, cssSelector: anchored.locations.otherLocations["cssSelector"]?.string),
                look: look, from: at.from, to: at.to, install: install)
        }
        // a sentence the page has not been given is given with its first word, not asked after first
        var answer = await ask(known == nil ? give(install: false) : SpokenMarkScript.word(sentence: id, from: at.from, to: at.to))
        if answer == .stale { answer = await ask(give(install: false)) }
        if answer == .install { answer = await ask(give(install: true)) }
        noteLook(Date().timeIntervalSince(started))
        switch answer {
        case .on, .off:
            inPage = true
            refusals = 0
            return answer?.rawValue
        case nil:
            // no answer in 3 s: nothing more is asked of the page for this word
            return "none"
        default:
            // not found in this page, or not a page this can be done in
            refusedSentence = sentence
            refusals += 1
            if !inPageAllowed { Log.event("readaloud", "the page cannot mark the words itself in this book — Readium's marks it is") }
            clearInPage()
            return nil
        }
    }

    /// Take the page's own marks off (Readium's are about to go on, or the voice has stopped).
    private func clearInPage() {
        pageSentence = nil
        guard inPage else { return }
        inPage = false
        guard let epub = navigator as? EPUBNavigatorViewController else { return }
        Task { @MainActor in _ = await bounded(3, { await epub.evaluateJavaScript(SpokenMarkScript.clear) }) }
    }

    /// How long the page took to answer, for the log.
    private func noteLook(_ took: TimeInterval) {
        slowestLook = max(slowestLook, took)
        guard took > 0.25 else { return }
        slowLooks += 1
        if lastSlowLog.map({ Date().timeIntervalSince($0) > 20 }) ?? true {
            lastSlowLog = Date()
            let ms = Int(took * 1000)
            Log.event("readaloud", "the page took \(ms) ms to answer — its marks are that far behind the voice")
        }
    }

    /// Ask the page where the voice's mark is, a few frames after it was sent (Readium draws on the next animation
    /// frame), and turn the page if the mark is on another one. The answer comes after everything sent before it,
    /// so how long it takes is how far behind the page is.
    private func lookAtPage() async {
        try? await Task.sleep(nanoseconds: 45_000_000)
        guard onScreen, !settling, let epub = navigator as? EPUBNavigatorViewController else {
            markState = "none"
            return
        }
        let started = Date()
        let answer = await bounded(3, {
            ((try? await epub.evaluateJavaScript(Self.markScript).get()) as? String) ?? "none"
        })
        noteLook(Date().timeIntervalSince(started))
        guard let answer else {
            markState = "none"   // no answer in 3 s: the old way (a `go` a second) is all there is
            return
        }
        markState = answer
        act(on: answer)
    }

    /// What the page said of the voice's mark, acted on: off the page, the page is turned at once.
    private func act(on answer: String) {
        guard !scrolls, isActive, hasMarks else { return }
        if answer == "off" { offSince = offSince ?? Date() } else if answer == "on" { offSince = nil }
        // ten seconds of the voice on a page that is not the one shown: the page is not going to follow by itself
        if let since = offSince, isPlaying, Date().timeIntervalSince(since) > 10 {
            pageIsStuck("the voice's mark has been off the page for \(Int(Date().timeIntervalSince(since))) s")
            return
        }
        guard fastFollowAllowed else { return }
        switch answer {
        case "on":
            sawMarkOnSinceFollow = true
            fastFollowMisses = 0
        case "off":
            // a turn under way (its smooth scroll has not landed) is left to land
            if let last = lastFastFollow, Date().timeIntervalSince(last) < 0.7 { return }
            if lastFastFollow != nil, !sawMarkOnSinceFollow {
                // the last turn did not bring the mark into view: three in a row, and the page is not to be trusted
                fastFollowMisses += 1
                if fastFollowMisses >= 3 {
                    fastFollowAllowed = false
                    Log.error("readaloud", "the page kept saying the voice's mark was off it after being turned — back to the slow follow")
                    return
                }
            }
            guard let place = (spoken.word ?? spoken.sentence)?.followable else { return }
            lastFastFollow = Date()
            sawMarkOnSinceFollow = false
            pendingFollow = place
            follow()
        default:
            // no mark on this page: in another chapter, or not drawn — the slow follow finds it
            if let place = (spoken.word ?? spoken.sentence)?.followable { followTarget.send(place) }
        }
    }

    /// The page is not following the voice and will not be turned by asking again: the reader lays its pages out
    /// again (`onPageStuck`, rate-limited), and the page then goes to where the voice is, without the slide.
    private func pageIsStuck(_ why: String) {
        guard onScreen, !settling, isActive else { return }
        if let last = lastPageReload, Date().timeIntervalSince(last) < 45 { return }
        lastPageReload = Date()
        goFailures = 0
        offSince = nil
        markState = "none"
        Log.error("readaloud", "the page is not following the voice (\(why)) — its pages are laid out again")
        onPageStuck?()
        afterSettling { [weak self] in
            guard let self else { return }
            self.painted = ([], [])
            // the pages are new ones: what the old one knew of the sentence went with it
            self.pageSentence = nil
            self.syncMarks()
            if let place = (self.spoken.word ?? self.spoken.sentence)?.followable, !self.scrolls {
                self.pendingFollow = place
                self.followQuietly = true
                self.follow()
            }
        }
    }

    /// The main thread's lateness, while the voice is going and its page is in front: a pause there shows as a
    /// late highlight and a late page turn however fast everything else is.
    /// Runs only while the voice is going and its page is watched: behind a locked screen it woke the app five times
    /// a second for hours to measure nothing. The next word said with the page in front starts it again.
    private func startStallWatch() {
        guard stallWatch == nil, isPlaying, onScreen else { return }
        stallWatch = Task { @MainActor [weak self] in
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self else { return }
                let now = Date()
                let late = now.timeIntervalSince(last) - 0.2
                last = now
                guard self.isPlaying, self.onScreen else {
                    self.stallWatch = nil
                    return
                }
                self.longestStall = max(self.longestStall, late)
                if late > 0.4, self.lastSlowLog.map({ now.timeIntervalSince($0) > 20 }) ?? true {
                    self.lastSlowLog = now
                    let ms = Int(late * 1000)
                    Log.event("readaloud", "the main thread was held up for \(ms) ms while the voice was going")
                }
            }
        }
    }

    /// The numbers of this stretch of narration, for the diagnostics: marks sent and skipped to keep up, the slowest
    /// answer from the page, the longest hold-up of the main thread.
    private func logSession(_ why: String) {
        guard marksSent > 0 else { return }
        let slowest = Int(slowestLook * 1000), stall = Int(longestStall * 1000)
        let shortcut = fastFollowAllowed ? "on" : "off"
        let line = "\(why): \(marksSent) marks sent, \(marksSkipped) skipped to keep up; the page's slowest answer \(slowest) ms "
            + "(\(slowLooks) over 250); main thread's longest hold-up \(stall) ms; page-turn shortcut \(shortcut)"
        Log.event("readaloud", line)
        marksSent = 0
        marksSkipped = 0
        slowestLook = 0
        slowLooks = 0
        longestStall = 0
    }

    /// A mark's id names its chapter file as well as its group. Readium tells only the file a changed
    /// decoration is now in, so with one id throughout, the marks in the file the voice has just left would
    /// stay on its page (to be found when the reader turns back); with the file in the id, a move to
    /// another file is a removal there and an addition here.
    private func markID(_ group: String, _ locator: Locator) -> Decoration.Id {
        "\(group)-\(locator.href.string)"
    }

    /// Put the sentence, line and word being said on the page as chosen — and take away the rest.
    /// `marks` false leaves the word and its line out (the page draws those itself); with `clearing` false too, the
    /// ones Readium has drawn are left as they are for now.
    private func paint(
        _ spoken: Spoken, as highlights: ReadAloudHighlights, on navigator: DecorableNavigator,
        marks wanted: Bool = true, clearing: Bool = true
    ) {
        var sentence: [Decoration] = [], marks: [Decoration] = []
        if highlights.sentence, let locator = spoken.sentence {
            sentence = [Decoration(id: markID("tts", locator), locator: locator.paintable, style: .highlight(tint: .systemOrange))]
        }
        // Low Power Mode: the marks that move for every word — the word itself
        // and the line band it sits on — are the per-word cost; drop them both.
        if wanted, let locator = spoken.word, !spoken.wordIsTheSentence, !LowPower.on {
            // the band goes in first so the word mark draws on top and the follow query finds it
            if highlights.line, navigator.supports(decorationStyle: .spokenLine) {
                marks.append(Decoration(id: markID("tts-line", locator), locator: locator.paintable, style: .spokenLine))
            }
            if highlights.word {
                // a navigator that doesn't know the stronger mark gets the plain highlight
                let style: Decoration.Style = navigator.supports(decorationStyle: .spokenWord)
                    ? .spokenWord(tint: .systemOrange) : .highlight(tint: .systemOrange)
                marks.append(Decoration(id: markID("tts-word", locator), locator: locator.paintable, style: style))
            }
        }
        if sentence != painted.sentence {
            navigator.apply(decorations: sentence, in: "tts")
            painted.sentence = sentence
        }
        if wanted || clearing, marks != painted.marks {
            navigator.apply(decorations: marks, in: "tts-word")
            painted.marks = marks
        }
    }

    /// Where the first word of a sentence is on the page: what is lit until the voice names a word.
    private func firstWord(of utterance: SpeechSynthesizer.Utterance) -> Locator? {
        guard let range = SpokenWords.words(in: utterance.text).first?.range else { return nil }
        return utterance.locator.copy(text: { text in
            guard let highlight = text.highlight, highlight.startIndex <= range.lowerBound, highlight.endIndex >= range.upperBound else { return }
            text = text[range]
        })
    }

    // MARK: - Lock screen / Control Center

    /// Call on every spoken sentence and pause: the estimate sharpens as the
    /// narration covers more of the book.
    private func noteProgression(_ locator: Locator) {
        let now = Date()
        if let deadline = sleepDeadline {
            sleepRemaining = max(0, deadline.timeIntervalSince(now))
        }
        var spoken: TimeInterval = 0
        if case .playing = synthesizer.state, let last = lastTickAt {
            spoken = now.timeIntervalSince(last)
            playedSeconds += spoken
        }
        // key off the synthesizer, not isPlaying: a .paused report arrives a moment after the pause,
        // and the time since the last sentence is spoken time only if it is still being said
        if case .playing = synthesizer.state { lastTickAt = now } else { lastTickAt = nil }
        guard let prog = locator.locations.totalProgression, prog.isFinite else { return }
        if spoken > 0 { onSpoke?(spoken, rate, currentProgression, prog) }
        if startProgression == nil { startProgression = prog }
        currentProgression = prog
        // under ~0.2% read the ratio is mostly noise; past it, the estimate holds — and until then one carried over
        // from a change of speed (`setRate`) keeps counting down with the voice
        if let start = startProgression, prog - start >= 0.002, playedSeconds >= 10 {
            let whole = playedSeconds / (prog - start)
            if whole.isFinite { estimatedDuration = whole }
        }
        estimatedRemaining = estimatedDuration.map { max($0 * (1 - prog), 0) }
    }

    /// The lock screen's title, author, cover and clock. Speech has no media
    /// file, so the timeline is the book: duration estimated from how far the
    /// narration has carried it, elapsed = where it is now. The buttons are
    /// `RemoteControls`'.
    private func publishNowPlaying() {
        // the lock screen is the stage holder's (`AudioFocus`, `RemoteControls`): a narration paused by the audiobook
        // must not write its book over the audiobook's card — and the audiobook must not write over the voice's
        guard RemoteControls.shared.activeOwner == "readaloud" else { return }
        // whatever else has written the lock screen's state since (an audiobook, the remote controls), the next
        // state change tells it again
        toldPlayback = nil
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: displayTitle,
            MPMediaItemPropertyArtist: displayAuthor,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentProgression * (estimatedDuration ?? 0),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1 : 0,
        ]
        if let estimatedDuration {
            info[MPMediaItemPropertyPlaybackDuration] = estimatedDuration
        }
        if let artworkItem { info[MPMediaItemPropertyArtwork] = artworkItem }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        guard artworkItem == nil, !artworkTried else { return }
        artworkTried = true
        Task { @MainActor in
            if let image = try? await publication.cover().get() {
                artworkItem = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                // only if read-aloud still has the lock screen
                if RemoteControls.shared.activeOwner == "readaloud" {
                    publishNowPlaying()
                }
            }
        }
    }
}

extension ReadAloud: SpeechSynthesizerDelegate {
    func publicationSpeechSynthesizer(
        _ synthesizer: SpeechSynthesizer,
        stateDidChange state: SpeechSynthesizer.State
    ) {
        // Each state change is handed out on a task of its own: one queued before a newer state
        // surfaces after it — a word of a sentence the voice has left, a pause since resumed, a
        // sentence since paused. Anything that no longer matches the synthesizer's own state is dropped.
        switch state {
        case .stopped:
            guard case .stopped = synthesizer.state else { return }
            // the book's end, or its text that couldn't be read: the session is over, as with Stop — the strip goes,
            // the page catches up, and Play starts again from the page rather than from where the reader was left
            if isActive {
                stop()
                return
            }
            isPlaying = false
            sentencesSaid = 0
            // stopped behind a locked screen: the app may now be suspended, which is no crash
            if UIApplication.shared.applicationState == .background { Log.markBackground() }
            lastTickAt = nil
            startProgression = nil
            playedSeconds = 0
            wordTimeout?.cancel()
            namedAWordIn = nil
            spoken = Spoken()
            pendingFollow = nil
            scrolledTo = nil
            followHeld = false
        case let .playing(utterance, range: word):
            guard case let .playing(current, range: _) = synthesizer.state, current == utterance else { return }
            let wasPlaying = isPlaying
            isPlaying = true
            // narration keeps the app running behind a locked screen: an end there is a crash (or iOS taking the
            // memory back), not the clean suspension that clears the marker
            if !wasPlaying { Log.markForeground() }
            if onScreen, stallWatch == nil { startStallWatch() }
            noteProgression(utterance.locator)
            // the chapter-end bell rings the first sentence in a different chapter;
            // one that names no chapter (a locator outside the contents) leaves it armed
            if sleepAtChapterEnd {
                let now = chapterID?(utterance.locator)
                let at = utterance.locator.locations.totalProgression
                // a sentence before the armed chapter (a step back) is not its end
                let onward = sleepChapterFrom.map { from in at.map { $0 > from } ?? true } ?? true
                if let armed = sleepChapterID, let now, now != armed, onward {
                    stop()
                    return
                }
                if sleepChapterID == nil, now != nil {
                    sleepChapterID = now
                    sleepChapterFrom = at
                }
            }
            // the lock screen's clock moves with the sentence — a word report repeats
            // the same locator, so publishing it again would only resend what is there
            if !wasPlaying || utterance.locator != spoken.sentence { publishNowPlaying() }
            // the sentence, and in it the word being said — the first until the voice says which
            spoken = Spoken(sentence: utterance.locator, word: word ?? firstWord(of: utterance))
            if word != nil {
                namedAWordIn = utterance.locator
            } else {
                waitForAWord(in: utterance.locator)
            }
            // the state comes with every word: the reader's place moves with the sentence —
            // on screen or not. The page only follows the voice, so the narrated spot is what
            // the saved place answers to (the page can lag, or die behind a locked screen)
            if utterance.locator != lastNarrated {
                lastNarrated = utterance.locator
                onNarrated?(utterance.locator)
                sentencesSaid += 1
                MemoryProbe.logIfDue("read-aloud, \(sentencesSaid) sentences this session")
            }
            if onScreen {
                if scrolls {
                    scrollNudge.send(utterance.locator)
                } else if let word, let place = word.followable, !pageHasTheMark {
                    // the slow way (a `go` a second): only while the page cannot say where the voice's mark is —
                    // `lookAtPage` turns it at once when the mark is off the page
                    followTarget.send(place)
                }
            }
            // the state is published before every sentence, spoken or not — only a word being
            // spoken proves the voice works
            if let word {
                consecutiveFailures = 0
                #if DEBUG
                NSLog("PTReadAloud word %@", word.text.highlight ?? "?")
                #endif
            }
        case let .paused(utterance):
            // queued before a newer state — a resume, or a re-pause on another sentence
            guard case let .paused(current) = synthesizer.state, current == utterance else { return }
            if UIApplication.shared.applicationState == .background { Log.markBackground() }
            isPlaying = false
            publishNowPlaying()
            noteProgression(utterance.locator)
            // stays where it was if this is the sentence that was being said
            let stayed = spoken.sentence == utterance.locator ? spoken.word : nil
            spoken = Spoken(sentence: utterance.locator, word: stayed ?? firstWord(of: utterance))
            // the page's own mark is told to stay while the voice is paused. Only told: the page is not looked at, so
            // one the reader has turned away from the word stays turned (a mark put after this is held by `putOnPage`)
            if inPage, onScreen, let epub = navigator as? EPUBNavigatorViewController {
                Task { @MainActor in _ = await bounded(3, { await epub.evaluateJavaScript(SpokenMarkScript.hold) }) }
            }
        }
        // told when it changes, not with every word (a message to the system's media service each time) — and only
        // while read-aloud holds the lock screen: paused by the audiobook, it says nothing of its own
        let playback: MPNowPlayingPlaybackState = isPlaying ? .playing : .paused
        if playback != toldPlayback, RemoteControls.shared.activeOwner == "readaloud" {
            toldPlayback = playback
            MPNowPlayingInfoCenter.default().playbackState = playback
        }
    }

    func publicationSpeechSynthesizer(
        _ synthesizer: SpeechSynthesizer,
        utterance: SpeechSynthesizer.Utterance,
        didFailWithError error: SpeechSynthesizer.Error
    ) {
        // A sentence the engine couldn't speak (e.g. no voice for its
        // language). Carry on — but if everything fails (a missing/broken
        // voice), an unconditional next() silently burned through the whole
        // book. Three in a row is enough — but before giving up, drop a
        // chosen voice for the automatic one: iOS lists premium voices that
        // were never downloaded, and they fail silently. Retrying the same
        // utterance with the default voice fixes that whole class.
        consecutiveFailures += 1
        if consecutiveFailures >= 3 {
            if synthesizer.config.voiceIdentifier != nil {
                synthesizer.config.voiceIdentifier = nil
                tuning.chosenVoiceID = nil
                consecutiveFailures = 0
                onVoiceFallback?()
                synthesizer.start(from: utterance.locator)
                return
            }
            onError?("Read-aloud couldn't speak — the selected voice may not support this book's language.")
            Log.error("readaloud", "three utterances failed in a row even after the voice fallback — stopped")
            stop()
            return
        }
        synthesizer.next()
    }
}

extension Locator {
    /// Readium's content iterator bakes the parent element's CSS selector into every locator it
    /// makes (utterances, search hits), and the page anchors inside that element: the text search
    /// for the sentence or word stays within it. A book whose ids a selector can't name — a leading
    /// digit, which Calibre gives every body — makes querySelector throw, so nothing is marked or
    /// scrolled to; the selector used to be dropped for that, which sent every anchor to a fuzzy
    /// search of the whole chapter — and a sentence the page spells a little differently (a
    /// line break, a bullet, an entity) was "found" twenty screens away, where the page then went
    /// for a moment on every such sentence. Now the selector is kept, repaired so the page can
    /// parse it (`CSSSelectorRepair`). Locators the page itself produces (selections, the
    /// first-visible-element locator) carry a proper JS-generated selector and are left alone.
    /// A word or sentence with nothing of its own text around it — a speaker's name on a line by itself, "No." — is
    /// found by its text alone, and without a selector the first one of those in the chapter is where a text search lands.
    var isLonely: Bool {
        (text.before ?? "").isEmpty && (text.after ?? "").isEmpty
    }

    /// Whether the page can be told which element to look in.
    var hasSelector: Bool {
        locations.otherLocations["cssSelector"]?.string != nil
    }

    /// What the page is taken to, or nil to leave it where it is: a lonely locator with no element to look in
    /// would take the page back to the first place that text appears in the chapter (and the next sentence takes
    /// it on from there). A lone line is all but always on the page already.
    var followable: Locator? {
        isLonely && !hasSelector ? nil : anchorable
    }

    /// What a mark is painted at: the text, looked for inside the element it came from.
    var paintable: Locator {
        anchorable
    }

    var anchorable: Locator {
        copy(locations: { locations in
            guard let selector = locations.otherLocations["cssSelector"]?.string else { return }
            locations.otherLocations["cssSelector"] = .string(CSSSelectorRepair.repaired(selector))
        })
    }
}

/// A slot for an answer that may never come: the task doing the ask writes it, the
/// bounded waiter reads it — both on the main actor, so the slot needs no lock.
private final class PendingBox<T>: @unchecked Sendable {
    var answered = false
    var value: T?
    /// Whoever is waiting, woken once: by the answer or by the time running out, whichever is first.
    var waiter: CheckedContinuation<Void, Never>?

    func wake() {
        waiter?.resume()
        waiter = nil
    }
}

/// `body` bounded to `seconds`, nil when it does not answer in time. A webview suspended
/// behind a locked screen can leave a call hanging for good — without the bound, a follow's
/// `isTurning` would hold the page shut for the rest of the session. The answer is handed on the
/// moment it comes: looked for every 100 ms, as it used to be, each mark and each page turn was that late.
@MainActor
private func bounded<T>(_ seconds: Double, _ body: @escaping @MainActor () async -> T) async -> T? {
    let box = PendingBox<T>()
    Task { @MainActor in
        box.value = await body()
        box.answered = true
        box.wake()
    }
    if box.answered { return box.value }
    let limit = Task { @MainActor in
        try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0.1) * 1_000_000_000))
        box.wake()
    }
    await withCheckedContinuation { box.waiter = $0 }
    limit.cancel()
    return box.answered ? box.value : nil
}
