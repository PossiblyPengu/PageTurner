import SwiftUI

/// Today — the day's page of the reading year, drawn as a page of the almanac: the day for its title and the greeting
/// under it, the streak and the year's figures, the books on the go, the queue of Up next, the goals, the other reader
/// and the latest badges — ruled rather than stacked as cards.
struct BMTodayPage: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @State private var overview: BMOverview?
    @State private var failure: String?
    @State private var onPhone: [String: Book] = [:]
    @State private var removing: String?
    private let bookMaster = BookMaster.shared

    var body: some View {
        let rows = bookMaster.shelfRows
        let name = bookMaster.user?.displayName ?? bookMaster.user?.username
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        let greeting = BMToday.greeting(hour: hour) + (name.map { ", \($0)" } ?? "")
        BMPageScroll(chapter: .today, title: now.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                     deck: greeting, refresh: { await load(pull: true) }) {
            if let overview { figures(overview) }
            onTheGo(BMToday.onTheGo(rows))
            upNext(BMToday.upNext(rows))
            if let overview { goals(overview) }
            PartnerStrip()
            if let overview { badges(overview.recentAchievements) }
            if let failure { BMFailure(message: failure) { Task { await load() } } }
        }
        .task { await load() }
        .task(id: BMShelfMatchKey(rows: rows, books: library.books)) {
            onPhone = BMShelfView.books(for: rows, in: library.books)
        }
    }

    /// The overview; pulled to refresh, the shelf too (it is kept between visits, and pulled by the app as it goes).
    private func load(pull: Bool = false) async {
        do {
            overview = try await bookMaster.fetchOverview()
            failure = nil
        } catch {
            if overview == nil { failure = error.localizedDescription }
        }
        if pull { _ = await bookMaster.pullShelf(into: library) }
    }

    /// The streak and the year's figures, as an almanac's table is ruled: a figure to a column.
    private func figures(_ overview: BMOverview) -> some View {
        let streak = overview.stats.currentStreak
        let year = overview.year.map { String($0) } ?? "this year"
        return HStack(alignment: .top, spacing: 12) {
            BMFigure(title: "Streak", value: streak == 1 ? "1 day" : "\(streak) days", symbol: "flame.fill")
            BMFigure(title: "Books in \(year)", value: BMNumber.grouped(overview.booksThisYear), symbol: "book.fill")
            BMFigure(title: "Pages", value: BMNumber.grouped(overview.pagesThisYear), symbol: "doc.text.fill")
        }
    }

    @ViewBuilder
    private func onTheGo(_ rows: [BMShelfRow]) -> some View {
        BMSection(title: "On the go", folio: rows.isEmpty ? nil : "\(rows.count)") {
            if rows.isEmpty {
                Button { router.showBookMaster(.find) } label: {
                    HStack(spacing: 8) {
                        Text("Nothing on the go — find something to read")
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.ptMuted.opacity(0.7))
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            } else {
                ForEach(rows) { row in
                    reading(row, book: onPhone[row.userBookId])
                }
            }
        }
    }

    /// A book being read: its jacket, how far, and Continue when this iPhone has it.
    private func reading(_ row: BMShelfRow, book: Book?) -> some View {
        let percent = BMPercent.through(currentPage: nil, totalPages: nil, percent: row.percent, audio: row.isAudio) ?? 0
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                NavigationLink(value: BMDestination.book(.pin(row.userBookId))) {
                    HStack(alignment: .top, spacing: 14) {
                        BMCover(urls: row.coverURLs, title: row.title, author: row.author, width: 58)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(row.title)
                                .font(.ptSerif(.headline))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if let author = row.author {
                                Text(author).font(.caption).foregroundStyle(Color.ptMuted).lineLimit(1)
                            }
                            PTRibbon(fraction: percent / 100)
                                .padding(.top, 4)
                            Text(BMPercent.label(percent) ?? "Just started")
                                .font(.ptFolio(.caption))
                                .foregroundStyle(Color.ptMuted)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let book {
                    Button { router.open(book, library: library) } label: {
                        Image(systemName: book.isAudio ? "play.fill" : "book.fill")
                            .font(.headline)
                            .frame(width: 44, height: 44)
                    }
                    .ptButtonStyle(prominent: true)
                    .accessibilityLabel(book.isAudio ? "Listen to \(row.title)" : "Continue \(row.title)")
                }
            }
            .padding(.vertical, 12)
            BMRule()
        }
        .contextMenu { BMRowMenu(row: row, book: book) { removing = row.userBookId } }
        .modifier(BMRemoveDialog(row: row, book: book, removing: $removing))
    }

    @ViewBuilder
    private func upNext(_ rows: [BMShelfRow]) -> some View {
        if !rows.isEmpty {
            BMSection(title: "Up next", folio: "\(rows.count)") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(rows) { row in
                            NavigationLink(value: BMDestination.book(.pin(row.userBookId))) {
                                VStack(alignment: .leading, spacing: 6) {
                                    BMCover(urls: row.coverURLs, title: row.title, author: row.author, width: 84)
                                    Text(row.title)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(width: 84, alignment: .leading)
                            }
                            .buttonStyle(PressableStyle())
                            .contextMenu {
                                BMRowMenu(row: row, book: onPhone[row.userBookId]) { removing = row.userBookId }
                            }
                            .modifier(BMRemoveDialog(row: row, book: onPhone[row.userBookId], removing: $removing))
                            .accessibilityLabel(row.title)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    @ViewBuilder
    private func goals(_ overview: BMOverview) -> some View {
        let now = Date()
        let calendar = Calendar.current
        let mine = overview.goals(in: calendar.component(.year, from: now), month: calendar.component(.month, from: now))
        BMSection(title: "Goals", action: {
            Button("All goals") { router.showBookMaster(.progress) }
                .font(.footnote.weight(.semibold))
        }) {
            if mine.isEmpty {
                Button { router.showBookMaster(.progress) } label: {
                    HStack(spacing: 8) {
                        Text("Set a reading goal for the year")
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.ptMuted.opacity(0.7))
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            } else {
                ForEach(mine) { BMGoalCard(goal: $0) }
            }
        }
    }

    @ViewBuilder
    private func badges(_ badges: [BMBadge]) -> some View {
        if !badges.isEmpty {
            BMSection(title: "Latest badges", action: {
                NavigationLink(value: BMDestination.badges) {
                    Text("All").font(.footnote.weight(.semibold))
                }
            }) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(badges) { BMBadgeTile(badge: $0) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

/// A badge as a seal: its emblem in a round impression on the page — a hairline ring around it, its name under and,
/// while it is not earned yet, how far along it is. The reader's own marks, never a card.
struct BMBadgeTile: View {
    let badge: BMBadge

    var body: some View {
        VStack(spacing: 6) {
            Text(badge.icon)
                .font(.system(size: 24))
                .grayscale(badge.earned ? 0 : 1)
                .opacity(badge.earned ? 1 : 0.45)
                .frame(width: 56, height: 56)
                .background(Circle().fill(badge.earned ? Color.ptAccent.opacity(0.12) : Color.ptRaised.opacity(0.5)))
                .overlay {
                    Circle()
                        .strokeBorder(badge.earned ? Color.ptAccent.opacity(0.45) : Color.ptHairline, lineWidth: 1.5)
                }
            Text(badge.name)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if !badge.earned {
                PTRibbon(fraction: badge.progress)
                    .frame(width: 52)
            } else if let day = BMNumber.day(badge.earnedAt) {
                Text(day).font(.system(size: 10)).foregroundStyle(Color.ptMuted)
            } else {
                Text(" ").font(.system(size: 10))
            }
        }
        .frame(width: 92)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(badge.name), \(badge.earned ? "earned" : "\(Int((badge.progress * 100).rounded()))% of the way")")
        .accessibilityHint(badge.description ?? "")
    }
}
