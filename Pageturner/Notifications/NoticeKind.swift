import Foundation

/// Every notification Pageturner posts, in one place: what it is called in iOS's list, the thread it is grouped
/// under, the words in bold, whether it may be shown while the app is in front, and where a tap on it leads.
///
/// Pure — no UIKit, no UserNotifications — so the rules can be checked off-device. `NoticePost`
/// (`Notifications/NoticePost.swift`) is the only place one is actually made, and `NotificationDelegate` asks this
/// register what to do with one that arrives. A new notification is a case here, not a prefix somewhere.
enum NoticeKind: String, CaseIterable {
    /// A BookMaster item: a suggestion from the other reader, a chat message, news from Kindred or Quest Log
    /// (`Notifier`). Its identifier is the inbox item's own, so it wears those two names.
    case together
    /// The reminder to read, at the hour the reader picked (`Reminders`).
    case read
    /// A date kept with a book, two days before it (`Reminders`, `PlanNotice`).
    case plan
    /// A book from Google Drive, its last file in (`DriveDownloads`).
    case download
    /// A download that stopped, and why — a queue of forty books is exactly where nobody is watching.
    case downloadFailed
    /// A reading timer, when it runs out — the reader asked for it, so it shows even over a book (`ReaderModel`,
    /// `ReadingTimer`).
    case timer
    /// The day's goal reached, as a sitting takes the day to it (`Reminders`, `GoalNotice`).
    case goal
    /// Settings → Diagnostics' test of a push (`Push.test`): the reader asked to see one.
    case pushTest

    var id: String { rawValue }

    /// What its notifications are called in iOS's list. The first is the one a new one is made with; the rest are
    /// what this kind wears when another app names it — a BookMaster item's id is the inbox item's.
    var prefixes: [String] {
        switch self {
        case .together: return ["nudge:", "notice:"]
        case .read: return ["read-remind-"]
        case .plan: return ["plan-due-"]
        case .download: return ["drive-"]
        case .downloadFailed: return ["download-failed-"]
        case .timer: return ["read-timer-"]
        case .goal: return ["goal-reached-"]
        case .pushTest: return [PushToken.testPrefix]
        }
    }

    /// The prefix a new one is made with.
    var prefix: String { prefixes[0] }

    /// Whether no kind's name is the start of another's — the property that lets an identifier be read by its
    /// prefix alone, whatever order the cases come in. A name added later cannot then quietly shadow an older one:
    /// "download-failed-" would take every failed download for a good one if it were "download-".
    static var namesAreDistinct: Bool {
        let names = allCases.flatMap { kind in kind.prefixes.map { (kind, $0) } }
        for (kind, prefix) in names {
            for (other, another) in names where other != kind && another.hasPrefix(prefix) { return false }
        }
        return true
    }

    /// Which kind a notification in iOS's list is, from its identifier — nil for one this app did not make.
    static func of(identifier: String) -> NoticeKind? {
        allCases.first { kind in kind.prefixes.contains { identifier.hasPrefix($0) } }
    }

    // MARK: Its words

    /// What it says in bold on the lock screen.
    var title: String {
        switch self {
        case .together: return "BookMaster"
        case .read: return "Time to Read"
        case .plan: return "A Plan Is Running Out"
        case .download: return "Downloaded"
        case .downloadFailed: return "Download Stopped"
        case .timer: return "Time’s Up"
        case .goal: return "Goal Reached"
        case .pushTest: return "A Test Push"
        }
    }

    /// The thread its notifications are grouped under on the lock screen and in the tray: one per kind, so a pile
    /// of suggestions is one group and tonight's reminder is not among them.
    var thread: String {
        switch self {
        case .together: return "together"
        case .read: return "read-remind"
        case .plan: return "plan-due"
        case .download, .downloadFailed: return "downloads"
        case .timer: return "read-timer"
        case .goal: return "goal-reached"
        case .pushTest: return "push-test"
        }
    }

    /// The ones Settings → Notifications lists with a switch each — the app's own, in the order it makes them. The
    /// test is a diagnostic, on Settings → Diagnostics' page; a timer is the reader's own while they read; a suggestion
    /// is shown when the app is behind another and has no switch of its own.
    static let listed: [NoticeKind] = [.read, .plan, .download, .downloadFailed, .goal]

    /// What its switch says. Not its bold line: a notification reads "Time to Read", and the switch that turns it
    /// off should say what it does.
    var switchLabel: String {
        switch self {
        case .read: return "Remind me to read"
        case .plan: return "A plan is running out"
        case .download: return "Downloaded books"
        case .downloadFailed: return "Downloads that stop"
        case .goal: return "Daily goal reached"
        case .together, .pushTest, .timer: return title
        }
    }

    // MARK: A tap

    /// The keys its `userInfo` carries — one place, so a tap is read the way the one that posted it wrote it.
    static let bookKey = "book"
    static let itemKey = "id"

    /// What a tap on one carries, read back as this app's keys — the other half of `NoticePost.notification`, written
    /// beside the keys so the two cannot drift apart.
    static func info(_ userInfo: [AnyHashable: Any]) -> [String: String] {
        var strings: [String: String] = [:]
        for (key, value) in userInfo { if let key = key as? String, let value = value as? String { strings[key] = value } }
        return strings
    }

    /// Where a tap on one leads.
    enum Destination: Equatable {
        /// A book: the one it named, opened the way a Spotlight result is.
        case book(UUID)
        /// The inbox item it stands for.
        case item(String)
        /// The Together tab, for a BookMaster one that names nothing.
        case together
        /// The Reading tab: where the day's goal is shown.
        case reading
        /// The library: the app's own that names no book — "Your shelf is waiting".
        case library
    }

    /// Where a tap on one of this kind leads, read from what it carries. Every kind but a BookMaster item names
    /// the book it is about; an item opens itself; a BookMaster one that named nothing — a pile ("3 new things"), a
    /// test — goes to Together. The app's own are not BookMaster's and never lead there, linked or not: one that names
    /// no book (the reminder with nothing in progress) opens the library, and Goal Reached the Reading tab, where the
    /// day's goal is.
    static func destination(_ kind: NoticeKind, info: [String: String]) -> Destination {
        switch kind {
        case .read, .plan, .download, .downloadFailed, .timer:
            return info[bookKey].flatMap(UUID.init(uuidString:)).map(Destination.book) ?? .library
        case .together:
            return info[itemKey].map(Destination.item) ?? .together
        case .goal:
            return .reading
        case .pushTest:
            return .together
        }
    }

    // MARK: In front

    /// Whether one may be shown while the app is in front. A suggestion is not: the banner and the Together tab
    /// already say what it would, and the banner is the app's own. A reminder waits for a day not yet read and a
    /// book not open; a plan for a book not open and a plan not gone; a day's goal is said in the app by the
    /// Reading tab's confetti, so it waits for a book that is not open. A download — and the test the reader asked
    /// for, and their reading timer — is shown either way: the shelf only says it quietly.
    static func showsInFront(_ kind: NoticeKind, bookOpen: Bool, dayRead: Bool, planLive: Bool) -> Bool {
        switch kind {
        case .together: return false
        case .read: return !bookOpen && !dayRead
        case .plan: return !bookOpen && planLive
        case .goal: return !bookOpen
        case .download, .downloadFailed, .pushTest, .timer: return true
        }
    }
}
