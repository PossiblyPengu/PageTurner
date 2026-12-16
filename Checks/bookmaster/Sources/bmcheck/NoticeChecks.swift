import Foundation

/// Everything Pageturner says on its own (`NoticeKind`): what each one is called in iOS's list, which kind an
/// identifier belongs to, where a tap on one leads and whether it may be shown with the app in front — and the plan
/// that is told two mornings out (`PlanNotice`): when that morning is, and when a plan is too near to be worth it.
func noticeChecks() {
    section("One register of notifications")

    check("every kind's names are told apart from the first letter",
          NoticeKind.namesAreDistinct,
          NoticeKind.allCases.flatMap(\.prefixes).sorted().joined(separator: " "))

    check("an identifier says its kind",
          NoticeKind.of(identifier: "read-remind-2026-03-10-2000") == .read
              && NoticeKind.of(identifier: "plan-due-\(UUID().uuidString)-2026-03-20") == .plan
              && NoticeKind.of(identifier: "drive-\(UUID().uuidString)") == .download
              && NoticeKind.of(identifier: "download-failed-\(UUID().uuidString)") == .downloadFailed
              && NoticeKind.of(identifier: "goal-reached-2026-03-10") == .goal
              && NoticeKind.of(identifier: PushToken.testPrefix + "abc") == .pushTest)
    check("a BookMaster item is one too, by either of its two names",
          NoticeKind.of(identifier: "nudge:abc") == .together
              && NoticeKind.of(identifier: "notice:abc") == .together)
    check("an identifier this app did not make is no kind at all",
          NoticeKind.of(identifier: "calendar-alert-1") == nil && NoticeKind.of(identifier: "") == nil)

    check("the kinds that are listed are the app's own, and the test is not among them",
          NoticeKind.listed == [.read, .plan, .download, .downloadFailed, .goal],
          NoticeKind.listed.map(\.rawValue).joined(separator: ", "))
    check("a listed one has a switch of its own, and one label each",
          NoticeKind.listed.allSatisfy { !$0.switchLabel.isEmpty }
              && Set(NoticeKind.listed.map(\.switchLabel)).count == NoticeKind.listed.count)
    check("a switch is not the bold line, which reads as a thing that has happened",
          NoticeKind.listed.allSatisfy { $0.switchLabel != $0.title })
    check("a suggestion has no switch to turn it off", !NoticeKind.listed.contains(.together))
    check("each listed one has a thread of its own, but the two downloads share one",
          Set(NoticeKind.listed.map(\.thread)).count == 4
              && NoticeKind.download.thread == NoticeKind.downloadFailed.thread)

    section("Where a tap leads")
    let dune = UUID()
    let named = [NoticeKind.bookKey: dune.uuidString]
    check("a reminder opens the book it named", NoticeKind.destination(.read, info: named) == .book(dune))
    check("…and so does a plan's morning, a book that has come down, and one that stopped",
          NoticeKind.destination(.plan, info: named) == .book(dune)
              && NoticeKind.destination(.download, info: named) == .book(dune)
              && NoticeKind.destination(.downloadFailed, info: named) == .book(dune))
    check("a reminder with no book in it opens the library — the shelf it says is waiting — not BookMaster's Together",
          NoticeKind.destination(.read, info: [:]) == .library)
    check("…and none of the app's own leads to Together, linked or not",
          [NoticeKind.read, .plan, .download, .downloadFailed, .timer, .goal].allSatisfy {
              NoticeKind.destination($0, info: [:]) != .together
          })
    check("a pile of things is not one of them, so it opens the list",
          NoticeKind.destination(.together, info: [NoticeKind.itemKey: "batch"]) == .item("batch"))
    check("a suggestion that named nothing goes to Together",
          NoticeKind.destination(.together, info: [:]) == .together)
    check("the test goes to Together, where what is waiting is",
          NoticeKind.destination(.pushTest, info: [:]) == .together
              && NoticeKind.destination(.pushTest, info: [NoticeKind.itemKey: "x"]) == .together)
    check("the day's goal opens the Reading tab, where the day's goal is",
          NoticeKind.destination(.goal, info: [:]) == .reading
              && NoticeKind.destination(.goal, info: named) == .reading)

    section("Where each switch starts")
    check("the evening reminder starts off, as its switch in Settings shows it — the rest start on",
          !AppPrefs.noticeDefault(.read)
              && [NoticeKind.plan, .download, .downloadFailed, .goal].allSatisfy { AppPrefs.noticeDefault($0) })

    section("Shown with the app in front")
    check("a suggestion is never one — the banner already said it",
          !NoticeKind.showsInFront(.together, bookOpen: false, dayRead: false, planLive: true))
    check("a reminder comes unless a book is open",
          NoticeKind.showsInFront(.read, bookOpen: false, dayRead: false, planLive: true)
              && !NoticeKind.showsInFront(.read, bookOpen: true, dayRead: false, planLive: true))
    check("nor on a day already read",
          !NoticeKind.showsInFront(.read, bookOpen: false, dayRead: true, planLive: true))
    check("a plan's morning waits for a book that is not open, and a plan still on",
          NoticeKind.showsInFront(.plan, bookOpen: false, dayRead: false, planLive: true)
              && !NoticeKind.showsInFront(.plan, bookOpen: true, dayRead: false, planLive: true)
              && !NoticeKind.showsInFront(.plan, bookOpen: false, dayRead: false, planLive: false))
    check("a download says so either way: the shelf only says it quietly",
          NoticeKind.showsInFront(.download, bookOpen: true, dayRead: true, planLive: false)
              && NoticeKind.showsInFront(.downloadFailed, bookOpen: true, dayRead: true, planLive: false))
    check("and the test the reader asked for is shown over anything",
          NoticeKind.showsInFront(.pushTest, bookOpen: true, dayRead: true, planLive: false))
    check("the day's goal is said over anything but a book that is open",
          NoticeKind.showsInFront(.goal, bookOpen: false, dayRead: true, planLive: false)
              && !NoticeKind.showsInFront(.goal, bookOpen: true, dayRead: false, planLive: true))

    section("A plan's morning")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    func at(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }
    // noon on the 10th of March: a date still outside the two mornings, and one already inside them
    let now = at(10, 12)
    check("two mornings out at nine: the 18th for the 20th",
          PlanNotice.moment(due: at(20), now: now, calendar: calendar) == at(18, 9),
          PlanNotice.moment(due: at(20), now: now, calendar: calendar).map { "\($0)" } ?? "none")
    check("a date ahead is one to tell about",
          PlanNotice.shouldTell(due: at(20), progress: 0.4, now: now, calendar: calendar))
    check("a plan to finish inside the two mornings says nothing — it is already in hand",
          !PlanNotice.shouldTell(due: at(11), progress: 0.4, now: now, calendar: calendar)
              && !PlanNotice.shouldTell(due: at(12), progress: 0.4, now: now, calendar: calendar))
    check("three days out its morning is still to come, so it is told",
          PlanNotice.moment(due: at(13), now: now, calendar: calendar) == at(11, 9)
              && PlanNotice.shouldTell(due: at(13), progress: 0.4, now: now, calendar: calendar))
    check("a book that is finished has no plan to tell about",
          !PlanNotice.shouldTell(due: at(20), progress: 1, now: now, calendar: calendar)
              && !PlanNotice.shouldTell(due: at(20), progress: 0.995, now: now, calendar: calendar))
    check("a date that has gone says nothing",
          !PlanNotice.shouldTell(due: at(9), progress: 0.4, now: now, calendar: calendar))
    // seen before the morning it is told, at the hour itself: still to come, so told then — and after that hour, not
    check("on the morning of the 11th, before nine, the 13th is still told",
          PlanNotice.moment(due: at(13), now: at(11, 8), calendar: calendar) == at(11, 9)
              && PlanNotice.shouldTell(due: at(13), progress: 0.4, now: at(11, 8), calendar: calendar)
              && !PlanNotice.shouldTell(due: at(13), progress: 0.4, now: at(11, 10), calendar: calendar))
    let planName = PlanNotice.identifier(for: dune, due: at(20), calendar: calendar)
    check("a plan's name holds its book and its date",
          planName == "plan-due-\(dune.uuidString)-2026-03-20", planName)
    check("…and the book is read back out of it", PlanNotice.bookID(in: planName) == dune)
    check("another date for the same book is another name, so the one before can go",
          PlanNotice.identifier(for: dune, due: at(25), calendar: calendar) != planName)
    check("a name that is not a plan's carries no book",
          PlanNotice.bookID(in: "read-remind-2026-03-10-2000") == nil
              && PlanNotice.bookID(in: PlanNotice.prefix + "nonsense") == nil)

    section("What a plan's morning says")
    let plan = FinishPlan.plan(due: at(19), progress: 0.5, pages: 400, minutesPerBook: 60,
                               mostMinutesInDay: 200, now: now, calendar: calendar)
    if let plan {
        let body = PlanNotice.body(title: "Dune", plan: plan)
        check("the book, its date and what a day holds",
              body.hasPrefix("“Dune” by ") && body.hasSuffix("· about 20 pages a day"), body)
    } else {
        check("a plan is made, to be told about", false)
    }

    section("Which plans are lined up")
    let a = UUID(), b = UUID(), c = UUID()
    func planned(_ id: UUID, _ title: String, due: Date?, progress: Double = 0.25) -> Book {
        var book = Book(id: id, title: title, author: "A", fileName: "x.epub", fileNames: ["x.epub"], addedAt: now)
        book.progression = progress
        book.pages = 300
        book.planDue = due?.timeIntervalSince1970
        return book
    }
    let wanted = PlanNotice.wanted(
        [planned(a, "Dune", due: at(20)), planned(b, "No Date", due: nil), planned(c, "Done", due: at(20), progress: 1)],
        sessions: [], now: now, calendar: calendar)
    check("a book with a date ahead is lined up; one without a date, and a finished one, are not",
          wanted.count == 1 && wanted.first?.book == a, "\(wanted.map(\.book))")
    check("its name is the one iOS keeps it under",
          wanted.first?.id == PlanNotice.identifier(for: a, due: at(20), calendar: calendar))
    check("its morning is the one it is told on", wanted.first?.at == at(18, 9))
    check("a plan inside the two mornings is not lined up at all",
          PlanNotice.wanted([planned(a, "Dune", due: at(12))], sessions: [], now: now, calendar: calendar).isEmpty,
          "\(PlanNotice.wanted([planned(a, "Dune", due: at(12))], sessions: [], now: now, calendar: calendar).count)")

    section("The day's goal reached")
    func sitting(_ minutes: Double, at hour: Int, _ minute: Int = 0) -> ReadingSession {
        ReadingSession(bookID: dune, title: "Dune", end: at(10, hour, minute), minutes: minutes,
                       progressStart: 0, progressEnd: 0.1, audio: false)
    }
    let noon = at(10, 12)
    check("a sitting taking the day to its goal says so, with the day's minutes",
          GoalNotice.reached([sitting(15, at: 9), sitting(10, at: 11, 30)], goal: 20, now: noon, calendar: calendar) == 25,
          "\(String(describing: GoalNotice.reached([sitting(15, at: 9), sitting(10, at: 11, 30)], goal: 20, now: noon, calendar: calendar)))")
    check("a sitting leaving the day under its goal says nothing",
          GoalNotice.reached([sitting(15, at: 9), sitting(4, at: 11)], goal: 20, now: noon, calendar: calendar) == nil)
    check("a day already at its goal before the sitting is not reached again",
          GoalNotice.reached([sitting(20, at: 9), sitting(10, at: 11)], goal: 20, now: noon, calendar: calendar) == nil)
    check("one sitting that reaches it says so too",
          GoalNotice.reached([sitting(20, at: 11)], goal: 20, now: noon, calendar: calendar) == 20)
    check("a goal of none says nothing",
          GoalNotice.reached([sitting(20, at: 11)], goal: 0, now: noon, calendar: calendar) == nil)
    check("another day's sittings do not count",
          GoalNotice.reached([sitting(20, at: 11)], goal: 20, now: at(11, 12), calendar: calendar) == nil)
    check("its name is the day's, so one notice a day",
          GoalNotice.identifier(for: at(10), calendar: calendar) == "goal-reached-2026-03-10"
              && NoticeKind.of(identifier: GoalNotice.identifier(for: at(10), calendar: calendar)) == .goal,
          GoalNotice.identifier(for: at(10), calendar: calendar))
    check("it says the day's minutes, and the goal is met",
          GoalNotice.body(minutes: 25) == "25 min today — goal met"
              && GoalNotice.body(minutes: 60) == "1 h today — goal met"
              && GoalNotice.body(minutes: 90) == "1 h 30 min today — goal met", GoalNotice.body(minutes: 25))
}
