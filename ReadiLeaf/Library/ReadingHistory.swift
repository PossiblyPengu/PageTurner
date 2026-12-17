import Foundation

/// One book's sittings on this phone, for Book Info's **Your history**: newest first, each with the day it was read, how
/// long it lasted, whether it was a listen, and where in the book it stopped — with the first and last time the book was
/// read. Pure, like `ReadingStats`: the sittings come in, nothing else does, and nothing here leaves the phone.
struct ReadingHistory: Equatable {
    struct Sitting: Equatable, Identifiable {
        var id: UUID
        /// When it ended.
        var date: Date
        var minutes: Double
        var audio: Bool
        /// 0…1 through the book when it ended.
        var stopped: Double

        /// "62% in" — where the sitting left the book; empty when it did not say.
        var stoppedText: String {
            guard stopped.isFinite, stopped > 0 else { return "" }
            let percent = Int((min(stopped, 1) * 100).rounded())
            return "\(percent)% in"
        }
    }

    /// Newest first.
    var sittings: [Sitting] = []
    var minutesTotal = 0.0
    var listenMinutes = 0.0
    /// The days it was read on, each counted once.
    var days = 0

    /// The first time the book was read here, and the last — the ends of the list above.
    var first: Date? { sittings.last?.date }
    var last: Date? { sittings.first?.date }
    var isEmpty: Bool { sittings.isEmpty }

    /// A book's sittings, newest first. A sitting with no minutes is not reading and is left out, and one whose numbers
    /// cannot be read (a backup from elsewhere) keeps its place while its stopped-at goes unsaid.
    static func of(
        _ sessions: [ReadingSession], bookID: UUID, calendar: Calendar = .current
    ) -> ReadingHistory {
        var history = ReadingHistory()
        let mine = sessions.filter { $0.bookID == bookID && $0.minutes.isFinite && $0.minutes > 0 }
        history.sittings = mine
            .sorted { $0.end != $1.end ? $0.end > $1.end : $0.id.uuidString < $1.id.uuidString }
            .map {
                Sitting(id: $0.id, date: $0.end, minutes: $0.minutes, audio: $0.audio,
                        stopped: $0.progressEnd.isFinite ? min(max($0.progressEnd, 0), 1) : 0)
            }
        history.minutesTotal = mine.reduce(0) { $0 + $1.minutes }
        history.listenMinutes = mine.reduce(0) { $0 + ($1.audio ? $1.minutes : 0) }
        history.days = Set(mine.map { calendar.startOfDay(for: $0.end) }).count
        return history
    }
}
