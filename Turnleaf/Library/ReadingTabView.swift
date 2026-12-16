import SwiftUI

/// The Reading tab is the reading itself: the open book, or the player for
/// the audiobook on the go — not a card that opens a second screen. Leaving
/// either goes back to the tab it was opened from (`AppRouter.leaveReading`).
/// Only when nothing is open does it show the "what you are in" list.
struct ReadingTabView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    private let playback = PlaybackCoordinator.shared

    var body: some View {
        ZStack {
            if let book = router.reading {
                ReaderView(book: book, library: library) { router.leaveReading(library: library) }
                    // a different book needs a new reader, not a reused one
                    .id(book.id)
                    // the reader is shown and taken away at once: its pages are laid out for the screen it opens on
                    .transition(.identity)
            } else if let player = playback.player {
                NowPlayingView(player: player, onStop: { playback.stop() }) { router.leaveReading(library: library) }
                    // the player rises from the bottom as an audiobook starts, and sinks back when it is stopped
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                ReadingNowView(onBrowse: { router.tab = .library })
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .ptAnimation(.spring(duration: 0.55, bounce: 0.15), value: playback.player.map { ObjectIdentifier($0) })
    }
}
