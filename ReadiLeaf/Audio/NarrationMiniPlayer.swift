import SwiftUI

/// The strip in the dock (`DockView`) while a book is being read aloud and its reader is not on screen — the
/// text-to-speech twin of `MiniPlayer`, in the same place. Tapping the title opens the book at the place the voice
/// has reached; pressing and holding it offers the sleep timer and Stop (the reader's own bar has both too).
struct NarrationMiniPlayer: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var readAloud: ReadAloud
    let cover: UIImage?
    let onOpen: () -> Void

    /// The chapter being read, else the author.
    private var subtitle: String? {
        NowPlayingBar.subtitle(chapter: model.chapterTitle, author: model.book.author)
    }

    /// Below this width — the folded dock, beside the tab you are on — a title and three controls don't fit: the skip
    /// buttons and the subtitle step aside, play/pause stays.
    private static let compactBelow: CGFloat = 340

    /// How far through the book the voice is: its own sentence's place, which moves as it reads — the saved
    /// `book.progression` is written every 20 s while narration runs and lags behind it.
    private var fraction: Double {
        NarrationProgress.fraction(readAloud.progression ?? model.book.progression)
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                row(compact: proxy.size.width < Self.compactBelow)
            }
            .frame(height: 44)
            // how far through the book the voice has read, as a ribbon under the row
            PTRibbon(fraction: fraction)
                .padding(.horizontal, 16)
        }
        // the dock's glass takes a breath of the book's colour
        .preference(key: DockTintKey.self, value: cover.flatMap { SpineTone.prominent(of: $0) })
    }

    private func row(compact: Bool) -> some View {
        HStack(spacing: 4) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Group {
                        if let cover {
                            Image(uiImage: cover).resizable().scaledToFill()
                        } else {
                            Image(systemName: "book.closed.fill")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color.ptAccent.opacity(0.25))
                        }
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.book.title)
                            .font(.ptSerif(.subheadline))
                            .lineLimit(1)
                        if !compact {
                            HStack(spacing: 4) {
                                Image(systemName: "speaker.wave.2.fill")
                                    .imageScale(.small)
                                    .accessibilityHidden(true)
                                Text(subtitle ?? "Reading aloud")
                                    .lineLimit(1)
                            }
                            .font(.caption2.weight(.medium))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reading aloud: \(model.book.title)")
            .accessibilityValue(NarrationProgress.line(progression: readAloud.progression ?? model.book.progression,
                                                        secondsLeft: readAloud.estimatedRemaining))
            .accessibilityHint("Opens the book")
            .contextMenu { menu }
            .accessibilityAction(named: "Stop reading aloud") { model.stopReadAloud() }

            if !compact {
                control("backward.fill", label: "Previous sentence") { readAloud.previous() }
            }

            control(readAloud.isPlaying ? "pause.fill" : "play.fill", label: readAloud.isPlaying ? "Pause" : "Play") {
                readAloud.playPause()
            }

            if !compact {
                control("forward.fill", label: "Next sentence") { readAloud.next() }
            }
        }
        .padding(.horizontal, 16)
    }

    private func control(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .ptSymbolSwap(on: symbol)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var menu: some View {
        if let left = readAloud.estimatedRemaining {
            Text("\(ReadingPace.label(minutesLeft: left / 60)) in the book")
        }
        Menu("Sleep timer", systemImage: "moon") {
            Button("Off") { readAloud.setSleepTimer(minutes: nil) }
            ForEach([15, 30, 45, 60], id: \.self) { minutes in
                Button("In \(minutes) minutes") { readAloud.setSleepTimer(minutes: minutes) }
            }
            Button("At the end of the chapter") { readAloud.setSleepTimer(atChapterEnd: true) }
        }
        Button("Stop reading aloud", systemImage: "xmark", role: .destructive) { model.stopReadAloud() }
    }
}
