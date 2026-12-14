import Foundation

/// The reminder to read: which nights come next, and whether a day has been read already. Pure, so the checks can
/// work them out — a `Calendar` and "now" come in — and `ReadReminder` (`Notifications/ReadReminder.swift`) puts what
/// it says into iOS's hands. A day read is the minute a streak counts (`ReadingStats.streakMinutes`), so a reminder
/// never comes about a day that kept the streak going.
enum ReadingReminder {
    /// 8:00 pm, in minutes after midnight: the hour the reminder starts at, and the one it goes back to when the
    /// stored hour is not one.
    static let defaultMinutes = 20 * 60

    /// The days looked at ahead: seven nights wanted, so a couple of days read still leave the week covered.
    static let searchDays = 14

    /// What a night's notification is called in iOS's list — its day and hour, so a night made twice is one
    /// notification, and the ones this app made are the ones taken back (never a BookMaster notice, nor a download's).
    static let prefix = "read-remind-"

    /// The identifier of the night on `date`: its day and hour, in the order iOS lists them.
    static func identifier(for night: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: night)
        return prefix + String(format: "%04d-%02d-%02d-%02d%02d",
                               parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The hour on a day — `minutes` after midnight. Nil when that is not an hour at all (a hand-edited default, a
    /// setting written before the key was minutes). An hour a clock going forward skips is the nearest the day has
    /// (`date(bySettingHour:)` looks on).
    static func moment(on day: Date, minutes: Int, calendar: Calendar = .current) -> Date? {
        guard (0 ..< 24 * 60).contains(minutes) else { return nil }
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
    }

    /// Whether a day counts as read: a sitting on it of at least the minutes a streak counts. A tap that left the
    /// reader in the book is not reading, a sitting in the seconds neither, and a number the log cannot read (a
    /// corrupt or hand-edited one) is not time either.
    static func isRead(_ date: Date, sessions: [ReadingSession], calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: date)
        var minutes = 0.0
        for session in sessions {
            guard session.minutes.isFinite, session.minutes > 0,
                  calendar.isDate(session.end, inSameDayAs: day) else { continue }
            minutes += session.minutes
        }
        return minutes >= ReadingStats.streakMinutes
    }

    /// The nights to schedule from `now`: the hour on each of the next days that has not been read and has not
    /// come yet, `count` at most. One at a time, so a day read since its night was made has none, and a night that
    /// has gone is left for tomorrow rather than made again today.
    static func nights(
        from now: Date, minutes: Int, count: Int, sessions: [ReadingSession],
        calendar: Calendar = .current
    ) -> [Date] {
        guard count > 0, (0 ..< 24 * 60).contains(minutes) else { return [] }
        let today = calendar.startOfDay(for: now)
        var nights: [Date] = []
        for ahead in 0 ..< max(searchDays, count) {
            guard let day = calendar.date(byAdding: .day, value: ahead, to: today),
                  let moment = moment(on: day, minutes: minutes, calendar: calendar),
                  moment > now, !isRead(day, sessions: sessions, calendar: calendar)
            else { continue }
            nights.append(moment)
            if nights.count == count { break }
        }
        return nights
    }
}
