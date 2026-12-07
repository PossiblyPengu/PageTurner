import SwiftUI

/// The full player: cover-tinted backdrop, big art, a seek bar, and the
/// transport controls as one glass cluster. It fills the Reading tab while an
/// audiobook plays — the mini player stands in everywhere else.
struct NowPlayingView: View {
    @ObservedObject var player: AudioPlayer
    @Environment(AppRouter.self) private var router
    @EnvironmentObject private var library: LibraryStore
    let onStop: () -> Void
    /// The way off the player: the Reading tab is its home, so leaving is a tab switch.
    let onClose: () -> Void
    @State private var scrubbing: TimeInterval?
    @AppStorage("audio-skip-back") private var skipBack = 15.0
    @AppStorage("audio-skip-fwd") private var skipFwd = 30.0
    @State private var tint: Color = .ptAccent
    @State private var showChapters = false
    @State private var showClips = false
    /// The length of sleep timer chosen last, kept so the same one is a single tap again (Off leaves it as it was).
    @AppStorage("audio-sleep-min") private var lastSleep = 0.0
    /// Taps on each skip, so its arrow turns with a bounce every time.
    @State private var skips = [0, 0, 0, 0]
    @AppStorage("audio-voice-boost") private var voiceBoost = false
    @AppStorage("audio-trim-silence") private var trimSilence = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var shownPosition: TimeInterval { scrubbing ?? player.position }

    /// The chapter at the place the bar is showing — which is somewhere else while the thumb is dragged.
    private var shownChapter: AudioChapter? {
        AudioChapters.index(at: shownPosition, in: player.chapters).map { player.chapters[$0] }
    }

    /// "1x", "1.25x", "1.5x" — `%.2g` would round 1.25 to "1.2".
    private func speedLabel(_ rate: Double) -> String { String(format: "%.3gx", rate) }

    /// A sleep timer set, and its length kept for next time.
    private func setSleep(minutes: Int?) {
        if let minutes { lastSleep = Double(minutes) }
        player.setSleepTimer(minutes: minutes)
    }

