import SwiftUI

/// The Reading tab is the book you are in, as the screen's hero: its cover standing on the poured leaf green, the title
/// and what is left of it in white on it, and one white button — and, the same under it, the latest of the other kind:
/// the audiobook you are listening to, or the book you are reading when the audiobook was opened last. Beneath them:
/// the day's reading, the others you have begun, and the other reader.
struct ReadingNowView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @ObservedObject private var log = ReadingLog.shared
    /// "Open Library" on the empty state.
    var onBrowse: () -> Void
    @State private var showHighlights = false
    /// Paper thrown when the day's goal is reached (once a day, `ReadingGoalCard`).
    @State private var celebrate = 0

    /// How many highlights and saved words there are, across the library — the row to them shows when there are any.
    private var notesCount: Int {
        library.books.reduce(0) { $0 + $1.highlights.count + $1.words.count }
    }

    private var current: Book? { library.continueBook }

    /// The other books that are being read, the most recently opened first — not the ones with a card of their own
    /// above, and never one set aside (`SetAside.isReading`).
    private var alsoReading: [Book] {
        let shown = Set([current?.id, otherKind?.id].compactMap { $0 })
        return library.books
            .filter { !shown.contains($0.id) && SetAside.isReading($0) }
            // a PDF and its text version are one book: the one opened last stands for both
            .filter { !library.isOlderVersion($0) }
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
            .prefix(9).map { $0 }
    }

    /// The latest book of the other kind on the go — the audiobook when the book in front is one you read, the book you
    /// read when it is an audiobook — so neither is lost among the also-reading covers whichever was opened last. It
    /// gets a hero of its own, the same as the first. A book set aside is not one on the go (`SetAside.isReading`).
    private var otherKind: Book? {
        guard let current else { return nil }
        return library.books
            .filter { $0.isAudio != current.isAudio && $0.id != current.id && SetAside.isReading($0) }
            // a PDF and its text version are one book: the one opened last stands for both
            .filter { !library.isOlderVersion($0) }
            .max { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }
    }

    /// The next volume of a series whose latest book was finished, if it has not been started.
    private var nextVolume: Book? {
        library.books
            .filter { ($0.progression ?? 0) >= 0.995 && $0.series != nil }
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
            .lazy
            .compactMap { library.nextInSeries(after: $0) }
            .first { ($0.progression ?? 0) < 0.001 && $0.id != current?.id }
    }

    /// "~2 h 10 min left": for an audiobook at the speed it plays at; for a book of text at this reader's pace, or —
    /// one they have been listening to — at the read-aloud voice's, at the speed it is set to.
    private func timeLeft(_ book: Book) -> String? {
        if book.isAudio {
            return ReadingPace.listeningLeft(position: book.audioPosition, progress: book.progression,
                                             rate: AudioPlayer.startingRate(for: book))
                .map { ReadingPace.label(minutesLeft: $0) }
        }
        return ReadingPace.bookMinutesLeft(log.sessions, bookID: book.id, progress: book.progression ?? 0,
                                           voiceRate: BookLooks.settings(for: book.id).speechRate)
            .map { ReadingPace.label(minutesLeft: $0) }
    }

    /// "Done around Mar 2 at this pace", from the last three weeks of sittings with this book.
    private func finishForecast(_ book: Book) -> String? {
        guard let forecast = ReadingTrends.forecast(log.sessions, bookID: book.id, progress: book.progression ?? 0) else { return nil }
        return ReadingTrends.label(forecast)
    }

    /// "Finish by 20 March · about 32 pages a day" — the date the reader means to finish by, under the hero's ribbon
    /// (`FinishPlan`), in listening time at the speed an audiobook plays; nil without one, for a date that has gone,
    /// and for a finished book.
    private func planLine(_ book: Book) -> String? {
        guard let plan = book.finishPlan(log.sessions, rate: AudioPlayer.startingRate(for: book)) else { return nil }
        return "Finish by \(plan.due.formatted(.dateTime.month(.wide).day())) · \(FinishPlan.label(plan))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // the book itself first: the cover is the page, the words are printed on it
                    if let book = current {
                        ContinueStage(
                            book: book,
                            cover: library.coverThumbnail(for: book, maxPixels: 900),
                            timeLeft: timeLeft(book),
                            finish: finishForecast(book),
                            plan: planLine(book)
                        ) {
                            router.open(book, library: library)
                        }
                        .ptEntrance(0)
                    } else {
                        empty
                    }
                    // the book being listened to (or read, when the audiobook was opened last), poured the same way: a
                    // second book you are in
                    if let other = otherKind {
                        ContinueStage(
                            book: other,
                            cover: library.coverThumbnail(for: other, maxPixels: 900),
                            timeLeft: timeLeft(other),
                            finish: finishForecast(other),
                            plan: planLine(other)
                        ) {
                            router.open(other, library: library)
                        }
                        .ptEntrance(1)
                    }
                    if AppPrefs.statsTracking {
                        ReadingGoalCard { celebrate += 1 }
                            .padding(.horizontal, 18)
                            .ptEntrance(2)
                    }
                    // what comes next, at the size it stood beside the listening tile: alone at full width its cover
                    // filled the screen
                    if let next = nextVolume {
                        HStack(alignment: .top, spacing: 14) {
                            ReadingTile(book: next, cover: library.coverThumbnail(for: next, maxPixels: 400),
                                        eyebrow: "Next in the series", detail: SeriesShelf.place(of: next)) {
                                router.open(next, library: library)
                            }
                            Color.clear
                                .frame(maxWidth: .infinity, maxHeight: 0)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 18)
                        .ptEntrance(3)
                    }
                    PartnerStrip()
                        .padding(.horizontal, 18)
                        .ptEntrance(4)
                    // every highlight and saved word, from every book
                    if notesCount > 0 {
                        Button { showHighlights = true } label: { notesRow }
                            .buttonStyle(PressableStyle())
                            .padding(.horizontal, 18)
                            .ptEntrance(5)
                    }
                    if !alsoReading.isEmpty {
                        PTRunningHead(title: "Also reading", folio: "\(alsoReading.count)")
                            .padding(.horizontal, 18)
                            .ptEntrance(6)
                        // the others as a wall of covers, edge to edge, named on the covers themselves
                        BookGrid(books: alsoReading)
                            .ptEntrance(7)
                    }
                }
                .padding(.bottom, 28)
                .ptReadableWidth()
            }
            .ptSoftScrollEdges()
            .ptDockScroll()
            .ptPage()
            // the day's goal reached: paper over the whole screen, not just the card
            .overlay { PTConfetti(trigger: celebrate, origin: UnitPoint(x: 0.5, y: 0.4)).ignoresSafeArea() }
            .navigationTitle("Read")
            .toolbar { SettingsToolbarItem(router: router) }
            .sheet(isPresented: $showHighlights) { HighlightsHubView() }
        }
    }

    /// Nothing has been begun: the room is empty, and says what would stand in it.
    private var empty: some View {
        PTEmpty {
            Label("Nothing in progress", systemImage: "book")
        } description: {
            Text("Open a book from your library and it waits for you here.")
        } actions: {
            Button("Open Library", action: onBrowse)
            Button { BookFilePicker.present { await addFiles($0) } } label: {
                Label("Add Books", systemImage: "plus")
            }
        }
        .padding(.top, 60)
        .padding(.horizontal, 18)
        .ptSymbolBounceOnAppear()
        .ptEntrance(0)
    }

    /// Everything kept from every book, as one line to it.
    private var notesRow: some View {
        HStack(spacing: 14) {
            PTIconTile(systemImage: "highlighter", size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Highlights & saved words").font(.ptDisplay(.headline))
                Text("\(notesCount) across your books")
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .ptCard(cornerRadius: 22)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens them")
    }

    /// Files picked in Files, in the library: added, and the library says what came in (`AppRouter.justAdded`).
    private func addFiles(_ urls: [URL]) async {
        router.showAdded(await library.add(urls))
    }
}

/// The book you are in, on the screen's poured surface: the suite's leaf green with its cover standing on it, the title
/// in the display serif and what is left of it in white, a white bar for where you are, and a white pill to go back in —
/// the same hero BookMaster opens on. An audiobook on the go beside the book being read gets one of its own, the same.
struct ContinueStage: View {
    let book: Book
    let cover: UIImage?
    let timeLeft: String?
    let finish: String?
    /// "Finish by 20 March · about 32 pages a day" — the date the reader means to finish by (`FinishPlan`), said under
    /// the ribbon; nil when no date is set, and for a book that is finished or a date that has gone.
    var plan: String? = nil
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var fraction: Double { min(max(book.progression ?? 0, 0), 1) }
    private var percent: Int { Int((fraction * 100).rounded()) }

    var body: some View {
        let lines = [timeLeft, finish].compactMap { $0 }
        VStack(alignment: .leading, spacing: 18) {
            PTEyebrow(book.isAudio ? "Keep listening" : "Continue reading", colour: .white.opacity(0.92))
            // the book standing on the pour: it turns in on its spine as the screen opens, and is never quite still after
            BookSolidView(book: book, cover: cover, delay: 0.2)
                .frame(height: typeSize.isAccessibilitySize ? 200 : 250)
                .ptFloat()
                .frame(maxWidth: .infinity)
                // lifted off the pour a little, beside its own shadow on it
                .shadow(color: .black.opacity(0.22), radius: 14, y: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.title.trimmingCharacters(in: .whitespaces))
                    .font(.ptDisplay(.largeTitle))
                    .lineLimit(typeSize.isAccessibilitySize ? 5 : 3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !book.author.isEmpty {
                    Text(book.author)
                        .font(.headline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
                if !lines.isEmpty {
                    Text(lines.joined(separator: "  ·  "))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(2)
                }
            }
            progress
            Button(action: action) {
                Label(book.isAudio ? "Play" : "Read",
                      systemImage: book.isAudio ? "play.fill" : "book.fill")
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PTHeroButtonStyle())
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ptHero()
        .padding(.horizontal, 18)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .accessibilityElement(children: .contain)
    }

    /// Where the reader is: the percent as a figure, and a white bar settling into each new place rather than jumping.
    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                // the percent counts up to where you are as the screen opens
                PTCountUp(value: Double(percent), format: { "\(Int($0.rounded()))%" }, delay: 0.3)
                    .font(.ptFigure(.title2))
                Spacer(minLength: 8)
                Text(book.isAudio ? "Audiobook" : "Book")
                    .font(.ptFolio(.caption))
                    .foregroundStyle(.white.opacity(0.92))
            }
            PTRibbon(fraction: fraction, onHero: true)
            if let plan {
                // the date the reader means to finish by, and what a day of it holds — under the ribbon
                Text(plan)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(percent) percent")
    }
}

