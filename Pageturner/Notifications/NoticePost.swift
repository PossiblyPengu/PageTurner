import Foundation
import UIKit
import UserNotifications

/// The one place Pageturner makes a notification. `NoticeKind` says what each kind is; this says it to iOS —
/// the bold line, the thread, what a tap carries — and decides the one thing only the moment can: whether it may
/// be shown with the app in front (a reminder waits for a day not yet read and a book not open; a suggestion is
/// never shown there, since the banner already said it).
///
/// A side benefit of one door: the identifiers, the thread and the `userInfo` keys cannot drift apart between the
/// thing that posts a notification and the thing that reads a tap on it.
@MainActor
enum NoticePost {
    /// What may be posted right now, judged from where the app is and what it is doing. A reminder arriving with
    /// the reader open is a reminder the reader does not need. `@MainActor` of its own: a nested type does not
    /// inherit the isolation of the enum around it, so `now` would be read from outside the actor.
    @MainActor
    struct Moment {
        var bookOpen: Bool
        var dayRead: Bool
        var planLive: Bool

        static var now: Moment {
            Moment(bookOpen: Reminders.shared.bookIsOpen,
                   dayRead: ReadingReminder.isRead(Date(), sessions: ReadingLog.shared.sessions),
                   planLive: AppPrefs.noticeOn(.plan))
        }
    }

    /// Whether iOS would show a notification at all (`authorized` or `provisional`).
    static func allowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    /// Ask iOS for permission if it has never been asked. Called by the reader turning one of the app's own
    /// notifications on: asking at launch, for something nobody asked for, is how an app gets its prompt refused for
    /// good. Answers whether it is allowed once the question has been put.
    static func ask() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .notDetermined else { return status == .authorized || status == .provisional }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await Notifier.shared.refreshAuthorization()
        return granted
    }

    /// A notification's content, worded the way its kind is. `title` is the bold line when the thing told has one of
    /// its own — a BookMaster item's "Alex suggested a book", "5 new things on BookMaster" — and the kind's otherwise.
    static func notification(_ kind: NoticeKind, title: String? = nil, body: String, book: UUID? = nil,
                             item: String? = nil, sound: UNNotificationSound? = .default) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title.flatMap { $0.isEmpty ? nil : $0 } ?? kind.title
        content.body = body
        content.sound = sound
        content.threadIdentifier = kind.thread
        var info: [String: String] = [:]
        if let book { info[NoticeKind.bookKey] = book.uuidString }
        if let item { info[NoticeKind.itemKey] = item }
        content.userInfo = info
        return content
    }

    /// Post one now — unless the reader turned this kind off in Settings, or it arrived with the app in front and
    /// this kind keeps quiet there. Answers whether iOS took it, so a caller that keeps a record of what it has told
    /// (the inbox's "already announced" set) can leave an undelivered one for the next look instead of losing it.
    @discardableResult
    static func now(
        _ kind: NoticeKind, title: String? = nil, body: String, book: UUID? = nil, item: String? = nil,
        id: String? = nil, moment: Moment? = nil
    ) async -> Bool {
        // read here rather than as a default argument: a default argument is evaluated outside the actor, where the
        // moment it would ask for cannot be read at all
        let moment = moment ?? Moment.now
        guard AppPrefs.noticeOn(kind), await allowed() else { return false }
        let inFront = UIApplication.shared.applicationState != .background
        // only an app behind another (or locked) needs a notification; with the app in front, iOS would hold this
        // back and the reader would see it twice when they next looked at the lock screen
        if inFront, !NoticeKind.showsInFront(kind, bookOpen: moment.bookOpen, dayRead: moment.dayRead,
                                            planLive: moment.planLive) {
            return false
        }
        let what = notification(kind, title: title, body: body, book: book, item: item)
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: id ?? (kind.prefix + UUID().uuidString), content: what, trigger: nil))
            return true
        } catch {
            Log.error("notifications", "could not post a \(kind.rawValue) notice: \(error.localizedDescription)")
            return false
        }
    }

    /// Line one up for a moment that has not come: a day and an hour, told once (`Reminders` schedules the app's
    /// own, `ReaderModel` its reading timer). Answers whether iOS took it.
    @discardableResult
    static func schedule(
        _ kind: NoticeKind, identifier: String, body: String, at moment: Date,
        book: UUID? = nil, sound: UNNotificationSound = .default
    ) async -> Bool {
        let what = notification(kind, body: body, book: book, sound: sound)
        // the second too: a reading timer set part way through a minute runs out part way through another, and a
        // trigger without it was up to a minute early (a plan's 9:00 and a reminder's 8:00 have none to keep)
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: moment),
            repeats: false)
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: identifier, content: what, trigger: trigger))
            return true
        } catch {
            Log.error("notifications", "could not schedule \(identifier): \(error.localizedDescription)")
            return false
        }
    }

    /// Take these back out of iOS's list, whether they have come or not.
    static func cancel(identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// Take these back only while they have not come yet: a notification iOS has already delivered stays in
    /// Notification Center.
    static func cancelPending(identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    /// Take back what is still pending of a kind — the reminder's nights and each plan's morning still to come — to
    /// line them up again. What iOS has already delivered stays in Notification Center: a reminder that has come is
    /// not swept away because a sitting was recorded after it. Answers what it took, so a caller can say what is left.
    @discardableResult
    static func cancel(_ kind: NoticeKind) async -> [String] {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let mine = pending.map(\.identifier).filter { id in kind.prefixes.contains { id.hasPrefix($0) } }
        cancelPending(identifiers: mine)
        return mine
    }
}
