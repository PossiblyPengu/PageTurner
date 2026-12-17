import SwiftUI

/// Today — BookMaster's dashboard, drawn here: a greeting with the streak and the year so far, what is on the go (with
/// the way back into a book this iPhone has), Up next, this year's goals, the other reader, and the latest badges.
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
        BMPageScroll(refresh: { await load(pull: true) }) {
            hero
            onTheGo(BMToday.onTheGo(rows))
            upNext(BMToday.upNext(rows))
            if let overview {
                goals(overview)
                PartnerStrip()
                badges(overview.recentAchievements)
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            }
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

    /// The greeting on the poured surface, with the streak and the year so far.
    private var hero: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = bookMaster.user?.displayName ?? bookMaster.user?.username
        let streak = overview?.stats.currentStreak ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            PTEyebrow(BMToday.greeting(hour: hour) + (name.map { ", \($0)" } ?? ""), colour: .white.opacity(0.92))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(streak == 1 ? "1 day" : "\(streak) days")
                    .font(.ptFigure(.largeTitle))
                Text("in a row")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.9))
            }
            if let overview {
                let year = overview.year.map { String($0) } ?? "this year"
                Text("\(overview.booksThisYear) \(overview.booksThisYear == 1 ? "book" : "books") and \(BMNumber.grouped(overview.pagesThisYear)) pages in \(year)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .ptHero(cornerRadius: 26)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func onTheGo(_ rows: [BMShelfRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PTRunningHead(title: "On the go", folio: rows.isEmpty ? nil : "\(rows.count)")
            if rows.isEmpty {
                Button { router.bmPage = .find } label: {
                    Label("Nothing on the go — find something to read", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .ptCard(cornerRadius: 16)
                }
                .buttonStyle(PressableStyle())
            } else {
                ForEach(rows) { row in
                    readingCard(row, book: onPhone[row.userBookId])
                }
            }
        }
    }

    /// A book being read: its jacket, how far, and Continue when this iPhone has it.
    private func readingCard(_ row: BMShelfRow, book: Book?) -> some View {
        let percent = BMPercent.through(currentPage: nil, totalPages: nil, percent: row.percent, audio: row.isAudio) ?? 0
        return HStack(alignment: .top, spacing: 14) {
            NavigationLink(value: BMDestination.book(.pin(row.userBookId))) {
                HStack(alignment: .top, spacing: 14) {
                    BMCover(urls: row.coverURLs, title: row.title, author: row.author, width: 58)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        if let author = row.author { Text(author).font(.caption).foregroundStyle(Color.ptMuted) }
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
        .padding(14)
        .ptCard(cornerRadius: 20)
        .contextMenu { BMRowMenu(row: row, book: book) { removing = row.userBookId } }
        .modifier(BMRemoveDialog(row: row, book: book, removing: $removing))
    }

    @ViewBuilder
    private func upNext(_ rows: [BMShelfRow]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PTRunningHead(title: "Up next", folio: "\(rows.count)")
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
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PTRunningHead(title: "Goals", folio: nil)
                Button("Progress") { router.bmPage = .progress }
                    .font(.footnote.weight(.semibold))
            }
            if mine.isEmpty {
                Button { router.bmPage = .progress } label: {
                    Label("Set a reading goal for the year", systemImage: "target")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .ptCard(cornerRadius: 16)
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
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    PTRunningHead(title: "Latest badges", folio: nil)
                    NavigationLink(value: BMDestination.badges) { Text("All").font(.footnote.weight(.semibold)) }
                }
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

/// A badge as a tile: its emoji, its name, and how far along when it is not earned yet.
struct BMBadgeTile: View {
    let badge: BMBadge

    var body: some View {
        VStack(spacing: 6) {
            Text(badge.icon)
                .font(.system(size: 30))
                .grayscale(badge.earned ? 0 : 1)
                .opacity(badge.earned ? 1 : 0.45)
            Text(badge.name)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if !badge.earned {
                PTRibbon(fraction: badge.progress)
                    .frame(width: 60)
            } else if let day = BMNumber.day(badge.earnedAt) {
                Text(day).font(.system(size: 10)).foregroundStyle(Color.ptMuted)
            }
        }
        .frame(width: 96, height: 112)
        .padding(.horizontal, 4)
        .ptCard(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(badge.name), \(badge.earned ? "earned" : "\(Int((badge.progress * 100).rounded()))% of the way")")
        .accessibilityHint(badge.description ?? "")
    }
}
