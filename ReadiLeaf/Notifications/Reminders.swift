import Foundation
import Observation
import UserNotifications

/// Everything ReadiLeaf makes from the library and the log in iOS's hands: the reminder to read (`ReadingReminder`), the
/// mornings a plan is running out (`PlanNotice`) and, as a sitting is recorded, the notice that says the day's goal has
/// been reached (`GoalNotice`, told once a day, not lined up ahead). One refresh for the two that are lined up, so they
/// cannot be made from different ideas of the library — a book finished, a date cleared, a switch turned off.
///
/// Made again at launch and on coming to the front, when a switch or the hour changes, when a sitting ends, and when
/// a plan is set or cleared. Each kind is taken back before it is made, so a day read since its night was made has
/// none and a plan cleared has no morning — and only what is still pending is taken back, so a notification already
/// delivered to Notification Center stays there. Nothing is taken back when the app goes behind another or the phone
/// locks: that is when the reminder is for, and iOS holds the triggers on its own.
@Observable
@MainActor
final class Reminders {
    static let shared = Reminders()

    /// The nights kept scheduled: a week, enough that a couple of days read still leave the rest covered.
    nonisolated static let ahead = 7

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
        // compile. A sitting recorded is the only one that may have just taken the day to its goal (`logChanged`).
        let center = NotificationCenter.default
        center.addObserver(forName: ReadingLog.changed, object: nil, queue: .main) { note in
            let recorded = note.userInfo?[ReadingLog.recordedKey] as? Bool == true
            Task { @MainActor in await Reminders.shared.logChanged(recorded: recorded) }
        }
        center.addObserver(forName: LibraryStore.plansChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in await Reminders.shared.refresh() }
        }
    }

    func attach(_ library: LibraryStore) { self.library = library }

    func noteBookOpen(_ open: Bool) { bookIsOpen = open }

    /// The book a reminder says is waiting: the one the reader is in (`LibraryStore.continueBook`).
    private var waiting: Book? { library?.continueBook }

    // MARK: Making them

    /// Make them all again from the library and the log. Safe to call often: what each kind had taken back first
    /// is only what is still pending — one already delivered stays in Notification Center.
    func refresh() async {
        await refreshNights()
        await refreshPlans()
    }

    /// The log changed — a sitting recorded, taken back or put back, a backup's merged, the log cleared
    /// (`ReadingLog.changed`): the nights and the mornings are made again, and a sitting just recorded that has taken
    /// the day to its goal says so (`noteGoal`). Only a recording: the day's latest sitting stays the one that crossed
    /// the goal all day, so a sitting deleted, an undo or a restore asked again would say Goal Reached again, with its
    /// sound, every time.
    func logChanged(recorded: Bool) async {
        if recorded { await noteGoal() }
        await refresh()
    }

    /// Goal Reached, once a day: a sitting that has just taken the day's minutes to the goal (`GoalNotice.reached`)
    /// is told through the one door (`NoticePost`, `NoticeKind.goal`), named for its day so a second one replaces the
    /// first. Nothing is said when the switch is off, when stats are off, or over an open book — the Reading tab's
    /// confetti already says it there (`NoticeKind.showsInFront`).
    private func noteGoal() async {
        guard AppPrefs.noticeOn(.goal), AppPrefs.statsTracking else { return }
        let now = Date()
        guard let minutes = GoalNotice.reached(ReadingLog.shared.sessions, goal: AppPrefs.dailyGoalMinutes, now: now)
        else { return }
        let day = Calendar.current.startOfDay(for: now)
        if await NoticePost.now(.goal, body: GoalNotice.body(minutes: minutes),
                                id: GoalNotice.identifier(for: day)) {
            Log.event("goal", "reached: \(Int(minutes.rounded())) min today")
        }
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
        // what is there now, by name, so only the ones that are no longer wanted are taken back — and what each
        // says, so a plan already lined up is left where it is while it still says the same thing
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(PlanNotice.prefix) }
        let held = Set(pending.map(\.identifier))
        let saying = Dictionary(pending.map { ($0.identifier, $0.content.body) }, uniquingKeysWith: { first, _ in first })
        guard AppPrefs.noticeOn(.plan) else {
            NoticePost.cancelPending(identifiers: Array(held))
            return
        }
        let wanted = PlanNotice.wanted(library.books, sessions: ReadingLog.shared.sessions,
                                       rate: { AudioPlayer.startingRate(for: $0) })
        let names = Set(wanted.map(\.id))
        NoticePost.cancelPending(identifiers: held.subtracting(names).sorted())
        guard await NoticePost.allowed() else { return }
        var made = 0
        // one already lined up is made again when what it says has moved: the pace in it ("about 20 pages a day") is
        // worked out from where the book was when it was lined up, and a plan set a month ahead would otherwise say
        // the first day's pace on its morning, whatever had been read since. Made under its own name, it replaces
        // the one there.
        for plan in wanted where saying[plan.id] != plan.body {
            if await NoticePost.schedule(.plan, identifier: plan.id, body: plan.body, at: plan.at, book: plan.book) {
                made += 1
            }
        }
        if made > 0 { Log.event("reminder", "\(made) plan \(made == 1 ? "morning" : "mornings") lined up") }
    }
}
