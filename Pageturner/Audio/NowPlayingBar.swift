import Foundation

/// Which strip is docked above the tab bar. There is one slot and two things that can fill it: the audiobook
/// in the player, and a book being read aloud — held after its reader was left, or read aloud in the reader on
/// screen. Starting either pauses the other (`AudioFocus`), so when both are loaded the strip follows whichever last
/// took the stage — the one that holds the lock-screen buttons — rather than the one that happens to be playing this
/// instant. Whichever has its own controls on screen — the audiobook's full player, the narration's reader — docks
/// no strip for itself.
enum NowPlayingBar: Equatable {
    case audiobook
    case narration

    /// `audiobook`: a player is loaded. `narration`: a book is being read aloud (held, or in the reader on screen).
    /// `holder`: `AudioFocus`'s id of the one that took the stage last. `narrationOnScreen`: the narration's reader
    /// is in front, with its own bar for it; `playerOnScreen`: the audiobook's full player fills the Reading tab.
    static func choose(
        audiobook: Bool, narration: Bool, holder: String?,
        narrationOnScreen: Bool = false, playerOnScreen: Bool = false
    ) -> NowPlayingBar? {
        let bar: NowPlayingBar?
        switch (audiobook, narration) {
        case (false, false): bar = nil
        case (true, false): bar = .audiobook
        case (false, true): bar = .narration
        case (true, true): bar = holder == "readaloud" ? .narration : .audiobook
        }
        switch bar {
        case .audiobook: return playerOnScreen ? nil : .audiobook
        // the narration's own reader is its controls: no second set of them docked under it
        case .narration: return narrationOnScreen ? nil : .narration
        case nil: return nil
        }
    }

    /// The line under a book's title: the chapter, else the author, else nothing.
    static func subtitle(chapter: String?, author: String) -> String? {
        let chapter = chapter?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !chapter.isEmpty { return chapter }
        let author = author.trimmingCharacters(in: .whitespacesAndNewlines)
        return author.isEmpty ? nil : author
    }
}
