import SwiftUI

/// The sittings this phone keeps, in one place: today, the week, the streak and the books behind them. The Reading
/// tab's goal card opens it; nothing here goes anywhere unless the reader shares it.
struct ReadingStatsSheet: View {
    @ObservedObject private var log = ReadingLog.shared
    @Environment(\.dismiss) private var dismiss

    private var stats: ReadingStats { log.stats }
    /// The week's figure on the hero, scaled with the reader's text size.
    @ScaledMetric(relativeTo: .largeTitle) private var heroFigure: CGFloat = 60
    /// The fortnight's bars rise from the floor, one after another, as the sheet opens.
    @State private var risen = false
    /// The month the calendar shows: its place among the last twelve, this one last.
    @State private var shownMonth = 11
    /// The day whose sittings are listed over the sheet.
    @State private var shownDay: ReadingCalendar.Day?
    /// The year behind these numbers, on a screen of its own.
    @State private var showYear = false
    /// The month so far, drawn as one picture for the share sheet.
    @State private var shared: SharedImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hero.ptEntrance(0)
                    figures.ptEntrance(1)
                    yearRow.ptEntrance(2)
                    chart.ptEntrance(3)
                    calendarCard.ptEntrance(4)
                    books.ptEntrance(5)
                }
                .padding(18)
                .ptReadableWidth()
            }
            .ptSoftScrollEdges()
            .ptPage()
            .sheet(item: $shownDay) { day in daySheet(day) }
            .sheet(isPresented: $showYear) { YearInBooksView() }
            .sheet(item: $shared) { ShareSheet(items: [$0.image]) }
            .navigationTitle("Reading Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ShareLink(item: shareText) {
                            Label("Share Your Stats", systemImage: "square.and.arrow.up")
                        }
                        .disabled(stats.sessionCount == 0)
                        // the month so far as one picture — not offered when nothing has been read in it this month
                        Button { shareMonth() } label: {
                            Label("Share This Month…", systemImage: "photo")
                        }
                        .disabled(month == nil)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: The numbers

    /// The week, on the screen's poured surface: one big figure and the streak under it.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            PTEyebrow("This week", colour: .white.opacity(0.92))
            // the week counts up as the sheet opens
            PTCountUp(value: stats.minutesLast7Days, format: { ReadingStats.duration(minutes: $0) }, delay: 0.25)
                .font(.system(size: heroFigure, weight: .bold, design: .serif).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(heroLine)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ptHero()
        .accessibilityElement(children: .combine)
    }

    private var figures: some View {
        VStack(spacing: 0) {
            figure("Today", daily)
            Divider().opacity(0.5)
            figure("This week", weekly)
            Divider().opacity(0.5)
            figure("All time", "\(ReadingStats.duration(minutes: stats.minutesTotal)) · \(stats.sessionCount) \(stats.sessionCount == 1 ? "sitting" : "sittings")")
            Divider().opacity(0.5)
            figure("This year", thisYear)
            Divider().opacity(0.5)
            figure("Streak", streakLine)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        .ptCard(cornerRadius: 22)
    }

    /// "3-day streak · best 5 days", or the sittings so far before there is a streak.
    private var heroLine: String {
        guard stats.currentStreak > 0 else {
            return "\(stats.sessionCount) \(stats.sessionCount == 1 ? "sitting" : "sittings") in all"
        }
        let now = "\(stats.currentStreak)-day streak"
        return stats.longestStreak > stats.currentStreak ? "\(now) · best \(Self.streak(stats.longestStreak))" : now
    }

    private var streakLine: String {
        guard stats.currentStreak > 0 else { return "None yet" }
        let now = Self.streak(stats.currentStreak)
        return stats.longestStreak > stats.currentStreak
            ? "\(now) · best \(Self.streak(stats.longestStreak))"
            : now
    }

    /// "2 h 10 min", or "2 h 10 min of 3 h" once a week's goal is set.
    private var weekly: String {
        let read = ReadingStats.duration(minutes: stats.minutesLast7Days)
        let goal = AppPrefs.weeklyGoalMinutes
        return goal > 0 ? "\(read) of \(ReadingStats.duration(minutes: Double(goal)))" : read
    }

    /// "42m", or "42m of 20m" once a daily goal is set — the same goal the Reading tab's ring counts.
    private var daily: String {
        let read = ReadingStats.duration(minutes: stats.minutesToday)
        let goal = AppPrefs.dailyGoalMinutes
        return goal > 0 ? "\(read) of \(ReadingStats.duration(minutes: Double(goal)))" : read
    }

    /// The year so far — "18h 5m", or, with a year's goal set, what it has reached of it: "12 of 20 books" for a goal of
    /// books, "18h 5m of 100h" for one of hours.
    private var thisYear: String {
        guard let aim = ReadingYear.Goal.current else {
            return ReadingStats.duration(minutes: ReadingYear.minutesThisYear(log.sessions))
        }
        let report = ReadingYear.compute(log.sessions, year: Calendar.current.component(.year, from: Date()))
        return aim.label(report)
    }

    /// "1 day", "3 days" — a streak of one is no "1 days".
    private static func streak(_ days: Int) -> String { "\(days) \(days == 1 ? "day" : "days")" }

    private func figure(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.subheadline).foregroundStyle(Color.ptMuted)
            Spacer(minLength: 12)
            Text(value).font(.ptFolio(.subheadline))
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    // MARK: The fortnight

    private var chart: some View {
        let days = stats.daily
        let peak = max(days.map(\.minutes).max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 12) {
            PTRunningHead(title: "Last \(days.count) days")
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    VStack(spacing: 5) {
                        Capsule()
                            .fill(day.minutes > 0 ? AnyShapeStyle(LinearGradient.ptGem) : AnyShapeStyle(Color.ptAccent.opacity(0.14)))
                            .frame(height: max(4, 64 * day.minutes / peak))
                            // each day's bar rises from the floor a beat after the one before it
                            .scaleEffect(x: 1, y: risen ? 1 : 0.02, anchor: .bottom)
                            .ptAnimation(.spring(duration: 0.7, bounce: 0.3).delay(0.35 + Double(index) * 0.04), value: risen)
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2)
                            .foregroundStyle(Color.ptMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide))), \(ReadingStats.duration(minutes: day.minutes))")
                }
            }
            .frame(height: 84, alignment: .bottom)
            .onAppear { risen = true }
        }
        .padding(14)
        .ptCard(cornerRadius: 22)
    }

    /// The year behind these numbers, on a screen of its own: its figures, the months, the books, its authors and the
    /// year before — with the way to share it as one picture.
    private var yearRow: some View {
        Button { showYear = true } label: {
            HStack(spacing: 12) {
                PTIconTile(systemImage: "trophy.fill", size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Year in Books").font(.ptDisplay(.headline))
                    Text("The year at a glance, and the one before").font(.caption).foregroundStyle(Color.ptMuted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .ptCard(cornerRadius: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the year in books")
    }

    // MARK: The year

    /// The last twelve months, a month at a time: every day shaded by how much of the month's busiest day was read on
    /// it, today ringed. A day is tapped for its sittings; a swipe — or a chevron — moves a month, and a month nothing
    /// was read in keeps its grid. To VoiceOver the month's name says the month (and adjusts to the one before or
    /// after), and each day is a button for its sittings, as it is to a tap.
    @ViewBuilder
    private var calendarCard: some View {
        let months = ReadingCalendar.months(log.sessions)
        if !months.isEmpty {
            let index = min(max(shownMonth, 0), months.count - 1)
            let month = months[index]
            VStack(alignment: .leading, spacing: 10) {
                monthHeader(months, index: index)
                weekdays
                monthGrid(month)
                if month.minutes <= 0 {
                    Text("Nothing read this month.")
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                }
            }
            .padding(14)
            .ptCard(cornerRadius: 22)
            .gesture(monthSwipe(index: index, count: months.count))
        }
    }

    /// The month's name, a chevron either side of it for the one before and after.
    private func monthHeader(_ months: [ReadingCalendar.Month], index: Int) -> some View {
        HStack(spacing: 8) {
            Button { shownMonth = max(index - 1, 0) } label: {
                Image(systemName: "chevron.left")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 32, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(index == 0)
            .accessibilityLabel("The month before")
            Spacer(minLength: 0)
            Text(months[index].date.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .accessibilityLabel(Self.summary(months[index]))
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint("Swipe up or down for the month after or before it")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: shownMonth = min(index + 1, months.count - 1)
                    case .decrement: shownMonth = max(index - 1, 0)
                    @unknown default: break
                    }
                }
            Spacer(minLength: 0)
            Button { shownMonth = min(index + 1, months.count - 1) } label: {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 32, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(index == months.count - 1)
            .accessibilityLabel("The month after")
        }
    }

    /// The weekday names over the grid, in the calendar's own order — Sunday first, in most places.
    private var weekdays: some View {
        let calendar = Calendar.current
        let symbols = calendar.shortWeekdaySymbols
        let names = (0 ..< 7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
        return HStack(spacing: 4) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                Text(name)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.ptMuted)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func monthGrid(_ month: ReadingCalendar.Month) -> some View {
        let peak = month.days.compactMap { $0?.minutes }.max() ?? 0
        let today = Calendar.current.startOfDay(for: Date())
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(month.days.enumerated()), id: \.offset) { _, day in
                if let day {
                    dayCell(day, peak: peak, today: today)
                } else {
                    Color.clear.frame(height: 34)
                }
            }
        }
    }

    /// One day: its number on a tile shaded by how much of the month's busiest day was read on it, today ringed.
    private func dayCell(_ day: ReadingCalendar.Day, peak: Double, today: Date) -> some View {
        let share = peak > 0 ? min(max(day.minutes / peak, 0), 1) : 0
        let isToday = Calendar.current.isDate(day.date, inSameDayAs: today)
        return Button { shownDay = day } label: {
            Text(day.date.formatted(.dateTime.day()))
                .font(.system(size: 12, weight: day.minutes > 0 ? .semibold : .regular))
                .foregroundStyle(day.minutes > 0 ? Color.white : Color.ptMuted)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(day.minutes > 0 ? Color.ptAccent.opacity(0.25 + 0.75 * share) : Color.ptRaised)
                }
                .overlay {
                    if isToday {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.ptAccent, lineWidth: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Self.sitting(day))")
        .accessibilityHint(day.sessions.isEmpty ? "" : "Shows the sittings on it")
    }

    /// A swipe across the card for the month before or after the one showing.
    private func monthSwipe(index: Int, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height),
                      abs(value.translation.width) > 40 else { return }
                if value.translation.width < 0 {
                    shownMonth = min(index + 1, count - 1)
                } else {
                    shownMonth = max(index - 1, 0)
                }
            }
    }

    /// One day's sittings, over the sheet: which books, how long, and whether they were listened to. Swiping one
    /// takes it out of the log, with Undo (`ReadingLog.remove`) — the day, the week, the streak, the calendar and the
    /// year are worked out again from what is left. The day is read from the log as it stands now, so a sitting
    /// deleted while the sheet is up goes from it here, and a day left with nothing says so and loses its shading.
    private func daySheet(_ snapshot: ReadingCalendar.Day) -> some View {
        let day = ReadingCalendar.day(snapshot.date, in: log.sessions)
        return NavigationStack {
            PTList {
                Section {
                    if day.sessions.isEmpty {
                        Text("Nothing was read on this day.")
                            .font(.subheadline)
                            .foregroundStyle(Color.ptMuted)
                    }
                    ForEach(day.sessions) { session in
                        sitting(session)
                            .swipeActions {
                                Button(role: .destructive) { log.remove(session.id) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                } header: {
                    PTRunningHead(title: day.sessions.isEmpty ? "Nothing read" : "\(ReadingStats.duration(minutes: day.minutes)) read")
                }
            }
            .navigationTitle(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { shownDay = nil }
                }
            }
        }
        // the Undo for the sitting just swiped away, here where it was taken: the shell's note (`RemovalUndoHost`) is
        // under this sheet and the stats sheet both, so it was never seen. Only the note — the shell's keeps the timer
        // and says it to VoiceOver, so its few seconds are one
        .overlay(alignment: .top) { SittingUndoNote(log: log).padding(.top, 8) }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func sitting(_ session: ReadingSession) -> some View {
        HStack(spacing: 10) {
            Image(systemName: session.audio ? "headphones" : "book.closed.fill")
                .font(.footnote)
                .foregroundStyle(Color.ptAccent)
                .frame(width: 22)
            Text(session.title).font(.subheadline).lineLimit(1)
            Spacer(minLength: 8)
            Text(ReadingStats.duration(minutes: session.minutes))
                .font(.subheadline)
                .foregroundStyle(Color.ptMuted)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(session.title), \(session.audio ? "listened to" : "read"), \(ReadingStats.duration(minutes: session.minutes))")
    }

    /// "March 2026, 3h 20m on 12 days", or "March 2026, nothing read" — the month's one line to VoiceOver.
    private static func summary(_ month: ReadingCalendar.Month) -> String {
        let name = month.date.formatted(.dateTime.month(.wide).year())
        let read = month.days.compactMap { $0 }.filter { $0.minutes > 0 }.count
        guard month.minutes > 0 else { return "\(name), nothing read" }
        return "\(name), \(ReadingStats.duration(minutes: month.minutes)) on \(read == 1 ? "1 day" : "\(read) days")"
    }

    /// One day's line to VoiceOver: its name and what was read on it.
    private static func sitting(_ day: ReadingCalendar.Day) -> String {
        let name = day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return day.minutes > 0 ? "\(name), \(ReadingStats.duration(minutes: day.minutes))" : "\(name), nothing read"
    }

    // MARK: By book

    @ViewBuilder private var books: some View {
        if !stats.perBook.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PTRunningHead(title: "By book", folio: "\(stats.perBook.count)")
                ForEach(stats.perBook.prefix(10)) { book in
                    HStack(spacing: 10) {
                        Image(systemName: book.audio ? "headphones" : "book.closed.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.ptAccent)
                            .frame(width: 22)
                        Text(book.title).font(.subheadline.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(ReadingStats.duration(minutes: book.minutes))
                            .font(.subheadline)
                            .foregroundStyle(Color.ptMuted)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                if stats.perBook.count > 10 {
                    Text("and \(stats.perBook.count - 10) more")
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                }
            }
            .padding(14)
            .ptCard(cornerRadius: 22)
        }
    }

    // MARK: Sharing

    /// What the share sheet carries: the same numbers, as words.
    private var shareText: String {
        var lines = [
            "Reading",
            "Today \(daily)",
            "Last 7 days \(weekly)",
            "All time \(ReadingStats.duration(minutes: stats.minutesTotal)) in \(stats.sessionCount) \(stats.sessionCount == 1 ? "sitting" : "sittings")",
        ]
        if stats.currentStreak > 0 {
            lines.append("Streak \(Self.streak(stats.currentStreak)), best \(Self.streak(stats.longestStreak))")
        }
        if !stats.perBook.isEmpty {
            lines.append("")
            lines.append("By book")
            lines.append(contentsOf: stats.perBook.prefix(10).map {
                "\($0.title) — \(ReadingStats.duration(minutes: $0.minutes))"
            })
        }
        return lines.joined(separator: "\n")
    }

    /// The month so far, as one picture — nil when nothing has been read in it this month, when Share This Month… is
    /// not offered. Which day was busiest is `ReadingCalendar`'s own (`ReadingMonth.of`).
    private var month: ReadingMonth? {
        guard let current = ReadingCalendar.months(log.sessions, ending: Date(), count: 1).last else { return nil }
        let report = ReadingMonth.of(current)
        return report.worthDrawing ? report : nil
    }

    /// Draw the month so far as one picture — the app's paper and leaf green, in the year in books' look — and hand
    /// it to the share sheet.
    private func shareMonth() {
        guard let month else { return }
        let renderer = ImageRenderer(content: MonthInBooksCard(report: month).environment(\.colorScheme, .light))
        renderer.scale = 3
        guard let image = renderer.uiImage else { return }
        shared = SharedImage(image: image)
    }
}

/// A sitting just taken out of the log, with Undo, inside the day's sheet (`ReadingLog.undoable`). The note only: its
/// few seconds are the shell's (`RemovalUndoHost`), which lets the removal stand when they run out.
private struct SittingUndoNote: View {
    @ObservedObject var log: ReadingLog

    var body: some View {
        Group {
            if let removal = log.undoable {
                UndoNote(symbol: "clock.arrow.circlepath", line: removal.line) { log.undoRemoval() }
                    .id(removal.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .ptAnimation(.smooth(duration: 0.3), value: log.undoable?.id)
    }
}
