import Foundation

/// A one-shot "start here" for an audiobook about to open: the place its ebook was left at (`Companion`), found in
/// the audiobook once its chapters are known (`AudioPlayer.open`, or `go(to:)` when it is open already), or a
/// bookmark's moment — seconds into the book — played from there (`AudioPlayer.open`, or `play(from:)` when it is
/// open already).
enum AudioStartAt {
    private static var pending: [UUID: Companion.Place] = [:]
    /// Moments waiting: seconds into the book, played from there when the player opens.
    private static var moments: [UUID: TimeInterval] = [:]

    static func request(_ place: Companion.Place, for book: UUID) {
        pending[book] = place
        moments[book] = nil
    }

    static func request(moment: TimeInterval, for book: UUID) {
        moments[book] = moment
        pending[book] = nil
    }

    static func take(for book: UUID) -> Companion.Place? { pending.removeValue(forKey: book) }
    static func takeMoment(for book: UUID) -> TimeInterval? { moments.removeValue(forKey: book) }
    /// A place is waiting: the audiobook is being opened at it, so BookMaster's place is not offered over it.
    static func isPending(for book: UUID) -> Bool { pending[book] != nil || moments[book] != nil }
}
