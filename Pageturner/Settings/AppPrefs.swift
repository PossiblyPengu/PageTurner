import Foundation

/// The switches the settings form offers, read where they act rather than where
/// they are shown. Every key has its default here, so a fresh install and an
/// upgrade behave the same until the switch is touched. Foundation only, so the
/// Linux checks can exercise them.
enum AppPrefs {
    private static var defaults: UserDefaults { .standard }

    /// App-wide appearance: "system", "light" or "dark".
    static var appearance: String { defaults.string(forKey: "app-appearance") ?? "system" }

    /// The audiobook skip buttons and the lock screen's, in seconds.
    static var skipBack: Double { positive("audio-skip-back", fallback: 15) }
    static var skipForward: Double { positive("audio-skip-fwd", fallback: 30) }

    /// Whether presence beats name the screen ("bookmaster", "reader"…). Off
    /// still says online, just not where.
    static var sharePlace: Bool { enabled("bm-share-place") }

    /// Whether opening a book may ask to jump to BookMaster's place. Off never
    /// asks and never jumps — this device keeps its own place.
    static var resumeAsk: Bool { enabled("bm-resume-ask") }

    /// Whether BookMaster gets this device's cover art with the books.
    static var sendCovers: Bool { enabled("bm-covers") }

    /// The waiting-suggestions count on the BookMaster tab.
    static var showBadge: Bool { enabled("bm-badge") }

    /// Whether this phone keeps its own reading time (the Stats page, "time
    /// left" estimates). BookMaster's own numbers are unaffected.
    static var statsTracking: Bool { enabled("stats-tracking") }

    /// Minutes of reading or listening a day the Reading tab's ring counts towards.
    static var dailyGoalMinutes: Int {
        get { defaults.object(forKey: "daily-goal-min") as? Int ?? 20 }
        set { defaults.set(newValue, forKey: "daily-goal-min") }
    }

    /// Minutes of reading a week it counts towards — 0 for no weekly goal.
    static var weeklyGoalMinutes: Int {
        get { defaults.object(forKey: "weekly-goal-min") as? Int ?? 0 }
        set { defaults.set(newValue, forKey: "weekly-goal-min") }
    }

    /// The year's goal: what it is counted in ("books" or "hours"), and how many — 0 for none, which is how it starts.
    static var annualGoalKind: String {
        get { defaults.string(forKey: "annual-goal-kind") ?? "books" }
        set { defaults.set(newValue, forKey: "annual-goal-kind") }
    }

    static var annualGoalAmount: Int {
        get { defaults.object(forKey: "annual-goal-amount") as? Int ?? 0 }
        set { defaults.set(newValue, forKey: "annual-goal-amount") }
    }

    /// Whether a notification that arrives while Pageturner is open is told as a banner (default on).
    static var bannersOn: Bool { enabled("bm-banners") }

    /// Whether Pageturner keeps itself awake in the background, so it can tell the reader at once
    /// (`BackgroundKeepAlive`). Off unless the reader asks: it costs battery.
    static var stayConnected: Bool {
        get { defaults.bool(forKey: "bm-stay-connected") }
        set { defaults.set(newValue, forKey: "bm-stay-connected") }
    }

    /// Whether Pageturner reminds the reader to read each evening — the app's own local notification, not
    /// BookMaster's, made ahead by `Reminders`. Off until it is asked for in Settings → Notifications; its switch is
    /// also `noticeOn(.read)`, so the one key is read both ways.
    static var readReminder: Bool {
        get { defaults.bool(forKey: "read-remind") }
        set { defaults.set(newValue, forKey: "read-remind") }
    }

    /// The hour of the reminder, in minutes after midnight (8:00 pm to start). The default when the stored hour is
    /// not one — a hand-edited default, or a value written before the key was minutes.
    static var readReminderMinutes: Int {
        get {
            guard let stored = defaults.object(forKey: "read-remind-at") as? Int,
                  (0 ..< 24 * 60).contains(stored) else { return ReadingReminder.defaultMinutes }
            return stored
        }
        set { defaults.set(min(24 * 60 - 1, max(0, newValue)), forKey: "read-remind-at") }
    }

