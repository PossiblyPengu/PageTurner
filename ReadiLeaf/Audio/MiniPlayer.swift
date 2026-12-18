import SwiftUI

/// The strip in the dock, above the tabs (`DockView`), while an audiobook is loaded: one surface with the tab bar.
struct MiniPlayer: View {
    @ObservedObject var player: AudioPlayer
    @EnvironmentObject private var library: LibraryStore
    @State private var queue = AudioQueue.shared
    let onOpen: () -> Void
    // the same keys NowPlayingView and PlaybackSection bind — so a changed
    // interval retitles these icons even while playback (and its ticks) pause
    @AppStorage("audio-skip-back") private var skipBack = 15.0
    @AppStorage("audio-skip-fwd") private var skipFwd = 30.0
    /// Taps on each skip, so its arrow answers each one with a bounce.
    @State private var backs = 0
    @State private var forwards = 0

    /// The chapter being played, when the book has chapters; otherwise the author. The same line the narration
    /// strip uses (`NowPlayingBar.subtitle`), so a one-chapter audiobook says its chapter where it names one, and the
    /// author is trimmed here rather than shown as spaces.
    private var subtitle: String? {
        NowPlayingBar.subtitle(chapter: player.currentChapter?.title, author: player.bookAuthor)
    }

    /// The sleep timer running, in the player's own words: "12m" for the minutes left, or "chapter" when it ends
    /// with the chapter — the same the player's moon chip says.
    private var sleep: String? {
        if player.sleepsAtChapterEnd { return "chapter" }
        guard let left = player.sleepRemaining else { return nil }
        return "\(Int(left / 60) + 1)m"
    }

    /// Below this width — the folded dock, beside the tab you are on — four controls and a title don't fit: the skip
    /// buttons and the subtitle step aside, play/pause stays.
    private static let compactBelow: CGFloat = 340

    /// What is next in line, said under the book when the queue has one: the next title, or how many are waiting.
    private var queueLine: String? {
        let titles = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0.title) })
        return queue.summary(titles: titles)
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                row(compact: proxy.size.width < Self.compactBelow)
            }
            .frame(height: 44)
            // the place, as a ribbon laid under the row — the same fraction the player scrubs
            PTRibbon(fraction: player.duration > 0 ? player.position / player.duration : 0)
                .padding(.horizontal, 16)
        }
        // the dock's glass takes a breath of the book's colour
        .preference(key: DockTintKey.self, value: player.coverImage.flatMap { SpineTone.prominent(of: $0) })
    }

    private func row(compact: Bool) -> some View {
        HStack(spacing: 4) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Group {
                        if let cover = player.coverImage {
                            Image(uiImage: cover).resizable().scaledToFill()
                        } else {
                            Image(systemName: "headphones")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color.ptAccent.opacity(0.25))
                        }
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    // playing, the little jacket stands a touch taller; paused, it settles
                    .scaleEffect(player.isPlaying ? 1 : 0.9)
                    .ptAnimation(.spring(duration: 0.45, bounce: 0.35), value: player.isPlaying)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(player.bookTitle)
                            .font(.ptSerif(.subheadline))
                            .lineLimit(1)
                        if !compact, let line = queueLine ?? subtitle {
                            Text(line)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)

                    // the sleep timer, while it runs: the player's moon, seen from everywhere else in the app
                    if !compact, let sleep {
                        HStack(spacing: 3) {
                            Image(systemName: "moon.fill").font(.system(size: 9, weight: .semibold))
                            Text(sleep).font(.caption2.monospacedDigit())
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(sleep.map { "Now playing: \(player.bookTitle), sleep timer \($0) left" }
                                ?? "Now playing: \(player.bookTitle)")
            .accessibilityHint("Opens the player")

            if !compact {
                Button {
                    backs += 1
                    player.skip(by: -skipBack)
                } label: {
                    Image(systemName: "gobackward.\(Int(skipBack))")
                        .font(.title3)
                        .ptSymbolBounce(on: backs)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip back \(Int(skipBack)) seconds")
            }

            Button { player.togglePlay() } label: {
                Group {
                    if player.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .ptSymbolSwap(on: player.isPlaying)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(player.isLoading)
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            if !compact {
                Button {
                    forwards += 1
                    player.skip(by: skipFwd)
                } label: {
                    Image(systemName: "goforward.\(Int(skipFwd))")
                        .font(.title3)
                        .ptSymbolBounce(on: forwards)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip forward \(Int(skipFwd)) seconds")
            }
        }
        .padding(.horizontal, 16)
    }
}
