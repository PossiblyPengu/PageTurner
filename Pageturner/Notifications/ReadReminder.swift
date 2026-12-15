import Observation
import UserNotifications

/// The reminder to read: a *local* notification at the hour the reader picked, about the book they are in — “Dune”
/// is waiting — or about their shelf when they are in none. Never on a day a sitting has already been logged, and
/// never while a book is open in front. Which nights come next is `ReadingReminder`'s (`Library/ReadingReminder.swift`,
/// pure and Linux-checked); this only puts them in iOS's hands: the next seven, one at a time, taken back and made
/// again whenever the app is opened and a sitting ends, so a day read since its night was made has none.
@Observable
@MainActor
final class ReadReminder {
    static let shared = ReadReminder()

    /// The nights kept scheduled: a week, enough that a couple of days read still leave the rest covered.
    static let ahead = 7

    /// A book is open in front — the reader, or the audiobook's player. A reminder never comes over one: the one that
    /// arrives then is dropped (`NotificationDelegate`), and with the app behind another it cannot be asked.
    private(set) var bookIsOpen = false

    /// The library the reminder names its book from. Attached once at launch, so a sitting can make the nights again
    /// without the store being passed around (`ReadingLog.record`); it is the app's own store, alive for as long.
    private var library: LibraryStore?

    private init() {}

    func attach(_ library: LibraryStore) { self.library = library }

    func noteBookOpen(_ open: Bool) { bookIsOpen = open }

    /// The book a reminder says is waiting: the one the reader is in (`LibraryStore.continueBook`).
    private var waiting: Book? { library?.continueBook }

    // MARK: Switching on

    /// The Settings switch. Switching on asks iOS for permission the first time — the switch springs back, with the
    /// page saying where notifications are turned off, when it is refused — and makes the nights; switching off takes
    /// them back at once.
    func setEnabled(_ on: Bool) async {
        let center = UNUserNotificationCenter.current()
        guard on else {
            AppPrefs.readReminder = false
            await cancelScheduled()
            Log.event("reminder", "off: the nights ahead are taken back")
            return
        }
        let status = await center.notificationSettings().authorizationStatus
        var granted = status == .authorized || status == .provisional
        if !granted, status == .notDetermined {
            granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
        await Notifier.shared.refreshAuthorization()
        guard granted else {
            // refused: the switch springs back, and the Notifications page says where the permission is turned off
            // rather than leaving it on with nothing behind it
            AppPrefs.readReminder = false
            Notifier.shared.wasRefused = true
            Log.event("reminder", "not scheduled: iOS would not take notifications")
            return
        }
        AppPrefs.readReminder = true
        await refresh()
    }

    /// The log changed — a sitting was recorded (`ReadingLog.record`), taken back, or put back by Undo: a day that is
    /// read has no reminder and one that is not has one again, so the nights are made again from what is left.
    func readingsChanged() {
        guard AppPrefs.readReminder else { return }
        Task { await refresh() }
    }

    // MARK: The nights

    /// Take back the nights this app made and make the next ones: at the hour the reader picked, from the sittings,
    /// about the book they are in. Called at launch and on coming to the front (a permission changed in iOS Settings,
    /// a book finished meanwhile), when the switch or the hour changes, and when a sitting ends.
    func refresh() async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard AppPrefs.readReminder, status == .authorized || status == .provisional else {
            await cancelScheduled()
            return
        }
        await cancelScheduled()
        let now = Date()
        let minutes = AppPrefs.readReminderMinutes
        let nights = ReadingReminder.nights(
            from: now, minutes: minutes, count: Self.ahead, sessions: ReadingLog.shared.sessions)
        guard !nights.isEmpty else {
            Log.event("reminder", "nothing scheduled: every night ahead has been read")
            return
        }
        let book = waiting
        for night in nights {
            let content = UNMutableNotificationContent()
            content.title = "Time to Read"
            content.body = book.map { "“\($0.title)” is waiting" } ?? "Your shelf is waiting"
            content.sound = .default
            content.threadIdentifier = "read-remind"
            var info = ["reminder": "read"]
            if let book { info["book"] = book.id.uuidString }
            content.userInfo = info
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: night),
                repeats: false)
            do {
                try await center.add(UNNotificationRequest(
                    identifier: ReadingReminder.identifier(for: night), content: content, trigger: trigger))
            } catch {
                Log.error("reminder", "could not schedule \(ReadingReminder.identifier(for: night)): "
                    + "\(error.localizedDescription)")
            }
        }
        Log.event("reminder", "\(nights.count) nights from \(String(format: "%02d:%02d", minutes / 60, minutes % 60))"
            + (book.map { ", “\($0.title)” is waiting" } ?? ", the shelf is waiting"))
    }

    /// Take back the nights this app made — never another notification's (a BookMaster notice is posted at once, and a
    /// download's is its own).
    private func cancelScheduled() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let mine = pending.map(\.identifier).filter { $0.hasPrefix(ReadingReminder.prefix) }
        guard !mine.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: mine)
    }
}
