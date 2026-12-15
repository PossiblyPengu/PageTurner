import Foundation
import Observation
import UserNotifications

/// Everything Pageturner lines up ahead of time, in iOS's hands: the reminder to read (`ReadingReminder`) and the
/// mornings a plan is running out (`PlanNotice`). One refresh for both, so they cannot be made from different
/// ideas of the library — a book finished, a date cleared, a switch turned off.
///
/// Made again at launch and on coming to the front, when a switch or the hour changes, when a sitting ends, and when
/// a plan is set or cleared. Each kind is taken back before it is made, so a day read since its night was made has
/// none and a plan cleared has no morning.
@Observable
@MainActor
final class Reminders {
    static let shared = Reminders()

    /// The nights kept scheduled: a week, enough that a couple of days read still leave the rest covered.
    static let ahead = 7

    /// A book is open in front — the reader, or the audiobook's player. A reminder never comes over one: the one that
    /// arrives then is dropped (`NoticeKind.showsInFront`), and with the app behind another it cannot be asked.
    private(set) var bookIsOpen = false

    /// The library these name their book from. Attached once at launch, so a sitting can make them again without the
    /// store being passed around (`ReadingLog.record`); it is the app's own store, alive for as long.
    private var library: LibraryStore?

    private init() {
        // a sitting recorded, taken back, put back, or the log cleared (the log), and a book marked finished (the
        // library): a day read has no reminder, and a plan is said from where the book has got to, or not at all once
        // it is finished. Posted rather than called, so no UIKit file is reached from the pure ones the Linux checks
        // compile. Both come through `refresh`, so a sitting that lands with a plan set a moment before it cannot be missed.
        let center = NotificationCenter.default
        for name in [ReadingLog.changed, LibraryStore.plansChanged] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in await Reminders.shared.refresh() }
            }
        }
    }

    func attach(_ library: LibraryStore) { self.library = library }

    func noteBookOpen(_ open: Bool) { bookIsOpen = open }

    /// The book a reminder says is waiting: the one the reader is in (`LibraryStore.continueBook`).
    private var waiting: Book? { library?.continueBook }

    // MARK: Making them

    /// Make them all again from the library and the log. Safe to call often: what each kind had is taken back first.
    func refresh() async {
        await refreshNights()
        await refreshPlans()
    }

    /// The app went behind another: none of them can be posted by it while iOS may never wake it, so what is lined up
    /// is taken back rather than left on the lock screen to say something no longer true — a plan's morning while the
    /// book is a dozen pages further on. `refresh` makes them again the moment it is in front.
    func appLeft() async {
        await NoticePost.cancel(.read)
        await NoticePost.cancel(.plan)
    }

    // MARK: The reminder to read

    /// The next nights, one at a time, at the hour the reader picked and about the book they are in.
    private func refreshNights() async {
        guard AppPrefs.noticeOn(.read) else {
            await NoticePost.cancel(.read)
            return
        }
        await NoticePost.cancel(.read)
        guard await NoticePost.allowed() else {
            Log.event("reminder", "no nights: iOS would not take notifications")
            return
        }
        let minutes = AppPrefs.readReminderMinutes
        let nights = ReadingReminder.nights(
            from: Date(), minutes: minutes, count: Self.ahead, sessions: ReadingLog.shared.sessions)
        guard !nights.isEmpty else {
            Log.event("reminder", "nothing scheduled: every night ahead has been read")
            return
        }
        let book = waiting
        let what = book.map { "“\($0.title)” is waiting" } ?? "Your shelf is waiting"
        var made = 0
        for night in nights {
            if await NoticePost.schedule(
                .read, identifier: ReadingReminder.identifier(for: night), body: what, at: night,
                book: book?.id) {
                made += 1
            }
        }
        Log.event("reminder", "\(made) nights from \(String(format: "%02d:%02d", minutes / 60, minutes % 60))"
            + (book.map { ", “\($0.title)” is waiting" } ?? ", the shelf is waiting"))
    }

    // MARK: A plan running out

    /// A morning for every plan that should have one, and none for the rest: a date cleared, a finished book, a
    /// plan already in hand and a date that has gone all leave nothing behind.
    private func refreshPlans() async {
        guard let library else { return }
        // what is there now, by name, so only the ones that are no longer wanted are taken back — a plan already
        // lined up is left where it is rather than made again on every look
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let held = Set(pending.map(\.identifier).filter { $0.hasPrefix(PlanNotice.prefix) })
        guard AppPrefs.noticeOn(.plan) else {
            NoticePost.cancel(identifiers: Array(held))
            return
        }
        let wanted = PlanNotice.wanted(library.books, sessions: ReadingLog.shared.sessions,
                                       rate: { AudioPlayer.startingRate(for: $0) })
        let names = Set(wanted.map(\.id))
        NoticePost.cancel(identifiers: held.subtracting(names).sorted())
        guard await NoticePost.allowed() else { return }
        var made = 0
        for plan in wanted where !held.contains(plan.id) {
            if await NoticePost.schedule(.plan, identifier: plan.id, body: plan.body, at: plan.at, book: plan.book) {
                made += 1
            }
        }
        if made > 0 { Log.event("reminder", "\(made) plan \(made == 1 ? "morning" : "mornings") lined up") }
    }
}
