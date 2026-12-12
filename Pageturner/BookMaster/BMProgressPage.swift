import SwiftUI

/// Progress — BookMaster's stats, goals and achievements in one page, as BookMaster folded them: the level, the
/// headline figures, the goals (made and taken back here), the last 30 days, the badges, the year in books, and this
/// iPhone's own reading figures below.
struct BMProgressPage: View {
    @Environment(AppRouter.self) private var router
    @State private var overview: BMOverview?
    @State private var stats: BMStats?
    @State private var badges: [BMBadge] = []
    @State private var failure: String?
    @State private var addingGoal = false
    @State private var removingGoal: String?
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(refresh: load) {
            if let stats {
                level(stats)
                figures(stats.headline)
                goals
                activity(stats)
                badgeShelf
                links
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .task { await load() }
        .sheet(isPresented: $addingGoal) {
            BMGoalSheet { Task { await load() } }
        }
    }

    private func load() async {
        do {
            stats = try await bookMaster.fetchStats()
            failure = nil
        } catch {
            if stats == nil { failure = error.localizedDescription }
            return
        }
        overview = try? await bookMaster.fetchOverview()
        if let all = try? await bookMaster.fetchBadges() { badges = all }
    }

    /// The level and the way to the next, on the poured surface.
    private func level(_ stats: BMStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PTEyebrow("Level", colour: .white.opacity(0.92))
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(stats.level)").font(.ptFigure(.largeTitle))
                Text("\(BMNumber.grouped(stats.xp)) XP")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.9))
            }
            PTRibbon(fraction: stats.xpProgress, onHero: true)
            if stats.xpForNext > 0 {
                Text("\(BMNumber.grouped(max(0, stats.xpForNext - stats.xp))) XP to level \(stats.level + 1)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .ptHero(cornerRadius: 26)
        .accessibilityElement(children: .combine)
    }

    private func figures(_ h: BMHeadline) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            BMFigure(title: "Streak", value: h.currentStreak == 1 ? "1 day" : "\(h.currentStreak) days", symbol: "flame.fill")
            BMFigure(title: "Longest streak", value: h.longestStreak == 1 ? "1 day" : "\(h.longestStreak) days",
                     symbol: "trophy.fill")
            BMFigure(title: "Books finished", value: BMNumber.grouped(h.booksFinished), symbol: "checkmark.seal.fill")
            BMFigure(title: "Pages read", value: BMNumber.grouped(h.totalPages), symbol: "doc.text.fill")
            BMFigure(title: "Time reading", value: ReadingStats.duration(minutes: Double(h.minutesRead)), symbol: "clock.fill")
            BMFigure(title: "Sittings", value: BMNumber.grouped(h.sessionsLogged), symbol: "calendar")
            BMFigure(title: "Quotes kept", value: BMNumber.grouped(h.quotesSaved), symbol: "quote.opening")
            BMFigure(title: "Genres", value: BMNumber.grouped(h.genresRead), symbol: "tag.fill")
        }
    }

    /// This year's goals, each with a hold menu to take it back, and the way to make another.
    private var goals: some View {
        let now = Date()
        let calendar = Calendar.current
        let mine = overview?.goals(in: calendar.component(.year, from: now), month: calendar.component(.month, from: now)) ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                PTRunningHead(title: "Goals", folio: nil)
                Button { addingGoal = true } label: { Label("Add", systemImage: "plus") }
                    .font(.footnote.weight(.semibold))
            }
            if mine.isEmpty {
                Text("No goals yet. Set one for the year — a number of books or pages — or for this month.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .ptCard(cornerRadius: 16)
            } else {
                ForEach(mine) { goal in
                    BMGoalCard(goal: goal)
                        .contextMenu {
                            Button(role: .destructive) { removingGoal = goal.id } label: {
                                Label("Remove Goal", systemImage: "trash")
                            }
                        }
                        .confirmationDialog(
                            "Remove “\(goal.title)”?",
                            isPresented: Binding(get: { removingGoal == goal.id }, set: { if !$0 { removingGoal = nil } }),
                            titleVisibility: .visible
                        ) {
                            Button("Remove Goal", role: .destructive) { remove(goal) }
                        }
                }
            }
        }
    }

    private func remove(_ goal: BMGoal) {
        removingGoal = nil
        bookMaster.attempt {
            try await bookMaster.removeGoal(goal.id)
            overview?.goals.removeAll { $0.id == goal.id }
        }
    }

    /// Pages a day over the last 30 days, today last.
    private func activity(_ stats: BMStats) -> some View {
        let days = stats.days(30, endingOn: Date())
        let pages = days.reduce(0) { $0 + $1.pages }
        let active = days.filter { $0.pages > 0 || $0.sessions > 0 }.count
        let labels = days.enumerated().map { i, day in i % 7 == 0 || i == days.count - 1 ? String(day.date.suffix(2)) : "" }
        return VStack(alignment: .leading, spacing: 10) {
            PTRunningHead(title: "Last 30 days", folio: active == 1 ? "1 day" : "\(active) days")
            VStack(alignment: .leading, spacing: 8) {
                BMBars(values: days.map { Double($0.pages) }, labels: labels)
                Text("\(BMNumber.grouped(pages)) pages")
                    .font(.ptFolio(.caption))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .ptCard(cornerRadius: 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Last 30 days: \(BMNumber.grouped(pages)) pages on \(active) days")
        }
    }

    @ViewBuilder
    private var badgeShelf: some View {
        if !badges.isEmpty {
            let earned = badges.filter(\.earned)
            let near = badges.filter { !$0.earned }.sorted { $0.progress > $1.progress }
            let shown: [BMBadge] = Array(earned.suffix(6).reversed()) + Array(near.prefix(4))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    PTRunningHead(title: "Badges", folio: "\(earned.count) of \(badges.count)")
                    NavigationLink(value: BMDestination.badges) { Text("All").font(.footnote.weight(.semibold)) }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(shown) { BMBadgeTile(badge: $0) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var links: some View {
        VStack(spacing: 10) {
            Button { router.bmPage = .wrapped } label: {
                linkRow("Your year in books", symbol: "gift.fill")
            }
            .buttonStyle(PressableStyle())
            NavigationLink(value: BMDestination.phoneStats) {
                linkRow("Reading on this iPhone", symbol: "iphone")
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func linkRow(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            PTIconTile(systemImage: symbol, size: 32)
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(Color.ptMuted)
        }
        .padding(12)
        .ptCard(cornerRadius: 16)
        .contentShape(Rectangle())
    }
}

/// A new goal: books or pages this year, or books this month, and how many.
struct BMGoalSheet: View {
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var type = "yearly_books"
    @State private var target = 24
    @State private var label = ""
    @State private var saving = false
    private let bookMaster = BookMaster.shared

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    Picker("Goal", selection: $type) {
                        Text("Books this year").tag("yearly_books")
                        Text("Pages this year").tag("yearly_pages")
                        Text("Books this month").tag("monthly_books")
                    }
                    Stepper(value: $target, in: 1...step.max, step: step.by) {
                        LabeledContent("Target", value: BMNumber.grouped(target))
                    }
                } footer: {
                    Text("BookMaster counts what you finish — here, on the web and in the other apps.")
                }
                Section("Name (optional)") {
                    TextField(BMGoal.title(type: type, year: year, month: month), text: $label)
                }
            }
            .navigationTitle("New Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }.disabled(saving)
                }
            }
            .onChange(of: type) { _, kind in
                target = kind == "yearly_pages" ? 10_000 : (kind == "monthly_books" ? 3 : 24)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var step: (max: Int, by: Int) { type == "yearly_pages" ? (200_000, 500) : (500, 1) }
    private var year: Int { Calendar.current.component(.year, from: Date()) }
    private var month: Int? { type == "monthly_books" ? Calendar.current.component(.month, from: Date()) : nil }

    private func save() {
        saving = true
        Task {
            do {
                try await bookMaster.addGoal(type: type, target: target, year: year, month: month,
                                             label: label.trimmingCharacters(in: .whitespacesAndNewlines))
                onSaved()
                dismiss()
            } catch {
                bookMaster.notice = error.localizedDescription
                saving = false
            }
        }
    }
}

/// Every badge, by kind: the earned ones in colour with the day, the rest grey with how far along.
struct BMBadgesPage: View {
    @State private var badges: [BMBadge]?
    @State private var failure: String?
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(refresh: load) {
            if let badges {
                ForEach(groups(badges), id: \.0) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        PTRunningHead(title: group.0, folio: "\(group.1.filter(\.earned).count) of \(group.1.count)")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                            ForEach(group.1) { BMBadgeTile(badge: $0) }
                        }
                    }
                }
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .navigationTitle("Badges")
        .task { await load() }
    }

    private func load() async {
        do {
            badges = try await bookMaster.fetchBadges()
            failure = nil
        } catch {
            if badges == nil { failure = error.localizedDescription }
        }
    }

    private func groups(_ badges: [BMBadge]) -> [(String, [BMBadge])] {
        var order: [String] = []
        var byKind: [String: [BMBadge]] = [:]
        for badge in badges {
            let kind = (badge.category ?? "other").replacingOccurrences(of: "_", with: " ").capitalized
            if byKind[kind] == nil { order.append(kind) }
            byKind[kind, default: []].append(badge)
        }
        return order.map { ($0, byKind[$0] ?? []) }
    }
}
