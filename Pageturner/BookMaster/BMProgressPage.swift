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

/// Every badge — BookMaster's trophy wall (`AchievementsPanel`), drawn here: the whole collection at a glance on the poured
/// surface, a switch between all, earned and locked, and a shelf per category (`BMBadgeWall`) of tiles that are all the same
/// height whatever they hold, so the wall reads as a grid rather than a scatter.
struct BMBadgesPage: View {
    @State private var badges: [BMBadge]?
    @State private var failure: String?
    @State private var show: BMBadgeWall.Show = .all
    private let bookMaster = BookMaster.shared

    var body: some View {
        BMPageScroll(refresh: load) {
            if let badges {
                if badges.isEmpty {
                    ContentUnavailableView("No Badges Yet", systemImage: "trophy",
                                           description: Text("Log a sitting and your first will land here."))
                } else {
                    summary(badges)
                    picker(badges)
                    wall(badges)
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

    /// How many of how many, the XP they brought, and each category's share.
    private func summary(_ all: [BMBadge]) -> some View {
        let earned = BMBadgeWall.count(all, .earned)
        let xp = BMBadgeWall.xp(all)
        let kinds = Array(BMBadgeWall.categories(all).prefix(5))
        return VStack(alignment: .leading, spacing: 14) {
            PTEyebrow("Badges earned", colour: .white.opacity(0.92))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(earned)").font(.ptFigure(.largeTitle))
                Text("of \(all.count)").font(.headline).foregroundStyle(.white.opacity(0.9))
                Spacer(minLength: 8)
                if xp > 0 {
                    Text("\(BMNumber.grouped(xp)) XP").font(.headline).foregroundStyle(.white.opacity(0.9))
                }
            }
            PTRibbon(fraction: all.isEmpty ? 0 : Double(earned) / Double(all.count), onHero: true)
            HStack(alignment: .top, spacing: 4) {
                ForEach(kinds, id: \.self) { kind in
                    let inKind = all.filter { BMBadgeWall.category($0) == kind }
                    VStack(spacing: 3) {
                        // one height for every symbol, or the counts under a tall one sat lower than the rest
                        Image(systemName: BMBadgeLook.symbol(kind)).font(.footnote.weight(.semibold))
                            .frame(height: 18)
                        Text("\(inKind.filter(\.earned).count)/\(inKind.count)")
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                        Text(BMBadgeWall.title(kind)).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 2)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .ptHero(cornerRadius: 26)
    }

    private func picker(_ all: [BMBadge]) -> some View {
        Picker("Show", selection: $show) {
            ForEach(BMBadgeWall.Show.allCases) { choice in
                Text("\(choice.label) \(BMBadgeWall.count(all, choice))").tag(choice)
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private func wall(_ all: [BMBadge]) -> some View {
        let shelves = BMBadgeWall.shelves(all, show: show)
        if shelves.isEmpty {
            ContentUnavailableView(show == .earned ? "Nothing Earned Yet" : "Every Badge Earned",
                                   systemImage: show == .earned ? "trophy" : "sparkles",
                                   description: Text(show == .earned ? "Log a sitting and your first will land here."
                                                                     : "There is nothing left to earn. Remarkable."))
        } else {
            ForEach(shelves) { shelf in
                VStack(alignment: .leading, spacing: 12) {
                    PTRunningHead(title: shelf.title, folio: "\(shelf.earned) of \(shelf.total)")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                              spacing: 12) {
                        ForEach(shelf.badges) { BMBadgeCard(badge: $0) }
                    }
                }
            }
        }
    }
}

/// A badge category's symbol and colour (BookMaster tints its tiles the same way: books amber, pages blue, streaks rose,
/// habit green, special purple — here in the app's own quiet colours).
enum BMBadgeLook {
    static func symbol(_ category: String) -> String {
        switch category {
        case "books": return "book.fill"
        case "pages": return "doc.text.fill"
        case "streak": return "flame.fill"
        case "habit": return "leaf.fill"
        case "special": return "sparkles"
        default: return "trophy.fill"
        }
    }

    static func tint(_ category: String) -> Color {
        switch category {
        case "pages": return .ptDenim
        case "streak": return .ptBrick
        case "habit": return .ptSage
        case "special": return .ptPlum
        default: return .ptAccent
        }
    }
}

/// One tile on the wall. Earned: the icon on its category's colour, a seal, the day. Locked: grey, with how far along — or,
/// not begun, what it is worth. The description always has its two lines, so every tile is the same height.
struct BMBadgeCard: View {
    let badge: BMBadge

    var body: some View {
        let tint = BMBadgeLook.tint(BMBadgeWall.category(badge))
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(badge.icon)
                    .font(.system(size: 26))
                    .grayscale(badge.earned ? 0 : 1)
                    .opacity(badge.earned ? 1 : 0.5)
                    .frame(width: 48, height: 48)
                    .background(tint.opacity(badge.earned ? 0.16 : 0.06),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(tint.opacity(badge.earned ? 0.35 : 0.12), lineWidth: 1)
                    }
                Spacer(minLength: 4)
                if badge.earned {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.body)
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(badge.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(badge.earned ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(badge.description ?? " ")
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(2, reservesSpace: true)
            }
            footer(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .ptCard(cornerRadius: 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func footer(_ tint: Color) -> some View {
        if badge.earned {
            HStack(spacing: 6) {
                if let day = BMNumber.day(badge.earnedAt) {
                    Text(day).foregroundStyle(Color.ptMuted)
                }
                Spacer(minLength: 4)
                if let xp = badge.xpReward, xp > 0 {
                    Text("+\(BMNumber.grouped(xp)) XP").foregroundStyle(tint)
                }
            }
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .frame(height: 16)
        } else if badge.percent > 0 {
            HStack(spacing: 8) {
                PTRibbon(fraction: badge.progress)
                Text("\(badge.percent)%")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.ptMuted)
            }
            .frame(height: 16)
        } else {
            Text(badge.xpReward.map { "+\(BMNumber.grouped($0)) XP" } ?? "Not begun")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.ptMuted)
                .frame(height: 16)
        }
    }

    private var label: String {
        var parts = [badge.name]
        if let about = badge.description, !about.isEmpty { parts.append(about) }
        if badge.earned {
            parts.append(BMNumber.day(badge.earnedAt).map { "earned \($0)" } ?? "earned")
        } else {
            parts.append("\(badge.percent)% of the way")
        }
        if let xp = badge.xpReward, xp > 0 { parts.append("\(xp) XP") }
        return parts.joined(separator: ", ")
    }
}