    /// Everything under the top bar. When it is taller than the screen (landscape, large text) it scrolls.
    private var stack: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            if verticalSizeClass != .compact, !typeSize.isAccessibilitySize {
                // the spread: the jacket on one page and its title page beside it, as an open book lies — not
                // the art stacked over the words, which is every other player
                HStack(alignment: .center, spacing: 20) {
                    artwork
                        .frame(maxWidth: .infinity)
                    titles
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 26)
                Spacer(minLength: 8)
            } else {
                // landscape and accessibility text sizes have no room for the spread: at large text the book still
                // shows, small, above its name (the stack scrolls when it is taller than the screen)
                if typeSize.isAccessibilitySize, verticalSizeClass != .compact {
                    artwork
                        .frame(maxHeight: 190)
                        .padding(.bottom, 14)
                }
                titles
                    .padding(.horizontal, 26)
                Spacer(minLength: 8)
            }
            scrubber
            transport
            extras
                // the chips keep off the screen's edge: a row that does not fit at this margin drops to icons
                .padding(.horizontal, 16)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ViewThatFits(in: .vertical) {
                stack
                ScrollView { stack }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.bottom, 12)
        .ptReadableWidth(560)
        .background(backdrop)
        .onAppear { BookMaster.shared.place = "player" }
        .onDisappear { BookMaster.shared.place = "library" }
        #if DEBUG
        // CI simulator run: show the chapter list (Debug/DebugScenario.swift)
        .task {
            guard UserDefaults.standard.string(forKey: "PTDebugPlayerSheet") == "chapters" else { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            showChapters = true
        }
        #endif
        // keyed to the image instance so a mid-listen jacket swap re-tints
        .task(id: player.coverImage.map { ObjectIdentifier($0) }) {
            if let color = player.coverImage?.averageColor { tint = Color(color) }
            else { tint = BookCoverView.colour(for: player.bookTitle, author: player.bookAuthor) }
        }
        .onChange(of: voiceBoost) { _, _ in player.refreshVoiceTap() }
        .onChange(of: trimSilence) { _, _ in player.refreshVoiceTap() }
        .sheet(isPresented: $showClips) {
            ClipListSheet(player: player)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showChapters) {
            ChapterListSheet(player: player)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert((player.notice ?? "Pageturner").ptAlertTitle(or: "Pageturner"), isPresented: Binding(
            get: { player.notice != nil },
            set: {
                guard !$0 else { return }
                player.notice = nil
                // a player with nothing to play is not left standing over the app — the book's page is where it was asked for
                if player.cannotOpen {
                    onStop()
                    onClose()
                }
            }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.notice ?? "")
        }
    }

    // MARK: Pieces

    private var backdrop: some View {
        // the book's colour poured in from the top and settling over the rest of the player — the art is the only picture
        // on the screen. Under the top fifth the wash is the even 0.22 the muted lines were measured on.
        Color.ptPage
            .overlay(LinearGradient(stops: [.init(color: tint.opacity(0.42), location: 0),
                                            .init(color: tint.opacity(0.22), location: 0.18),
                                            .init(color: tint.opacity(0.22), location: 1)],
                                    startPoint: .top, endPoint: .bottom))
            // a new book's colour pours in rather than switching
            .ptAnimation(.smooth(duration: 0.9), value: tint)
            .ignoresSafeArea()
    }

    private var topBar: some View {
        HStack {
            PTIconButton(systemImage: "chevron.down", label: "Close player") { onClose() }
            Spacer()
            Menu {
                if let ebook = Companion.match(for: player.record, in: library.books.filter { !library.hasNoFile($0) }) {
                    Button { read(ebook) } label: {
                        Label("Read from Here", systemImage: "book")
                    }
                }
                if player.chapters.count > 1 {
                    Button { showChapters = true } label: {
                        Label("Chapters", systemImage: "list.bullet")
                    }
                }
                Button { router.showSettings = true } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                Button(role: .destructive) {
                    onStop()
                } label: {
                    Label("Stop and Close", systemImage: "stop.circle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .ptGlass(in: Circle(), interactive: true)
            }
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// Over to the ebook of this book, at the same place: the chapter being played by name, or the same share.
    private func read(_ ebook: Book) {
        let marks = player.chapters.map { Companion.Mark(title: $0.title, start: $0.start) }
        let place = Companion.place(at: player.position, in: marks, end: player.duration)
        player.pause()
        OpenAt.request(.companion(place), for: ebook.id)
        onClose()
        router.open(ebook, library: library)
    }

    private var artwork: some View {
        Group {
            if let cover = player.coverImage {
                // the jacket's own shape — m4b art is often square but fetched
                // covers are 2:3, and a forced square crop cut them short
                Image(uiImage: cover).resizable().scaledToFit()
            } else {
                // no art: the book's own jacket, as on the shelf, with the headphones that say it is heard
                BookCoverView(book: player.record, cover: nil, showsBadges: false)
            }
        }
        // the art takes the room it can, softly rounded, resting on the colour behind it
        .frame(maxWidth: 340, maxHeight: 340)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: player.isPlaying ? 28 : 12, y: player.isPlaying ? 14 : 6)
        // playing, the art lifts a little and settles back rather than switching
        .scaleEffect(player.isPlaying ? 1 : 0.97)
        .ptAnimation(.spring(duration: 0.6, bounce: 0.08), value: player.isPlaying)
        // it opens turning on its spine to face you, and is never quite still after
        .ptTiltIn(delay: 0.15)
        .ptFloat(lift: 4, tilt: 2, period: 7)
        .contentShape(Rectangle())
        .onTapGesture { player.togglePlay() }
        .accessibilityHidden(true)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // the sound, drawn: its bars light in turn while it plays
                Image(systemName: "waveform")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.ptAccent)
                    .ptSymbolPlaying(active: player.isPlaying)
                    .accessibilityHidden(true)
                PTRunningHead(title: player.isPlaying ? "Now playing" : "Paused",
                              folio: "\(Int((min(max(player.duration > 0 ? shownPosition / player.duration : 0, 0), 1) * 100).rounded()))%")
            }
            displayTitle
                .multilineTextAlignment(.leading)
                .lineLimit(3)
            if !player.bookAuthor.isEmpty {
                Text(player.bookAuthor)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let chapter = shownChapter, player.chapters.count > 1 {
                Text(chapter.title)
                    .font(.subheadline)
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(1)
            }
        }
    }

    /// The book's name, whole and in one colour: the app's heaviest statement on the screen. It used to be printed with
    /// its first word in the seal's ink, which read as a title page's rubrication rather than as a poster's title.
    private var displayTitle: Text {
        Text(player.bookTitle.trimmingCharacters(in: .whitespaces))
            .font(.ptDisplay(.title))
    }

    private var scrubber: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(get: { shownPosition }, set: { scrubbing = $0 }),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if !editing, let target = scrubbing {
                        player.seek(to: target, resume: player.isPlaying)
                        scrubbing = nil
                    }
                }
            )
            .tint(.ptAccent)
            .accessibilityLabel("Position")
            .accessibilityValue("\(format(shownPosition)) of \(format(player.duration))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.skip(by: skipFwd)
                case .decrement: player.skip(by: -skipBack)
                @unknown default: break
                }
            }
            HStack {
                Text(format(shownPosition)).monospacedDigit()
                Spacer()
                // "in book" only once a chapter line below could be confused with it
                Text(player.chapters.count > 1
                     ? "-\(format(max(player.duration - shownPosition, 0))) in book"
                     : "-" + format(max(player.duration - shownPosition, 0)))
                    .monospacedDigit()
            }
            if let chapter = shownChapter, player.chapters.count > 1 {
                // its own line: at large text sizes it used to share a row with
                // the remaining time and wrap onto it
                Text("\(format(max(chapter.end - shownPosition, 0))) left in chapter")
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .font(.ptFolio(.caption))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 32)
    }

    private var transport: some View {
        let chapterSkips = player.chapters.count > 1
        return PTGlassGroup(spacing: 14) {
            HStack(spacing: chapterSkips ? 10 : 18) {
                if chapterSkips {
                    transportButton("backward.end.fill", label: "Previous chapter", size: 50, taps: skips[0]) {
                        skips[0] += 1
                        player.previousChapter()
                    }
                }
                transportButton("gobackward.\(Int(skipBack))", label: "Back \(Int(skipBack)) seconds", size: chapterSkips ? 56 : 64,
                                taps: skips[1]) {
                    skips[1] += 1
                    player.skip(by: -skipBack)
                }
                .contextMenu {
                    Section("Skip back by") {
                        ForEach(PlaybackSection.skips, id: \.self) { s in
                            Button { skipBack = s } label: {
                                if s == skipBack { Label("\(Int(s)) seconds", systemImage: "checkmark") }
                                else { Text("\(Int(s)) seconds") }
                            }
                        }
                    }
                }
                Button { player.togglePlay() } label: {
                    Group {
                        if player.isLoading {
                            ProgressView().tint(Color.ptOnAccent)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 34, weight: .semibold))
                                .ptSymbolSwap(on: player.isPlaying)
                        }
                    }
                    .foregroundStyle(Color.ptOnAccent)
                    .frame(width: 88, height: 88)
                    // the one gem on the player: poured, lit along its top, with a warm shadow under it
                    .background {
                        Circle()
                            .fill(LinearGradient.ptGem)
                            .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .clear],
                                                                          startPoint: .top, endPoint: .center),
                                                           lineWidth: 1))
                            .shadow(color: Color.ptGemBottom.opacity(0.5), radius: 18, y: 10)
                    }
                    // while it plays, rings spread out from behind the gem — the sound, drawn
                    .background { PTPulseRings(active: player.isPlaying) }
                    .contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .disabled(player.isLoading)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                transportButton("goforward.\(Int(skipFwd))", label: "Forward \(Int(skipFwd)) seconds", size: chapterSkips ? 56 : 64,
                                taps: skips[2]) {
                    skips[2] += 1
                    player.skip(by: skipFwd)
                }
                .contextMenu {
                    Section("Skip forward by") {
                        ForEach(PlaybackSection.skips, id: \.self) { s in
                            Button { skipFwd = s } label: {
                                if s == skipFwd { Label("\(Int(s)) seconds", systemImage: "checkmark") }
                                else { Text("\(Int(s)) seconds") }
                            }
                        }
                    }
                }
                if chapterSkips {
                    transportButton("forward.end.fill", label: "Next chapter", size: 50, taps: skips[3]) {
                        skips[3] += 1
                        player.nextChapter()
                    }
                }
            }
        }
        .padding(.vertical, 18)
    }

    private func transportButton(
        _ symbol: String, label: String, size: CGFloat, taps: Int, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .medium))
                // each tap, the arrow answers with a bounce
                .ptSymbolBounce(on: taps)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .ptGlass(in: Circle(), interactive: true)
        .accessibilityLabel(label)
    }

    /// Speed, sleep, chapters, marks: each with its word when the row has room for them, icons alone when it has not.
    /// Four labelled pills are wider than a phone (the row spilled over both edges and "Chapters" broke mid-word), so
    /// the choice is the row's width, not only the text size.
    private var extras: some View {
        ViewThatFits(in: .horizontal) {
            extrasRow(compact: false)
            extrasRow(compact: true)
        }
    }

    private func extrasRow(compact: Bool) -> some View {
        PTGlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                Menu {
                    Section("Sound") {
                        Toggle("Voice boost", isOn: $voiceBoost)
                        Toggle("Trim silence", isOn: $trimSilence)
                    }
                    Section("Speed") {
                        ForEach([0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                            Button { player.rate = Float(rate) } label: {
                                if abs(Double(player.rate) - rate) < 0.01 {
                                    Label(speedLabel(rate), systemImage: "checkmark")
                                } else {
                                    Text(speedLabel(rate))
                                }
                            }
                        }
                        // the same speed in every book, rather than one kept book by book
                        Toggle("For Every Book", isOn: Binding(
                            get: { AudioPlayer.rateForEveryBook },
                            set: { AudioPlayer.rateForEveryBook = $0 }))
                    }
                } label: {
                    chip(speedLabel(Double(player.rate)), symbol: "speedometer", compact: compact)
                        .ptNumberRoll(on: player.rate)
                }
                .accessibilityLabel("Playback speed")

                Menu {
                    // the length last chosen, at the top: the same timer most nights is one tap again
                    if lastSleep > 0 {
                        Button("\(Int(lastSleep)) minutes") { setSleep(minutes: Int(lastSleep)) }
                    }
                    Button("Off") { setSleep(minutes: nil) }
                    ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { minutes in
                        Button { setSleep(minutes: minutes) } label: {
                            if minutes == Int(lastSleep) {
                                Label("\(minutes) minutes", systemImage: "checkmark")
                            } else {
                                Text("\(minutes) minutes")
                            }
                        }
                    }
                    if player.chapters.count > 1 {
                        Button("End of chapter") { player.setSleepTimerToChapterEnd() }
                    }
                } label: {
                    if player.sleepsAtChapterEnd {
                        // the deadline moves with the playhead, so minutes left would read "1m" once the boundary
                        // was reached while paused — with the bell still set for play() to re-aim
                        chip("Chapter end", symbol: "moon.fill", compact: compact)
                    } else if let left = player.sleepRemaining {
                        chip("\(Int(left / 60) + 1)m", symbol: "moon.fill", compact: compact)
                            .ptNumberRoll(on: Int(left / 60))
                    } else {
                        chip("Sleep", symbol: "moon", compact: compact)
                    }
                }
                // the moon fills as the timer is set
                .ptSymbolSwap(on: player.sleepRemaining != nil || player.sleepsAtChapterEnd)
                .accessibilityLabel("Sleep timer")

                if player.chapters.count > 1 {
                    Button { showChapters = true } label: {
                        chip("Chapters", symbol: "list.bullet", compact: compact)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chapters")
                }

                Menu {
                    Button { player.addClip() } label: {
                        Label("Mark This Place", systemImage: "bookmark")
                    }
                    if !player.clips.isEmpty {
                        Button { showClips = true } label: {
                            Label("Show Marks (\(player.clips.count))", systemImage: "list.bullet")
                        }
                    }
                } label: {
                    chip(player.clips.isEmpty ? "Mark" : "Marks", symbol: "bookmark", compact: compact)
                        // a place marked: the bookmark bounces
                        .ptSymbolBounce(on: player.clips.count)
                }
                .accessibilityLabel("Marks")
                .sensoryFeedback(.success, trigger: player.clips.count) { old, new in new > old }
            }
        }
    }

    /// A glass pill with an icon and a word; just the icon when the row is out of room, or the text is large
    /// enough that the words won't fit (each control has its own VoiceOver label).
    private func chip(_ text: String, symbol: String, compact: Bool = false) -> some View {
        Group {
            if compact || typeSize >= .xxxLarge {
                Image(systemName: symbol)
                    .font(.title3)
                    .frame(minWidth: 56, minHeight: 48)
            } else {
                Label(text, systemImage: symbol)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
            }
        }
        .foregroundStyle(.primary)
        .ptGlassCapsule(interactive: true)
    }

    private func format(_ seconds: TimeInterval) -> String {
        PlaybackClock.text(seconds)
    }
}

