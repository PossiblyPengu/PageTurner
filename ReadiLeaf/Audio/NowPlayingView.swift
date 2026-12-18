import SwiftUI
import UIKit

/// The full player: the book's own colour poured over the whole screen (`PlayerPour` deepens it, `PTPour` pours it),
/// the cover bound as a book in the middle of it, the book's name in the display serif under it, a bar that spans the
/// chapter being played (or, asked for, the whole book), white transport round a white play button, and one glass dock
/// of tools that each say what they are set to. Everything on it is white, as on any pour. It fills the Reading tab
/// while an audiobook plays — the mini player stands in everywhere else.
struct NowPlayingView: View {
    @ObservedObject var player: AudioPlayer
    @Environment(AppRouter.self) private var router
    @EnvironmentObject private var library: LibraryStore
    let onStop: () -> Void
    /// The way off the player: the Reading tab is its home, so leaving is a tab switch.
    let onClose: () -> Void
    @State private var scrubbing: TimeInterval?
    /// The bar's span while a finger is on it: held, so dragging to a chapter's end doesn't move the bar under the finger.
    @State private var heldSpan: PlayerSpan?
    @AppStorage("audio-skip-back") private var skipBack = 15.0
    @AppStorage("audio-skip-fwd") private var skipFwd = 30.0
    /// The bar spans the whole book rather than the chapter being played.
    @AppStorage("player-bar-book") private var barIsBook = false
    /// The pour, 0xRRGGBB: the book's colour deepened for white words (`PlayerPour`). The jacket's until the art is in.
    @State private var pourTop: Int
    @State private var pourBottom: Int
    /// The ebook of this audiobook, if the library has it: "Read from Here". Found once a book, not every second.
    @State private var companion: Book?
    @State private var showChapters = false
    @State private var showClips = false
    @State private var showQueue = false
    @State private var queue = AudioQueue.shared
    /// The bookmark just made at the moment playing, being named and coloured (`BookmarkNoteSheet`).
    @State private var naming: Bookmark?
    /// The length of sleep timer chosen last, kept so the same one is a single tap again (Off leaves it as it was).
    @AppStorage("audio-sleep-min") private var lastSleep = 0.0
    /// One speed for every book, rather than one kept book by book — the key the player itself reads.
    @AppStorage(AudioPlayer.rateForEveryBookKey) private var rateEveryBook = false
    /// Taps on each skip, so its arrow turns with a bounce every time.
    @State private var skips = [0, 0, 0, 0]
    @AppStorage("audio-voice-boost") private var voiceBoost = false
    @AppStorage("audio-trim-silence") private var trimSilence = false
    @AppStorage("app-appearance") private var appAppearance = "system"
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(player: AudioPlayer, onStop: @escaping () -> Void, onClose: @escaping () -> Void) {
        _player = ObservedObject(wrappedValue: player)
        self.onStop = onStop
        self.onClose = onClose
        let stops = PlayerPour.stops(from: BookJacket.colour(title: player.bookTitle, author: player.bookAuthor))
        _pourTop = State(initialValue: stops.top)
        _pourBottom = State(initialValue: stops.bottom)
    }

    private var shownPosition: TimeInterval { scrubbing ?? player.position }

    /// The chapter at the place the bar is showing — which is somewhere else while the thumb is dragged.
    private var shownChapterIndex: Int? {
        player.chapters.count > 1 ? AudioChapters.index(at: shownPosition, in: player.chapters) : nil
    }

    /// What the bar spans: the chapter played (held while a finger is on it), or the whole book.
    private var barSpan: PlayerSpan {
        heldSpan ?? PlayerSpan.at(player.position, duration: player.duration, chapters: player.chapters,
                                  wholeBook: barIsBook)
    }

