import SwiftUI

/// The Reading tab is the book you are in, as a poster: its cover standing on a stage of the book's own colour across
/// the page, the title and what is left of it printed on that stage, and one solid button — not a card beside a small
/// cover on a list. Beneath it: the day's reading, the others you have begun, and the other reader.
struct ReadingNowView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @ObservedObject private var log = ReadingLog.shared
    /// "Open Library" on the empty state.
    var onBrowse: () -> Void
    @State private var showHighlights = false

    /// How many highlights and saved words there are, across the library — the row to them shows when there are any.
    private var notesCount: Int {
        library.books.reduce(0) { $0 + $1.highlights.count + $1.words.count }
    }

    private var current: Book? { library.continueBook }

    /// The other books that have been started and not finished, the most recently opened first.
    private var alsoReading: [Book] {
        library.books
            .filter { $0.id != current?.id && ($0.progression ?? 0) > 0.001 && ($0.progression ?? 0) < 0.995 }
            // a PDF and its text version are one book: the one opened last stands for both
            .filter { !library.isOlderVersion($0) }
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
            .prefix(9).map { $0 }
    }

    /// An audiobook on the go that isn't already the continue book — so a
    /// paused listen isn't lost among the also-reading covers.
    private var listening: Book? {
        library.books
            .filter { $0.isAudio && $0.id != current?.id
                && ($0.progression ?? 0) > 0.001 && ($0.progression ?? 0) < 0.995 }
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
            .first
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

    /// "~2 h 10 min left" at this reader's pace, for a book of text.
    private func timeLeft(_ book: Book) -> String? {
        guard !book.isAudio, let pace = ReadingPace.minutesPerBook(log.sessions, bookID: book.id),
              let left = ReadingPace.minutesLeft(progress: book.progression ?? 0, minutesPerBook: pace)
        else { return nil }
        return ReadingPace.label(minutesLeft: left)
    }

    /// "Done around Mar 2 at this pace", from the last three weeks of sittings with this book.
    private func finishForecast(_ book: Book) -> String? {
        guard let forecast = ReadingTrends.forecast(log.sessions, bookID: book.id, progress: book.progression ?? 0) else { return nil }
        return ReadingTrends.label(forecast)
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
                            finish: finishForecast(book)
                        ) {
                            router.open(book, library: library)
                        }
                    } else {
                        empty
                    }
                    if AppPrefs.statsTracking {
                        ReadingGoalCard().padding(.horizontal, 18)
                    }
                    // what is being listened to and what comes next, side by side under the art
                    if listening != nil || nextVolume != nil {
                        HStack(alignment: .top, spacing: 14) {
                            if let audio = listening {
                                ReadingTile(book: audio, cover: library.coverThumbnail(for: audio, maxPixels: 400),
                                            eyebrow: "Keep listening", detail: nil) {
                                    router.open(audio, library: library)
                                }
                            }
                            if let next = nextVolume {
                                ReadingTile(book: next, cover: library.coverThumbnail(for: next, maxPixels: 400),
                                            eyebrow: "Next in the series", detail: SeriesShelf.place(of: next)) {
                                    router.open(next, library: library)
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                    PartnerStrip().padding(.horizontal, 18)
                    // every highlight and saved word, from every book
                    if notesCount > 0 {
                        Button { showHighlights = true } label: { notesRow }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 18)
                    }
                    if !alsoReading.isEmpty {
                        PTRunningHead(title: "Also reading", folio: "\(alsoReading.count)")
                            .padding(.horizontal, 18)
                        // the others as a wall of covers, edge to edge, named on the covers themselves
                        BookGrid(books: alsoReading)
                    }
                }
                .padding(.bottom, 28)
                .ptReadableWidth()
            }
            .ptSoftScrollEdges()
            .ptPage()
            .navigationTitle("Read")
            .toolbar { SettingsToolbarItem(router: router) }
            .sheet(isPresented: $showHighlights) { HighlightsHubView() }
        }
    }

    /// Nothing has been begun: the room is empty, and says what would stand in it.
    private var empty: some View {
        ContentUnavailableView {
            Label("Nothing in progress", systemImage: "book")
        } description: {
            Text("Open a book from your library and it waits for you here.")
        } actions: {
            Button("Open Library", action: onBrowse)
            Button { router.showImporter = true } label: {
                Label("Add Books", systemImage: "plus")
            }
        }
        .padding(.top, 60)
        .padding(.horizontal, 18)
    }

    /// Everything kept from every book, as one line to it.
    private var notesRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "highlighter")
                .font(.title3)
                .foregroundStyle(Color.ptAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Highlights & saved words").font(.ptDisplay(.headline))
                Text("\(notesCount) across your books")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens them")
    }
}

/// The book you are in, as a soft card: its cover resting on a warm surface washed with the book's own colour, its title
/// beneath it, what is left of it, and one gentle button — calm, with nothing on it white-on-colour or hard-edged.
struct ContinueStage: View {
    let book: Book
    let cover: UIImage?
    let timeLeft: String?
    let finish: String?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The card's wash, once the cover has been sampled — the jacket's colour until it has.
    @State private var tint: Color?

    private var fraction: Double { min(max(book.progression ?? 0, 0), 1) }
    private var percent: Int { Int((fraction * 100).rounded()) }

    var body: some View {
        let lines = [timeLeft, finish].compactMap { $0 }
        VStack(alignment: .leading, spacing: 16) {
            BookCoverView(book: book, cover: cover, showsBadges: false, corner: 10)
                .frame(height: typeSize.isAccessibilitySize ? 200 : 260)
                .frame(maxWidth: .infinity)
                // resting on the card rather than floating above it
                .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.isAudio ? "Keep listening" : "Continue reading")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.ptAccent)
                Text(book.title.trimmingCharacters(in: .whitespaces))
                    .font(.ptDisplay(.title))
                    .foregroundStyle(.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? 5 : 3)
                    .multilineTextAlignment(.leading)
                if !book.author.isEmpty {
                    Text(book.author)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !lines.isEmpty {
                    Text(lines.joined(separator: "  ·  "))
                        .font(.footnote)
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(2)
                }
            }
            progress
            Button(action: action) {
                Label(book.isAudio ? "Play" : "Read",
                      systemImage: book.isAudio ? "play.fill" : "book.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .ptButtonStyle(prominent: true)
            .controlSize(.large)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ptCard(cornerRadius: 28, tint: tint ?? BookCoverView.colour(for: book.title, author: book.author))
        .padding(.horizontal, 18)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        // keyed to the image instance, so a swapped jacket re-tints the card
        .task(id: book.title + (cover.map { String(ObjectIdentifier($0).hashValue) } ?? "")) {
            tint = BookCoverView.tint(for: book, cover: cover)
        }
        .accessibilityElement(children: .contain)
    }

    /// Where the reader is: a soft bar in the app's own colour, settling into each new place rather than jumping to it.
    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            PTRibbon(fraction: fraction)
            HStack {
                Text("\(percent)%")
                Spacer(minLength: 8)
                Text(book.isAudio ? "Audiobook" : "Book")
            }
            .font(.ptFolio(.caption2))
            .foregroundStyle(Color.ptMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(percent) percent")
    }
}