/// Every chapter with where it starts; tap one to jump there.
private struct ChapterListSheet: View {
    @ObservedObject var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(player.chapters) { chapter in
                    let current = chapter.id == player.currentChapterIndex
                    Button {
                        player.goToChapter(chapter.id)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(chapter.title)
                                    .font(.body.weight(current ? .semibold : .regular))
                                    .foregroundStyle(current ? Color.ptAccent : Color.primary)
                                    .lineLimit(2)
                                Text(Self.format(chapter.length))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if current {
                                Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                                    .foregroundStyle(Color.ptAccent)
                                    .accessibilityHidden(true)
                            }
                            Text(Self.format(chapter.start))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .id(chapter.id)
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
                .listStyle(.plain)
                .onAppear {
                    if let index = player.currentChapterIndex { proxy.scrollTo(index, anchor: .center) }
                }
            }
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private static func format(_ seconds: TimeInterval) -> String {
        PlaybackClock.text(seconds)
    }
}


/// The places marked in an audiobook: tap to go there, add a note, swipe to remove.
private struct ClipListSheet: View {
    @ObservedObject var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PTList {
                ForEach(player.clips) { clip in
                    ClipRow(clip: clip,
                            onGo: { player.goToClip(clip); dismiss() },
                            onNote: { player.setClipNote(clip.id, note: $0) })
                }
                .onDelete { offsets in
                    for index in offsets { player.removeClip(player.clips[index].id) }
                }
            }
            .listStyle(.plain)
            .overlay {
                if player.clips.isEmpty {
                    ContentUnavailableView(
                        "No Marks", systemImage: "bookmark",
                        description: Text("Use Mark in the player to keep your place with a note."))
                }
            }
            .navigationTitle("Marks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct ClipRow: View {
    let clip: AudioClip
    let onGo: () -> Void
    let onNote: (String) -> Void
    @State private var note: String

    init(clip: AudioClip, onGo: @escaping () -> Void, onNote: @escaping (String) -> Void) {
        self.clip = clip
        self.onGo = onGo
        self.onNote = onNote
        _note = State(initialValue: clip.note)
    }

    private var time: String {
        PlaybackClock.text(clip.time)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onGo) {
                HStack {
                    Text(time).font(.body.monospacedDigit().weight(.semibold)).foregroundStyle(Color.ptAccent)
                    if let chapter = clip.chapter {
                        Text(chapter).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "play.circle").foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Go to \(time)")
            TextField("Add a note", text: $note, axis: .vertical)
                .font(.callout)
                .lineLimit(1...4)
                .onSubmit { onNote(note) }
                // and when the row goes away (the sheet closing), so a note is never lost
                .onDisappear { if note != clip.note { onNote(note) } }
        }
        .padding(.vertical, 2)
    }
}