    /// Whether the app's own notifications are wanted, one switch each (`NoticeKind.listed`, Settings → Notifications).
    /// The two switches that were here before they were one list keep their own keys, so an install that had asked
    /// for the evening reminder keeps it. The reminder starts off — it comes every night whether anything happened or
    /// not, so the reader asks for it — and everything else starts on: they only come when something really happened.
    /// A BookMaster suggestion, the test and a reading timer are not the reader's to turn off, so they always answer
    /// true.
    static func noticeOn(_ kind: NoticeKind) -> Bool {
        switch kind {
        case .together, .pushTest, .timer:
            return true
        default:
            // the switches in the page are kept under exactly these keys, and start where their `@AppStorage` does
            // (`noticeDefault`), so the two cannot disagree about one — the reminder read as on here while its switch
            // showed off lined up a week of nights nobody had asked for
            return defaults.object(forKey: noticeKey(kind)) as? Bool ?? noticeDefault(kind)
        }
    }

    /// Where a listed kind's switch starts before the reader has touched it: the reminder off, the rest on. The
    /// switches in Settings → Notifications start at the same values.
    static func noticeDefault(_ kind: NoticeKind) -> Bool {
        kind != .read
    }

    /// The key its switch keeps it under — a listed kind's only.
    static func noticeKey(_ kind: NoticeKind) -> String {
        switch kind {
        case .read: return "read-remind"
        case .plan: return "notify-plan"
        case .download: return "notify-download"
        case .downloadFailed: return "notify-download-failed"
        case .goal: return "notify-goal"
        case .together, .pushTest, .timer: return ""
        }
    }

    /// When the library was last backed up (seconds since 1970), 0 for never.
    static var lastBackupAt: Double {
        get { defaults.double(forKey: "backup-last") }
        set { defaults.set(newValue, forKey: "backup-last") }
    }

    /// Until when the "back up your library" reminder is quiet.
    static var backupSnoozeUntil: Double {
        get { defaults.double(forKey: "backup-snooze") }
        set { defaults.set(newValue, forKey: "backup-snooze") }
    }

    /// Whether to remind about a backup: a library of some size that has never been saved, or has grown
    /// since — at most once a week once dismissed.
    static func backupDue(books: [Date], now: Date = Date()) -> Bool {
        guard books.count >= 3, now.timeIntervalSince1970 >= backupSnoozeUntil else { return false }
        let last = lastBackupAt
        if last == 0 { return true }
        let added = books.filter { $0.timeIntervalSince1970 > last }.count
        return added >= 3 || (added >= 1 && now.timeIntervalSince1970 - last > 30 * 86_400)
    }

    /// Audiobook sound: even out loud and quiet speech, and speed through gaps.
    static var audioVoiceBoost: Bool { defaults.object(forKey: "audio-voice-boost") as? Bool ?? false }
    static var audioTrimSilence: Bool { defaults.object(forKey: "audio-trim-silence") as? Bool ?? false }

    /// Whether a new highlight is also sent to BookMaster as a quote. Off until asked for: quotes are shared.
    static var quotesAutoSend: Bool { defaults.object(forKey: "bm-quotes-auto") as? Bool ?? false }

    /// Whether read-aloud passes over a line that is only a page number.
    static var speechSkipsPageNumbers: Bool { enabled("speech-skip-page-numbers") }

    /// Whether finishing a book frees its files without asking: a Drive copy goes back to
    /// the Drive, any other finished book leaves the library. Off until asked for.
    static var autoClearFinished: Bool { defaults.object(forKey: "auto-clear-finished") as? Bool ?? false }

    private static func enabled(_ key: String) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    private static func positive(_ key: String, fallback: Double) -> Double {
        let v = defaults.double(forKey: key)
        return v > 0 ? v : fallback
    }
}
