import BackgroundTasks
import Observation
import UIKit
import UserNotifications

/// ReadiLeaf's own notifications: what BookMaster says is waiting — a suggestion from the other reader, a chat
/// message, news from Kindred or Quest Log — told as a banner while the app is open, kept in the inbox
/// (`BMInboxStore`), and posted as a *local* notification when it is not.
///
/// A sideloaded app has no push entitlement, so nothing arrives by itself: the app asks BookMaster every
/// half minute while it is open (and in the background too, when the reader has asked it to stay
/// connected — `BackgroundKeepAlive`), and otherwise whenever iOS wakes it for a background refresh
/// (when, is its call, not ours). Anything it hasn't already mentioned is told.
@Observable
@MainActor
final class Notifier {
    static let shared = Notifier()
    nonisolated static let refreshTaskID = "io.github.possiblypengu.readileaf.refresh"

    /// Suggestions waiting on the reader — the Together tab's badge.
    private(set) var pendingCount = 0
    /// The system's answer to "may I send notifications?" — refreshed on demand.
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    /// Set when a notification is tapped; the shell switches to Together and clears it.
    var openTogether = false
    /// The inbox item a tapped notification stands for; the shell opens it (`AppRouter.open`) and clears this.
    var tappedItemID: String?
    /// The banner on screen, and the ones waiting behind it.
    private(set) var banner: BMInboxItem?
    private var bannerQueue: [BMInboxItem] = []
    /// The notice that says a chat message is waiting, as of the last look at BookMaster.
    private(set) var chatNotice: BMNotice?
    /// The chat notice already opened, so its dot stays out until a newer message.
    private var chatSeenID: String?
    /// A chat message waiting that has not been opened — what the Together tab and the floating button show.
    var chatUnread: BMNotice? { BMChat.unread(chatNotice.map { [$0] } ?? [], seen: chatSeenID) }

    /// The chat was opened, from wherever.
    func noteChatOpened() {
        chatSeenID = chatNotice?.id
        BMInboxStore.shared.markChatRead()
    }

    private let defaults = UserDefaults.standard

    /// Whether the reader wants notifications. Observable, stored in UserDefaults.
    var enabled: Bool {
        get {
            access(keyPath: \.enabled)
            return defaults.bool(forKey: "notify-suggestions")
        }
        set {
            withMutation(keyPath: \.enabled) {
                defaults.set(newValue, forKey: "notify-suggestions")
            }
        }
    }

    /// Switched on but refused (or later turned off) in iOS Settings.
    /// Background App Refresh is how suggestions arrive while the app is closed: with it off they only show on opening.
    var backgroundRefreshOff: Bool { UIApplication.shared.backgroundRefreshStatus != .available }

    var blockedBySystem: Bool { authorization == .denied && (enabled || wasRefused) }
    /// The reader switched it on and iOS said no — `enabled` stays off then, and without this the toggle
    /// would just spring back with no word on why or how to fix it.
    var wasRefused = false

    /// What was already announced, kept per account so another one starts fresh.
    private var seenKey: String? {
        BookMaster.shared.user.map { "notified-ids-\($0.username)" }
    }

    // MARK: Switching on and off

    func refreshAuthorization() async {
        authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if authorization != .denied { wasRefused = false }   // allowed in iOS Settings since: nothing left to explain
    }

    /// The Settings toggle. Switching on asks iOS for permission the first time.
    func setEnabled(_ on: Bool) async {
        // the push token follows the switch (`Push`): asked for when it goes on, forgotten when it goes off
        defer { Push.shared.refresh() }
        guard on else {
            enabled = false
            wasRefused = false
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
            await setBadge(0)
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            return
        }
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshAuthorization()
        enabled = granted
        wasRefused = !granted
        guard granted else { return }
        // what is waiting right now is already known — only new things get announced
        await refresh(notify: false)
        scheduleRefresh()
    }

    // MARK: Looking

