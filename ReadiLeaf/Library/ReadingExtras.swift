import SwiftUI

/// The day's reading as one figure on a card: the minutes so far against the goal, the streak beneath,
/// and the week's own bar under them — a number and two bars, not a dial to read around.
struct ReadingGoalCard: View {
    @ObservedObject private var log = ReadingLog.shared
    /// The day's goals on offer, in minutes — the card's menu and Settings → Goals & stats both list these.
    static let dailyChoices = [10, 15, 20, 30, 45, 60]
    /// The week's, in minutes (offered as hours); none is off.
    static let weeklyChoices = [60, 120, 180, 300, 420, 600]
    @AppStorage("daily-goal-min") private var goal = 20
    /// A week's goal is optional: 0 for none.
    @AppStorage("weekly-goal-min") private var weeklyGoal = 0
    /// The year's goal: what it is counted in, and how many — 0 for none, which is how it starts.
    @AppStorage("annual-goal-kind") private var annualKind = ReadingYear.Goal.Kind.books.rawValue
    @AppStorage("annual-goal-amount") private var annualAmount = 0
    /// The day (its start, in seconds since 1970) the goal was last celebrated: paper is thrown once a day, not on every
    /// visit after it is reached.
    @AppStorage("goal-celebrated-day") private var celebratedDay = 0.0
    @State private var showStats = false
    /// Called once a day, when the day's goal is first seen reached — the screen throws its paper. Nil for a card
    /// with nothing to throw (BookMaster's stats page), which leaves the day's celebration to the Reading tab.
    private let onReached: (() -> Void)?

    init(onReached: (() -> Void)? = nil) {
        self.onReached = onReached
    }

    private var reachedToday: Bool { log.stats.minutesToday >= Double(max(goal, 1)) }

    /// The year's goal as the card's menu sees it: what it counts, how many (0 off).
    private var goalKind: ReadingYear.Goal.Kind {
        ReadingYear.Goal.Kind(rawValue: annualKind) ?? .books
    }

    /// The kind picker, which also puts the amount back to Off when it moves — 20 books is no 20 hours.
    private var annualKindBinding: Binding<String> {
        Binding(
            get: { annualKind },
            set: { next in
                guard next != annualKind else { return }
                annualKind = next
                annualAmount = 0
            })
    }

    /// The goal itself, nil while it is off.
    private var annual: ReadingYear.Goal? {
        annualAmount > 0 ? ReadingYear.Goal(kind: goalKind, amount: annualAmount) : nil
    }

    /// What this year has reached — the books its sittings finished, and the minutes they added up to. The authors the
    /// year can name are the recap's to show, not this card's.
    private var thisYear: ReadingYear {
        ReadingYear.compute(log.sessions, year: Calendar.current.component(.year, from: Date()))
    }

