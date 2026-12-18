import SwiftUI

/// Wrapped — the year in books, drawn as a page of the almanac: what was read, the year's marks (the longest book, the
/// fastest, the longest sitting, the first and the last), the favourite genre and day, and the year month by month.
struct BMWrappedPage: View {
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var wrapped: BMWrapped?
    @State private var failure: String?
    private let bookMaster = BookMaster.shared

    private var years: [Int] {
        let now = Calendar.current.component(.year, from: Date())
        return Array((now - 5)...now).reversed()
    }

    var body: some View {
        BMPageScroll(chapter: .wrapped, title: "Your year in books",
                     deck: "What you read, month by month, in \(String(year)).", refresh: load) {
            yearPicker
            if let wrapped, wrapped.year == year {
                figures(wrapped)
                marks(wrapped)
                months(wrapped)
            } else if let failure {
                BMFailure(message: failure) { Task { await load() } }
            } else {
                BMLoading()
            }
        }
        .task(id: year) { await load() }
    }

    /// Which year: the last six, newest first.
    private var yearPicker: some View {
        HStack(alignment: .firstTextBaseline) {
            PTEyebrow("Year", colour: .ptMuted)
            Spacer(minLength: 8)
            Menu {
                Picker("Year", selection: $year) {
                    ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(String(year)).font(.ptSerif(.headline))
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .ptChip(false)
            }
            .accessibilityLabel("Year")
            .accessibilityValue(String(year))
        }
    }

    private func load() async {
        do {
            wrapped = try await bookMaster.fetchWrapped(year: year)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    /// The year's figures: books, pages and sittings, as an almanac's table is ruled.
    private func figures(_ w: BMWrapped) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(w.booksRead)").font(.ptFigure(.largeTitle))
                Text(w.booksRead == 1 ? "book" : "books").font(.headline).foregroundStyle(Color.ptMuted)
                Spacer(minLength: 8)
                Text("in \(String(w.year))").font(.ptFolio(.subheadline)).foregroundStyle(Color.ptMuted)
            }
            Text("\(BMNumber.grouped(w.pagesRead)) pages in \(BMNumber.grouped(w.sessions)) sittings")
                .font(.subheadline.weight(.semibold))
            BMRule()
        }
        .accessibilityElement(children: .combine)
    }

    private struct Line: Identifiable {
        var title: String
        var symbol: String
        var mark: BMWrapped.Mark
        var id: String { title }
    }

    @ViewBuilder
    private func marks(_ w: BMWrapped) -> some View {
        let dated = { (mark: BMWrapped.Mark) in BMWrapped.Mark(title: mark.title, detail: BMNumber.day(mark.detail)) }
        let candidates: [(String, String, BMWrapped.Mark?)] = [
            ("Longest book", "book.closed.fill", w.longestBook),
            ("Fastest read", "hare.fill", w.fastestBook),
            ("Longest sitting", "clock.fill", w.longestSitting),
            ("First started", "flag.fill", w.firstStarted.map(dated)),
            ("Last finished", "checkmark.seal.fill", w.lastFinished.map(dated)),
        ]
        let lines = candidates.compactMap { c in c.2.map { Line(title: c.0, symbol: c.1, mark: $0) } }
        let genre = w.topGenre
        let day = w.bestDay
        if !lines.isEmpty || genre != nil || day != nil {
            BMSection(title: "The year’s marks") {
                ForEach(lines) { line in
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 12) {
                            PTIconTile(systemImage: line.symbol, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.title)
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(0.8)
                                    .textCase(.uppercase)
                                    .foregroundStyle(Color.ptMuted)
                                Text(line.mark.title).font(.ptSerif(.headline))
                                if let detail = line.mark.detail {
                                    Text(detail).font(.caption).foregroundStyle(Color.ptMuted)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)
                        BMRule()
                    }
                    .accessibilityElement(children: .combine)
                }
                HStack(alignment: .top, spacing: 12) {
                    if let genre { BMFigure(title: "Favourite genre", value: genre) }
                    if let day { BMFigure(title: "Best day", value: day) }
                }
            }
        }
    }

    private func months(_ w: BMWrapped) -> some View {
        let all = w.allMonths
        let letters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
        let busiest = all.max { $0.pages < $1.pages }
        return BMSection(title: "Month by month") {
            VStack(alignment: .leading, spacing: 8) {
                BMBars(values: all.map { Double($0.pages) }, labels: letters, height: 100)
                if let busiest, busiest.pages > 0 {
                    Text("Most pages in \(BMNumber.month(busiest.month)): \(BMNumber.grouped(busiest.pages))")
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                }
            }
            .padding(.top, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(all.map { "\(BMNumber.month($0.month)): \($0.pages) pages" }.joined(separator: ", "))
        }
    }
}