    /// The next queued book, said under the title while one waits.
    private var nextQueuedTitle: String? {
        let titles = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0.title) })
        return queue.summary(titles: titles)
    }

    /// "1x", "1.25x", "1.5x" — `%.2g` would round 1.25 to "1.2".
    private func speedLabel(_ rate: Double) -> String { String(format: "%.3gx", rate) }

    /// A sleep timer set, and its length kept for next time.
    private func setSleep(minutes: Int?) {
        if let minutes { lastSleep = Double(minutes) }
        player.setSleepTimer(minutes: minutes)
    }

    /// The pour's colours, for the few things drawn in them (the play button's symbol, the bar's chosen span).
    private var deep: Color { Color(rgb: pourBottom) }

    /// On the Read tab the player is the room, poured dark: the status bar, the tab bar and the sheets over it take the
    /// dark room's light ink. On another tab (the view is kept while the book plays) it asks for what the app asks for.
    private var scheme: ColorScheme? {
        if router.tab == .reading { return .dark }
        switch appAppearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        page
            .background(backdrop)
            .preferredColorScheme(scheme)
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
            // keyed to the image instance so a mid-listen jacket swap pours again
            .task(id: player.coverImage.map { ObjectIdentifier($0) }) {
                let base = player.coverImage?.averageColor?.rgb
                    ?? BookJacket.colour(title: player.bookTitle, author: player.bookAuthor)
                let stops = PlayerPour.stops(from: base)
                pourTop = stops.top
                pourBottom = stops.bottom
            }
            .task(id: player.record.id) { findCompanion() }
            .onChange(of: library.books.count) { _, _ in findCompanion() }
            .onChange(of: voiceBoost) { _, _ in player.refreshVoiceTap() }
            .onChange(of: trimSilence) { _, _ in player.refreshVoiceTap() }
            .sheet(isPresented: $showClips) {
                ClipListSheet(player: player)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showQueue) {
                AudioQueueSheet()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showChapters) {
                ChapterListSheet(player: player)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $naming) { bookmark in
                BookmarkNoteSheet(bookmark: bookmark, bookTitle: player.bookTitle, place: bookmark.title) { color, note in
                    setBookmarkNote(note, color: color, on: bookmark)
                }
            }
            .alert((player.notice ?? "ReadiLeaf").ptAlertTitle(or: "ReadiLeaf"), isPresented: Binding(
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

    private func findCompanion() {
        companion = Companion.match(for: player.record, in: library.books.filter { !library.hasNoFile($0) })
    }

    /// Bookmark This Moment…: the moment playing is marked at once — named for its chapter and the time into it —
    /// and its note and colour are asked for in the sheet the reader's bookmark button holds. The book's place is
    /// left as it was.
    private func bookmarkMoment() {
        guard let bookmark = player.addBookmark() else { return }
        naming = bookmark
    }

    /// Done on the bookmark's sheet: its note and colour onto the bookmark as the book is stored now, as the
    /// Bookmarks list writes them.
    private func setBookmarkNote(_ note: String, color: HighlightColor, on bookmark: Bookmark) {
        guard let book = library.books.first(where: { $0.id == player.record.id }),
              let bm = book.bookmarks.first(where: { $0.id == bookmark.id }) else { return }
        library.setBookmark(BookmarkNote.saving(note, color: color, on: bm), in: book.id)
    }

    // MARK: The page

    /// The top bar, then everything under it. When that is taller than the screen (landscape, large text) it scrolls.
    private var page: some View {
        VStack(spacing: 0) {
            topBar
            ViewThatFits(in: .vertical) {
                stack
                ScrollView { stack }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.bottom, 14)
        .ptReadableWidth(560)
        // a pour's ink: white words, and whatever the system draws (menus' labels, a spinner, glass) in the dark room's
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var stack: some View {
        if verticalSizeClass == .compact {
            // landscape: the book on the left, the rest beside it
            HStack(spacing: 28) {
                artwork
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 20) {
                    titles
                    scrubber
                    transport
                    dock
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
        } else {
            // Room is kept between every group, not only round the book: each gap is a spacer that never closes below
            // its minimum, so a tall screen shares what is left among them all and a short one gives it up in the book
            // first (asked its ideal, `ViewThatFits`, the book says a small one, so an SE's screen holds the player
            // unscrolled where it can, and scrolls where it can't).
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                artwork
                    .padding(.horizontal, 44)
                    .padding(.vertical, 12)
                    .frame(minHeight: 120, idealHeight: 150, maxHeight: 360)
                Spacer(minLength: 20)
                titles
                    .padding(.horizontal, 28)
                Spacer(minLength: 28)
                scrubber
                    .padding(.horizontal, 28)
                Spacer(minLength: 22)
                transport
                Spacer(minLength: 28)
                dock
                    .padding(.horizontal, 20)
            }
        }
    }

    private var backdrop: some View {
        // the book's colour poured over the whole screen, lit from above — the cover is the only picture on it
        PTPour(top: Color(rgb: pourTop), bottom: Color(rgb: pourBottom), vertical: true, reach: 460)
            // a new book's colour pours in rather than switching
            .ptAnimation(.smooth(duration: 0.9), value: pourTop)
            .ignoresSafeArea()
    }

    // MARK: Top

    private var topBar: some View {
        HStack(spacing: 12) {
            PTIconButton(systemImage: "chevron.down", label: "Close player", tint: .white) { onClose() }
            Spacer(minLength: 0)
            bookProgress
            Spacer(minLength: 0)
            moreMenu
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// How far through the book, and how long is left of it at this speed — over everything, as a running head is.
    private var bookProgress: some View {
        let share = player.duration > 0 ? min(max(shownPosition / player.duration, 0), 1) : 0
        let percent = "\(Int((share * 100).rounded()))%"
        let rate = Double(player.rate) > 0 ? Double(player.rate) : 1
        let minutesLeft = max(player.duration - shownPosition, 0) / rate / 60
        let line = player.duration > 0 && share < 0.995
            ? "\(percent) · \(ReadingPace.label(minutesLeft: minutesLeft))" : percent
        return HStack(spacing: 6) {
            // the sound, drawn: its bars light in turn while it plays
            Image(systemName: "waveform")
                .font(.caption.weight(.bold))
                .ptSymbolPlaying(active: player.isPlaying)
            Text(line)
                .font(.ptFolio(.footnote))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(player.isPlaying ? "Playing" : "Paused")
        .accessibilityValue(line.replacingOccurrences(of: "~", with: "about "))
    }

    private var moreMenu: some View {
        Menu {
            Button { bookmarkMoment() } label: {
                Label("Bookmark This Moment…", systemImage: "bookmark")
            }
            .disabled(player.isLoading)
            if let companion {
                Button { read(companion) } label: {
                    Label("Read from Here", systemImage: "book")
                }
            }
            if player.chapters.count > 1 {
                Button { showChapters = true } label: {
                    Label("Chapters", systemImage: "list.bullet")
                }
            }
            Button { showQueue = true } label: {
                Label(queue.count == 0 ? "Up Next" : "Up Next (\(queue.count))", systemImage: "square.stack")
            }
            if !player.clips.isEmpty {
                Button { showClips = true } label: {
                    Label("Marks", systemImage: "bookmark")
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
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .ptGlass(in: Circle(), interactive: true)
        }
        .accessibilityLabel("More")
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

    // MARK: The book

    private var artwork: some View {
        // the same book the Reading tab stands (`BookSolidView`) — its front board, the pages' edge, the spine in the
        // cover's colour — but facing you; a finger tilts it on its spine and leans it, far enough to show both
        BookSolidView(book: player.record, cover: player.coverImage, delay: 0.15, rest: 0, maxTilt: 56, maxLean: 16)
            .frame(maxWidth: 300, maxHeight: 380)
            // paused, the book settles back a little; playing, it comes forward
            .scaleEffect(player.isPlaying ? 1 : 0.94)
            .ptAnimation(.spring(duration: 0.6, bounce: 0.12), value: player.isPlaying)
            // while it plays it is never quite still
            .ptFloat(lift: 4, tilt: 1, period: 7, active: player.isPlaying)
            .contentShape(Rectangle())
            .onTapGesture { player.togglePlay() }
            .accessibilityHidden(true)
    }

    private var titles: some View {
        VStack(spacing: 6) {
            // the book's name, whole and in one colour: the heaviest words on the screen
            Text(player.bookTitle.trimmingCharacters(in: .whitespaces))
                .font(.ptDisplay(.title2))
                .multilineTextAlignment(.center)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                .minimumScaleFactor(0.85)
            if !player.bookAuthor.isEmpty {
                Text(player.bookAuthor)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(1)
            }
            if let next = nextQueuedTitle {
                Text(next)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: The bar

    private var scrubber: some View {
        let span = barSpan
        let chapters = player.chapters.count > 1
        return VStack(spacing: 12) {
            if chapters { chapterRow }
            PlayerBar(
                fraction: span.fraction(of: shownPosition),
                ticks: span.chapter == nil ? PlayerSpan.ticks(chapters: player.chapters, duration: player.duration) : [],
                active: scrubbing != nil,
                onChange: { fraction in
                    let held = heldSpan ?? span
                    heldSpan = held
                    scrubbing = held.position(at: fraction)
                },
                onEnd: {
                    if let target = scrubbing { player.seek(to: target, resume: player.isPlaying) }
                    scrubbing = nil
                    heldSpan = nil
                }
            )
            .accessibilityElement()
            .accessibilityLabel(span.chapter == nil ? "Position in the book" : "Position in the chapter")
            .accessibilityValue("\(format(span.played(at: shownPosition))) of \(format(span.length))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.skip(by: skipFwd)
                case .decrement: player.skip(by: -skipBack)
                @unknown default: break
                }
            }
            // a finger taking the bar is felt
            .sensoryFeedback(.impact(weight: .light), trigger: heldSpan != nil) { _, held in held }
            if typeSize.isAccessibilitySize {
                // large text: the times fill the row, so the switch takes one of its own
                times(span)
                if chapters { spanSwitch }
            } else {
                ZStack {
                    times(span)
                    if chapters { spanSwitch }
                }
            }
        }
    }

    /// Played and left of what the bar spans.
    private func times(_ span: PlayerSpan) -> some View {
        HStack {
            Text(format(span.played(at: shownPosition)))
            Spacer()
            Text("-" + format(span.left(at: shownPosition)))
        }
        .font(.ptFolio(.caption))
        .monospacedDigit()
        .foregroundStyle(.white.opacity(0.88))
    }

    /// The chapter being played, by name: a tap lists them all.
    private var chapterRow: some View {
        let index = shownChapterIndex
        let title = index.map { player.chapters[$0].title } ?? "Chapters"
        return Button { showChapters = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet")
                    .font(.footnote.weight(.bold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .opacity(0.7)
                Spacer(minLength: 8)
                if let index {
                    Text("\(index + 1) of \(player.chapters.count)")
                        .font(.ptFolio(.caption))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.88))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(index.map { "Chapter \($0 + 1) of \(player.chapters.count): \(title)" } ?? "Chapters")
        .accessibilityHint("Lists the chapters")
    }

    /// What the bar spans: the chapter, to scrub to the sentence, or the whole book, to cross it.
    private var spanSwitch: some View {
        HStack(spacing: 2) {
            spanOption("Chapter", book: false)
            spanOption("Book", book: true)
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.16)))
        .ptAnimation(.snappy(duration: 0.25), value: barIsBook)
    }

    private func spanOption(_ title: String, book: Bool) -> some View {
        let chosen = barIsBook == book
        return Button { barIsBook = book } label: {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(chosen ? deep : Color.white.opacity(0.88))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background {
                    if chosen { Capsule().fill(Color.white) }
                }
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(book ? "The bar spans the book" : "The bar spans the chapter")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: Transport

    private var transport: some View {
        let chapterSkips = player.chapters.count > 1
        return HStack(spacing: 0) {
            if chapterSkips {
                transportButton("backward.end.fill", label: "Previous chapter", symbol: 20, size: 48, taps: skips[0]) {
                    skips[0] += 1
                    player.previousChapter()
                }
                .opacity(0.86)
                Spacer(minLength: 2)
            }
            transportButton("gobackward.\(Int(skipBack))", label: "Back \(Int(skipBack)) seconds", symbol: 30, size: 62,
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
            Spacer(minLength: 2)
            playButton
            Spacer(minLength: 2)
            transportButton("goforward.\(Int(skipFwd))", label: "Forward \(Int(skipFwd)) seconds", symbol: 30, size: 62,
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
                Spacer(minLength: 2)
                transportButton("forward.end.fill", label: "Next chapter", symbol: 20, size: 48, taps: skips[3]) {
                    skips[3] += 1
                    player.nextChapter()
                }
                .opacity(0.86)
            }
        }
        .frame(maxWidth: chapterSkips ? 400 : 300)
        .padding(.horizontal, 16)
    }

    /// The one solid thing on the pour: a white disc, its symbol in the pour's deep end.
    private var playButton: some View {
        Button { player.togglePlay() } label: {
            Group {
                if player.isLoading {
                    ProgressView().tint(deep)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 32, weight: .bold))
                        .ptSymbolSwap(on: player.isPlaying)
                        // the triangle's weight sits left of its box: nudged, it looks centred
                        .offset(x: player.isPlaying ? 0 : 2)
                }
            }
            .foregroundStyle(deep)
            .frame(width: 82, height: 82)
            .background {
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.28), radius: 18, y: 10)
            }
            // while it plays, rings spread out from behind it — the sound, drawn
            .background { PTPulseRings(active: player.isPlaying, colour: .white) }
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .disabled(player.isLoading)
        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
    }

    private func transportButton(
        _ name: String, label: String, symbol: CGFloat, size: CGFloat, taps: Int, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: symbol, weight: .semibold))
                // each tap, the arrow answers with a bounce
                .ptSymbolBounce(on: taps)
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    // MARK: The dock

    /// Speed, sleep, a mark and — when the library has the ebook — reading on: one glass dock, each tool saying what it
    /// is set to under its symbol, so nothing is a guess. At accessibility text sizes the words go and the symbols stay
    /// (each has its VoiceOver label).
    private var dock: some View {
        HStack(spacing: 0) {
            speedTool
            sleepTool
            markTool
            if let companion {
                Button { read(companion) } label: {
                    toolLabel("book", "Read")
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Read from here")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .ptGlass(in: Capsule())
        .frame(maxWidth: 420)
    }

    private var captions: Bool { !typeSize.isAccessibilitySize }

    private func toolLabel(_ symbol: String, _ caption: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(height: 22)
            if captions {
                Text(caption)
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: captions ? 46 : 40)
        .contentShape(Rectangle())
    }

    private var speedTool: some View {
        Menu {
            Section("Sound") {
                Toggle("Voice boost", isOn: $voiceBoost)
                Toggle("Trim silence", isOn: $trimSilence)
            }
            Section("Speed") {
                ForEach(PlaybackSection.rates, id: \.self) { rate in
                    Button { player.rate = Float(rate) } label: {
                        if abs(Double(player.rate) - rate) < 0.01 {
                            Label(speedLabel(rate), systemImage: "checkmark")
                        } else {
                            Text(speedLabel(rate))
                        }
                    }
                }
                // the same speed in every book, rather than one kept book by book
                Toggle("For Every Book", isOn: $rateEveryBook)
            }
        } label: {
            toolLabel("speedometer", speedLabel(Double(player.rate)))
                .ptNumberRoll(on: player.rate)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Playback speed")
        .accessibilityValue(speedLabel(Double(player.rate)))
    }

    private var sleeping: Bool { player.sleepRemaining != nil || player.sleepsAtChapterEnd }

    private var sleepTool: some View {
        Menu {
            Button("Off") { setSleep(minutes: nil) }
            ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { minutes in
                Button { setSleep(minutes: minutes) } label: {
                    // the length chosen last is ticked: the same timer most nights is one tap again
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
                // the deadline moves with the playhead, so minutes left would read "1m" once the boundary was reached
                // while paused — with the bell still set for play() to re-aim
                toolLabel("moon.fill", "Chapter end")
            } else if let left = player.sleepRemaining {
                toolLabel("moon.fill", "\(Int(left / 60) + 1) min")
                    .ptNumberRoll(on: Int(left / 60))
            } else {
                toolLabel("moon", "Sleep")
            }
        }
        // the moon fills as the timer is set
        .ptSymbolSwap(on: sleeping)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Sleep timer")
        .accessibilityValue(player.sleepsAtChapterEnd ? "End of chapter"
                            : player.sleepRemaining.map { "\(Int($0 / 60) + 1) minutes" } ?? "Off")
    }

    /// A tap marks the place; held, it also lists the marks.
    private var markTool: some View {
        let count = player.clips.count
        return Menu {
            Button { player.addClip() } label: {
                Label("Mark This Place", systemImage: "bookmark")
            }
            if count > 0 {
                Button { showClips = true } label: {
                    Label("Show Marks (\(count))", systemImage: "list.bullet")
                }
            }
        } label: {
            toolLabel(count > 0 ? "bookmark.fill" : "bookmark", count == 0 ? "Mark" : "\(count) \(count == 1 ? "mark" : "marks")")
                // a place marked: the bookmark bounces
                .ptSymbolBounce(on: count)
        } primaryAction: {
            player.addClip()
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Mark this place")
        .accessibilityValue(count == 0 ? "" : "\(count) marked")
        .accessibilityHint(count > 0 ? "Touch and hold to show the marks" : "")
        .sensoryFeedback(.success, trigger: count) { old, new in new > old }
    }

    private func format(_ seconds: TimeInterval) -> String {
        PlaybackClock.text(seconds)
    }
}

/// The player's bar: a track of white on a veil of white, filled to the place, with a knob that grows under a finger
/// and, across the whole book, a tick where each chapter starts. Drawn rather than a `Slider`, which can't be made to
/// sit on a pour or to span a chapter.
private struct PlayerBar: View {
    let fraction: Double
    let ticks: [Double]
    let active: Bool
    let onChange: (Double) -> Void
    let onEnd: () -> Void

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let f = min(max(fraction.isFinite ? fraction : 0, 0), 1)
            let thick: CGFloat = active ? 10 : 6
            let knob: CGFloat = active ? 24 : 14
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(height: thick)
                Capsule()
                    .fill(Color.white)
                    .frame(width: max(width * f, thick), height: thick)
                ForEach(ticks.indices, id: \.self) { i in
                    Capsule()
                        .fill(Color.white.opacity(ticks[i] <= f ? 0 : 0.55))
                        .frame(width: 2, height: thick + 6)
                        .offset(x: width * ticks[i] - 1)
                }
                Circle()
                    .fill(Color.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                    .offset(x: min(max(width * f - knob / 2, -knob / 4), width - knob * 3 / 4))
            }
            .frame(width: width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onChange(Double($0.location.x / width)) }
                    .onEnded { _ in onEnd() }
            )
        }
        .frame(height: 30)
        .ptAnimation(.spring(duration: 0.25, bounce: 0.2), value: active)
    }
}

/// Every chapter of the audiobook being played, where it starts, and the audiobooks waiting to play after it. Tap a
/// chapter to jump there; swipe a queued book away to take it off the line, or clear the lot.
private struct ChapterListSheet: View {
    @ObservedObject var player: AudioPlayer
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var queue = AudioQueue.shared

    /// The queued books in order, one gone from the library left out.
    private var queued: [Book] {
        let byID = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0) })
        return queue.items.compactMap { byID[$0] }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                PTList {
                    Section {
                        ForEach(player.chapters) { chapter in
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
                                            .foregroundStyle(Color.ptMuted)
                                    }
                                    Spacer(minLength: 8)
                                    if current {
                                        Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                                            .foregroundStyle(Color.ptAccent)
                                            .accessibilityHidden(true)
                                    }
                                    Text(Self.format(chapter.start))
                                        .font(.callout.monospacedDigit())
                                        .foregroundStyle(Color.ptMuted)
                                }
                                .contentShape(Rectangle())
                            }
                            .id(chapter.id)
                            .accessibilityAddTraits(current ? .isSelected : [])
                        }
                    } header: {
                        PTRunningHead(title: "Chapters")
                    }
                    // the line: each other audiobook waiting, and its way off it
                    Section {
                        if queued.isEmpty {
                            Text("Play Next or Add to Queue on another audiobook to build the line.")
                                .font(.subheadline)
                                .foregroundStyle(Color.ptMuted)
                        } else {
                            ForEach(queued) { book in
                                queuedRow(book)
                            }
                            .onDelete { offsets in
                                for index in offsets { queue.drop(queued[index].id) }
                            }
                        }
                    } header: {
                        PTRunningHead(title: "Up Next")
                    } footer: {
                        if !queued.isEmpty {
                            Button("Clear the Queue") { queue.clear() }
                        }
                    }
                }
                .ptSoftScrollEdges()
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

    private func queuedRow(_ book: Book) -> some View {
        Button {
            // the tapped one jumps the line: the player takes it at once and it leaves the queue
            PlaybackCoordinator.shared.start(book, library: library)
            queue.drop(book.id)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                BookCoverView(book: book, cover: library.coverThumbnail(for: book, maxPixels: 96), showsRibbons: false)
                    .frame(width: 30, height: 45)
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                    Text(book.author.isEmpty ? (book.series ?? "") : book.author)
                        .font(.caption2)
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let p = book.progression, p > 0 {
                    Text("\(Int((p * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.ptMuted)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays it now and takes it off the queue")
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
                    PTEmpty(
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
                        Text(chapter).font(.subheadline).foregroundStyle(Color.ptMuted).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "play.circle").foregroundStyle(Color.ptMuted)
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