    /// Ask BookMaster what is waiting, and tell what is new: as a banner while the app is open, as a
    /// notification when it is not (`notify`: behind the app, where the reader allowed it). Answers how many new
    /// things were told — what Settings → Diagnostics' test of a push says, and 0 when there was nothing to tell.
    @discardableResult
    func refresh(notify: Bool) async -> Int {
        guard BookMaster.shared.isLinked,
              let together = try? await BookMaster.shared.fetchTogether()
        else { return 0 }
        let announce = settle(together)
        await refreshAuthorization()
        guard !announce.isEmpty else {
            // nothing new, but what was known is settled
            commitSeen()
            return 0
        }
        // only an app behind another (or locked) needs a notification: while it is inactive — Control Centre
        // pulled down, the app switcher, a Face ID sheet — the screen is the app's, and iOS would hold back
        // a notification posted then
        if UIApplication.shared.applicationState != .background {
            if AppPrefs.bannersOn { show(announce) }
            commitSeen()
            return announce.count
        } else if notify, enabled {
            // only what the system actually took is marked as told: a post it dropped (permission taken away in
            // iOS Settings, a failed add) leaves the id unseen, so the next look tells it again
            let moment = NoticePost.Moment(bookOpen: Reminders.shared.bookIsOpen,
                                           dayRead: ReadingReminder.isRead(Date(), sessions: ReadingLog.shared.sessions),
                                           planLive: AppPrefs.noticeOn(.plan))
            let undelivered = await post(announce, moment: moment)
            commitSeen(dropping: undelivered)
            return announce.count - undelivered.count
        }
        // behind the app and not allowed to post: leave them unseen, to be told when the app is next opened
        return 0
    }

    // MARK: Banners

    /// Queue banners for what is new — the inbox already holds each, so a banner is just a way of saying so.
    private func show(_ items: [NotificationPlan.Item]) {
        let inbox = BMInboxStore.shared
        // a message arriving while the chat is open is already being read
        let inChat = BookMaster.shared.place == "chat"
        for item in items where !(inChat && item.id.hasPrefix("notice:" + BMChat.noticePrefix)) {
            // a pile at once is one line, which is not in the inbox as such
            let entry = inbox.items.first { $0.id == item.id }
                ?? BMInboxItem(id: item.id, app: "bookmaster", title: item.title, body: item.body, path: nil,
                               at: Date().timeIntervalSince1970, read: false)
            bannerQueue.append(entry)
        }
        if banner == nil { presentNext() }
    }

    private func presentNext() {
        guard !bannerQueue.isEmpty else {
            banner = nil
            return
        }
        let next = bannerQueue.removeFirst()
        banner = next
        UIAccessibility.post(notification: .announcement, argument: "\(next.title). \(next.body)")
    }

    /// The banner has been tapped, swiped away or timed out: the next one, if there is one.
    func dismissBanner() { presentNext() }

    /// The app icon's badge counts what is unread in the inbox.
    func refreshBadge() {
        guard enabled else { return }
        let unread = BMInboxStore.shared.unreadCount
        Task { await setBadge(unread) }
    }

    /// Update the count and the remembered set; return what is new since last time.
    private func settle(_ together: BMTogether) -> [NotificationPlan.Item] {
        pendingCount = together.nudges.count
        chatNotice = BMChat.unreadNotice(together.notices)
        BMInboxStore.shared.absorb(nudges: together.nudges, notices: together.notices)
        guard let key = seenKey else { return [] }
        let known = defaults.stringArray(forKey: key).map { Set($0) }
        let result = NotificationPlan.plan(nudges: together.nudges, notices: together.notices, seen: known)
        // held, not written: what was told is recorded by commitSeen once it really was
        pendingSeen = Array(result.seen)
        refreshBadge()
        return result.items
    }

    /// What the last look found new, waiting to be recorded as announced.
    private var pendingSeen: [String] = []

    /// Record what has been announced. `dropping` is what the system would not take — those stay unseen, so the next
    /// look tells them again instead of losing them for good.
    private func commitSeen(dropping: Set<String> = []) {
        defer { pendingSeen = [] }
        guard let key = seenKey, !pendingSeen.isEmpty else { return }
        defaults.set(pendingSeen.filter { !dropping.contains($0) }, forKey: key)
    }

    /// Post each item now, through the one door (`NoticePost`). Answers the ids the system would not take, so they are
    /// not recorded as told.
    private func post(_ items: [NotificationPlan.Item], moment: NoticePost.Moment) async -> Set<String> {
        guard await NoticePost.allowed() else {
            // the reader took the permission away in iOS Settings: nothing is told, nothing is marked as told
            return Set(items.map(\.id))
        }
        var failed = Set<String>()
        for item in items {
            // no trigger: deliver now, and the id is the inbox item's, so a tap opens it. Its own bold line ("Alex
            // suggested a book", "5 new things on BookMaster", Kindred's or Quest Log's name), not the kind's
            let took = await NoticePost.now(.together, title: item.title, body: item.body, item: item.id, id: item.id,
                                            moment: moment)
            if !took { failed.insert(item.id) }
        }
        return failed
    }

