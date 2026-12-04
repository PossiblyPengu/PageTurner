import SwiftUI

/// The day's reading as a ring: minutes so far against a goal the reader sets, and the streak behind it.
struct ReadingGoalCard: View {
    @ObservedObject private var log = ReadingLog.shared
    @AppStorage("daily-goal-min") private var goal = 20
    /// A week's goal is optional: 0 for none.
    @AppStorage("weekly-goal-min") private var weeklyGoal = 0
    /// The ring opens the sittings its numbers are counted from.
    @State private var showStats = false

    var body: some View {
        let stats = log.stats
        let today = stats.minutesToday
        let target = Double(max(goal, 1))
        let reached = today >= target
        HStack(spacing: 16) {
            Button { showStats = true } label: {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Color.ptAccent.opacity(0.18), lineWidth: 9)
                        Circle()
                            .trim(from: 0, to: min(today / target, 1))
                            .stroke(Color.ptAccent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .ptAnimation(.smooth(duration: 0.6), value: today)
                        Image(systemName: reached ? "checkmark" : "book.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color.ptAccent)
                    }
                    .frame(width: 58, height: 58)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(reached ? "Goal reached" : "Today")
                            .font(.caption.weight(.semibold))
                            .textCase(.uppercase)
                            .foregroundStyle(Color.ptAccent)
                        Text("\(ReadingStats.duration(minutes: today)) of \(goal) min")
                            .font(.headline)
                        if stats.currentStreak > 0 {
                            Label("\(stats.currentStreak)-day streak", systemImage: "flame.fill")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if weeklyGoal > 0 {
                            Text("\(ReadingStats.duration(minutes: stats.minutesLast7Days)) of \(ReadingStats.duration(minutes: Double(weeklyGoal))) this week")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Today, \(ReadingStats.duration(minutes: today)) of \(goal) minutes\(stats.currentStreak > 0 ? ", \(stats.currentStreak) day streak" : "")\(weeklyGoal > 0 ? ", \(ReadingStats.duration(minutes: stats.minutesLast7Days)) of \(ReadingStats.duration(minutes: Double(weeklyGoal))) this week" : "")")
            .accessibilityHint("Opens your reading stats")
            Spacer(minLength: 0)
            Menu {
                Section("Daily goal") {
                    Picker("Daily goal", selection: $goal) {
                        ForEach([10, 15, 20, 30, 45, 60], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                }
                // a week's goal is the reader's to set: off unless they ask for one
                Section("Weekly goal") {
                    Picker("Weekly goal", selection: $weeklyGoal) {
                        Text("Off").tag(0)
                        ForEach([60, 120, 180, 300, 420, 600], id: \.self) { Text("\($0 / 60) hours").tag($0) }
                    }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(weeklyGoal > 0
                                ? "Goals, \(goal) minutes a day and \(weeklyGoal / 60) hours a week"
                                : "Daily goal, \(goal) minutes")
        }
        .padding(14)
        .ptCard(cornerRadius: 22)
        .sheet(isPresented: $showStats) { ReadingStatsSheet() }
    }
}

/// The next volume after one just finished.
struct NextInSeriesRow: View {
    let book: Book
    let cover: UIImage?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(book: book, cover: cover, showsBadges: false, corner: 6)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Next in \(book.series ?? "the series")")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.ptAccent)
                Text(book.title).font(.subheadline.weight(.medium)).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button(action: action) {
                Text(book.isAudio ? "Play" : "Read").font(.subheadline.weight(.semibold))
            }
            .ptButtonStyle(prominent: true)
            .controlSize(.small)
        }
        .padding(12)
        .ptCard(cornerRadius: 18)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .accessibilityElement(children: .contain)
    }
}

/// An audiobook on the go while something else is the continue book — the
/// audio sibling of `NextInSeriesRow`: small cover, progress, one Play.
struct ListeningRow: View {
    let book: Book
    let cover: UIImage?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(book: book, cover: cover, showsBadges: false, corner: 6)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text("Keep listening")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.ptAccent)
                Text(book.title).font(.subheadline.weight(.medium)).lineLimit(2)
                ProgressView(value: min(max(book.progression ?? 0, 0), 1))
                    .tint(.ptAccent)
                    .accessibilityLabel("Progress")
                    .accessibilityValue("\(Int((min(max(book.progression ?? 0, 0), 1) * 100).rounded())) percent")
            }
            Spacer(minLength: 0)
            Button(action: action) {
                Label("Play", systemImage: "play.fill").font(.subheadline.weight(.semibold))
            }
            .ptButtonStyle(prominent: true)
            .controlSize(.small)
            .accessibilityLabel("Play \(book.title)")
        }
        .padding(12)
        .ptCard(cornerRadius: 18)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .accessibilityElement(children: .contain)
    }
}

/// What the other reader has been up to, on the Reading tab: their book and a count of suggestions waiting.
struct PartnerStrip: View {
    @Environment(AppRouter.self) private var router
    @State private var together: BMTogether?

    var body: some View {
        Group {
            if let partner = together?.partner {
                Button { router.showBookMaster(.together) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.2.fill")
                            .foregroundStyle(Color.ptAccent)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line(partner))
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if let waiting = together?.nudges.count, waiting > 0 {
                                Text("\(waiting) \(waiting == 1 ? "suggestion" : "suggestions") waiting")
                                    .font(.caption)
                                    .foregroundStyle(Color.ptAccent)
                            } else if let notice = together?.notices.first {
                                Text(notice.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .ptCard(cornerRadius: 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
