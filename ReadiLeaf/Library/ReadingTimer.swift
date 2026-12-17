import Foundation

/// A reading timer: a deadline the reader sets from the reader's menu, and the notification that says when it is up.
/// Pure, so the checks can work them out — "now" comes in — and `ReaderModel` puts what it says into iOS's hands
/// through `NoticePost` (`NoticeKind.timer`), the one place a notification is made.
///
/// A timer belongs to the reader that set it: leaving the reader takes it back, and one that ran out while the app was
/// away is not made again on the way back — the moment left is nil once it has passed.
enum ReadingTimer {
    /// What the reader's menu offers: 15, 30 or 45 minutes, or an hour.
    static let choices = [15, 30, 45, 60]

    /// What a timer's notification is called in iOS's list — the book's, so a second timer for one book replaces the
    /// first, and every book's are told apart. The ones this app made are the ones taken back.
    static let prefix = "read-timer-"

    /// A timer the reader has running: when they set it, and when it runs out. Its chip counts down to `endsAt`.
    struct State: Equatable {
        var startedAt: Date
        var endsAt: Date
    }

    static func identifier(for book: UUID) -> String { prefix + book.uuidString }

    /// The moment a timer for `minutes`, set at `now`, runs out — nil when that is no timer at all (no length, or a
    /// length before nothing).
    static func moment(minutes: Int, from now: Date) -> Date? {
        guard minutes > 0 else { return nil }
        return now.addingTimeInterval(Double(minutes) * 60)
    }

    /// A timer for `minutes`, set at `now` — nil when that is no timer at all.
    static func state(minutes: Int, from now: Date) -> State? {
        guard let ends = moment(minutes: minutes, from: now) else { return nil }
        return State(startedAt: now, endsAt: ends)
    }

    /// The moment left to line up for a timer that ends at `ends` — nil once it has run out, so a timer that ran out
    /// while the app was away is not made again on the way back.
    static func moment(until ends: Date, from now: Date) -> Date? {
        ends > now ? ends : nil
    }

    /// Whether a timer still runs at `now` — false once it has run out.
    static func isLive(_ state: State, now: Date) -> Bool {
        moment(until: state.endsAt, from: now) != nil
    }

    /// What the menu calls its length: "15 minutes", "1 hour".
    static func label(minutes: Int) -> String {
        minutes == 60 ? "1 hour" : "\(minutes) minutes"
    }

    /// What its notification says: the book's name and the minutes read — “Dune” · 30 minutes read.
    static func body(title: String, minutes: Int) -> String {
        "“\(title)” · \(minutes) \(minutes == 1 ? "minute" : "minutes") read"
    }
}