    private func setBadge(_ count: Int) async {
        try? await UNUserNotificationCenter.current().setBadgeCount(count)
    }

    // MARK: Background refresh

    /// Line up the next background check — or drop it when it has no job to do.
    func scheduleRefresh() {
        let scheduler = BGTaskScheduler.shared
        guard enabled, BookMaster.shared.isLinked else {
            scheduler.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? scheduler.submit(request)
    }

    /// What the system's background refresh runs: look, announce, line up the next.
    func backgroundRefresh() async {
        defer { scheduleRefresh() }
        guard enabled, BookMaster.shared.isLinked else { return }
        await refresh(notify: true)
    }

    /// Unlinking: forget the count and the badge.
    func reset() {
        pendingCount = 0
        chatNotice = nil
        chatSeenID = nil
        bannerQueue = []
        banner = nil
        BMInboxStore.shared.reset()
        wasRefused = false
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
        // banners already on the lock screen belong to the account that just went away — but the app's own are not
        // BookMaster's, and the library does not go with the account: only BookMaster's are taken (`NoticeKind`), so a
        // reading timer still running keeps its Time's Up, a book that has come down keeps its notice, and the nights
        // and plans are made again after the sweep, so unlinking does not quietly end the evening reminder
        // (`Reminders`). Every pending and delivered one used to go, the running timer's with them.
        Task {
            let center = UNUserNotificationCenter.current()
            let bookMasters: (String) -> Bool = { id in
                let kind = NoticeKind.of(identifier: id)
                // a delivered one from before the app named them all (a bare inbox id) is BookMaster's too
                return kind == nil || kind == .together || kind == .pushTest
            }
            let pending = await center.pendingNotificationRequests().map(\.identifier).filter(bookMasters)
            let delivered = await center.deliveredNotifications().map(\.request.identifier).filter(bookMasters)
            center.removePendingNotificationRequests(withIdentifiers: pending)
            center.removeDeliveredNotifications(withIdentifiers: delivered)
            await setBadge(0)
            await Reminders.shared.refresh()
        }
    }
}

/// Receives notification taps and decides what to do with one that arrives with the app in front. Every kind this
/// app makes is in `NoticeKind`; the moment decides the rest — a suggestion waits for the app to be behind another,
/// a reminder for a day not yet read and a book not open (`NoticeKind.showsInFront`), and a download says so either
/// way, since the shelf only says it quietly.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    // Both answer iOS through its completion handler, called on the main thread. They were Swift `async` methods: the
    // handler iOS passes was then called from wherever the method ended, off the main thread, and iOS 26's UIKit
    // stops the app for that (Dec 2026: "Call must be made on main thread" — a tapped notification closed the app).

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let kind = NoticeKind.of(identifier: notification.request.identifier)
        Task { @MainActor in
            // a BookMaster item has a banner of its own while the app is open; everything else asks the rules
            guard let kind, kind != .together else { return completionHandler([]) }
            let moment = NoticePost.Moment.now
            let show = NoticeKind.showsInFront(kind, bookOpen: moment.bookOpen, dayRead: moment.dayRead,
                                               planLive: moment.planLive)
            completionHandler(show ? [.banner, .sound] : [])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        let kind = NoticeKind.of(identifier: request.identifier)
        // the keys are read the way `NoticePost` wrote them: one door for both halves
        let info = NoticeKind.info(request.content.userInfo)
        Task { @MainActor in
            switch NoticeKind.destination(kind ?? .together, info: info) {
            case let .book(id):
                // a book opens the way a tapped Spotlight result does
                IntentRouter.shared.request = .open(id)
            case let .item(id):
                Notifier.shared.tappedItemID = id
            case .together:
                Notifier.shared.openTogether = true
            case .reading:
                IntentRouter.shared.request = .show(.reading)
            case .library:
                IntentRouter.shared.request = .show(.library)
            }
            completionHandler()
        }
    }
}
