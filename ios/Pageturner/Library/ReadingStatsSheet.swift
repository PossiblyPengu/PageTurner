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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hero.ptEntrance(0)
                    figures.ptEntrance(1)
                    chart.ptEntrance(2)
                    books.ptEntrance(3)
                }
                .padding(18)
                .ptReadableWidth()
            }
            .ptSoftScrollEdges()
            .ptPage()
            .navigationTitle("Reading Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: shareText) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share your reading stats")
                    .disabled(stats.sessionCount == 0)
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

    /// "1 day", "3 days" — a streak of one is no "1 days".
    private static func streak(_ days: Int) -> String { "\(days) \(days == 1 ? "day" : "days")" }

    private func figure(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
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
                            .foregroundStyle(.secondary)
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
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                if stats.perBook.count > 10 {
                    Text("and \(stats.perBook.count - 10) more")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
}