    /// The goal reached, and not yet celebrated today: say so, a moment after the card is in view.
    private func celebrateIfDue() {
        guard reachedToday, let onReached else { return }
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        guard celebratedDay != day else { return }
        celebratedDay = day
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            onReached()
        }
    }

    var body: some View {
        let stats = log.stats
        let today = stats.minutesToday
        let target = Double(max(goal, 1))
        let reached = today >= target
        let fraction = min(max(today / target, 0), 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                PTIconTile(systemImage: reached ? "checkmark.seal.fill" : "book.fill", size: 30)
                    // the book turns into a seal when the goal is reached, with a bounce
                    .ptSymbolSwap(on: reached)
                    .ptSymbolBounce(on: reached)
                PTEyebrow(reached ? "Goal reached" : "Reading today")
                    .contentTransition(.opacity)
                    .ptAnimation(.smooth(duration: 0.3), value: reached)
                Spacer(minLength: 8)
                Menu {
                    Section("Daily goal") {
                        Picker("Daily goal", selection: $goal) {
                            ForEach(Self.dailyChoices, id: \.self) { Text("\($0) minutes").tag($0) }
                        }
                    }
                    // a week's goal is the reader's to set: off unless they ask for one
                    Section("Weekly goal") {
                        Picker("Weekly goal", selection: $weeklyGoal) {
                            Text("Off").tag(0)
                            ForEach(Self.weeklyChoices, id: \.self) { Text("\($0 / 60) hours").tag($0) }
                        }
                    }
                    // …and so is the year's — a number of books finished, or of hours read and listened to
                    Section("Year goal") {
                        Picker("Year goal", selection: annualKindBinding) {
                            ForEach(ReadingYear.Goal.Kind.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        Picker("Year goal", selection: $annualAmount) {
                            Text("Off").tag(0)
                            ForEach(goalKind.amounts, id: \.self) { amount in
                                Text(goalKind == .books ? "\(amount) books" : "\(amount) hours").tag(amount)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.ptMuted)
                        .frame(width: 40, height: 34)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(weeklyGoal > 0
                                    ? "Goals, \(goal) minutes a day and \(weeklyGoal / 60) hours a week"
                                    : "Daily goal, \(goal) minutes")
            }
            Button { showStats = true } label: {
                VStack(alignment: .leading, spacing: 10) {
                    // the day, as one figure with the goal beside it — nothing to read around
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        // the minutes count up as the card shows
                        PTCountUp(value: today, format: { ReadingStats.duration(minutes: $0) })
                            .font(.ptFigure(.largeTitle))
                            .foregroundStyle(reached ? Color.ptAccent : Color.primary)
                        Text("of \(goal) min")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.ptMuted)
                        Spacer(minLength: 0)
                    }
                    PTRibbon(fraction: fraction)
                        .ptAnimation(.smooth(duration: 0.6), value: today)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if stats.currentStreak > 0 {
                            Label("\(stats.currentStreak)-day streak", systemImage: "flame.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.ptMuted)
                                .labelStyle(PTTintedIconLabel())
                                // a streak alive: its flame breathes
                                .ptSymbolBreathe()
                        }
                        Spacer(minLength: 8)
                        Text("\(ReadingStats.duration(minutes: stats.minutesLast7Days)) this week")
                            .font(.ptFolio(.caption2))
                            .foregroundStyle(Color.ptMuted)
                    }
                    // the week's own bar, when the reader has a week's goal
                    if weeklyGoal > 0 {
                        let week = min(max(stats.minutesLast7Days / Double(weeklyGoal), 0), 1)
                        VStack(alignment: .leading, spacing: 6) {
                            PTRibbon(fraction: week)
                            Text("\(ReadingStats.duration(minutes: stats.minutesLast7Days)) of \(ReadingStats.duration(minutes: Double(weeklyGoal))) this week")
                                .font(.caption2)
                                .foregroundStyle(Color.ptMuted)
                        }
                    }
                    // and the year's, when they have set one: what this year has reached against it
                    if let yearly = annual {
                        VStack(alignment: .leading, spacing: 6) {
                            PTRibbon(fraction: yearly.progress(thisYear))
                                .ptAnimation(.smooth(duration: 0.6), value: thisYear.minutes)
                            Text("\(yearly.label(thisYear)) this year")
                                .font(.caption2)
                                .foregroundStyle(Color.ptMuted)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Today, \(ReadingStats.duration(minutes: today)) of \(goal) minutes\(stats.currentStreak > 0 ? ", \(stats.currentStreak) day streak" : "")\(weeklyGoal > 0 ? ", \(ReadingStats.duration(minutes: stats.minutesLast7Days)) of \(ReadingStats.duration(minutes: Double(weeklyGoal))) this week" : "")")
            .accessibilityHint("Opens your reading stats")
        }
        .padding(18)
        .ptCard()
        .sheet(isPresented: $showStats) { ReadingStatsSheet() }
        .onAppear { celebrateIfDue() }
        .onChange(of: reachedToday) { _, _ in celebrateIfDue() }
    }
}

/// What the other reader has been up to, on the Reading tab: their book and a count of suggestions waiting, on a card
/// with the suite's tile.
struct PartnerStrip: View {
    @Environment(AppRouter.self) private var router
    @State private var together: BMTogether?

    var body: some View {
        Group {
            if let partner = together?.partner {
                Button { router.showBookMaster(.together) } label: {
                    HStack(spacing: 14) {
                        PTIconTile(systemImage: "person.2.fill", size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line(partner))
                                .font(.ptDisplay(.headline))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if let waiting = together?.nudges.count, waiting > 0 {
                                Text("\(waiting) \(waiting == 1 ? "suggestion" : "suggestions") waiting")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.ptAccent)
                            } else if let notice = together?.notices.first {
                                Text(notice.text).font(.caption).foregroundStyle(Color.ptMuted).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .ptCard(cornerRadius: 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
        .task {
            guard BookMaster.shared.isLinked, together == nil else { return }
            together = try? await BookMaster.shared.fetchTogether()
        }
    }

    private func line(_ partner: BMPartner) -> String {
        if let reading = partner.reading {
            let percent = reading.percent.map { " (\(Int($0.rounded()))%)" } ?? ""
            return "\(partner.name) is on \(reading.title)\(percent)"
        }
        return partner.online ? "\(partner.name) is online" : partner.name
    }
}

/// A book beside the one being read — what comes next in a series: its cover, what it is, and its name, in a tile
/// narrow enough for two to stand side by side with nothing framed around them. (What is being listened to has a hero
/// of its own, `ContinueStage`.)
struct ReadingTile: View {
    let book: Book
    let cover: UIImage?
    /// "Next in the series".
    let eyebrow: String
    let detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                BookCoverView(book: book, cover: cover, showsRibbons: false)
                    .frame(maxWidth: .infinity)
                PTEyebrow(eyebrow)
                    .lineLimit(1)
                Text(book.title)
                    .font(.ptDisplay(.headline))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(1)
                }
                PTRibbon(fraction: book.progression ?? 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it")
    }
}

/// A label whose icon takes the seal and whose words keep the label's own colour — a streak's flame.
struct PTTintedIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(Color.ptAccent)
            configuration.title
        }
    }
}
