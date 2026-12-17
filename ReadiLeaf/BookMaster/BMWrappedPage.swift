import SwiftUI

/// Wrapped — the year in books, drawn here: what was read, the marks of the year (the longest book, the fastest, the
/// longest sitting, the first and the last), the favourite genre and day, and the year month by month.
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
        BMPageScroll(refresh: load) {
            Menu {
                Picker("Year", selection: $year) {
                    ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(String(year)).font(.headline)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .ptChip(false)
            }
            .accessibilityLabel("Year")
            .accessibilityValue(String(year))
            if let wrapped, wrapped.year == year {
                hero(wrapped)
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

    private func load() async {
        do {
            wrapped = try await bookMaster.fetchWrapped(year: year)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func hero(_ w: BMWrapped) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PTEyebrow("Your \(String(w.year)) in books", colour: .white.opacity(0.92))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(w.booksRead)").font(.ptFigure(.largeTitle))
                Text(w.booksRead == 1 ? "book" : "books").font(.headline).foregroundStyle(.white.opacity(0.9))
            }
            Text("\(BMNumber.grouped(w.pagesRead)) pages in \(BMNumber.grouped(w.sessions)) sittings")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .ptHero(cornerRadius: 26)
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
            VStack(alignment: .leading, spacing: 10) {
                PTRunningHead(title: "The year’s marks", folio: nil)
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 12) {
                        PTIconTile(systemImage: line.symbol, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.title).font(.caption).foregroundStyle(Color.ptMuted)
                            Text(line.mark.title).font(.subheadline.weight(.semibold))
                            if let detail = line.mark.detail {
                                Text(detail).font(.caption).foregroundStyle(Color.ptMuted)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .ptCard(cornerRadius: 16)
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: 10) {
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
        return VStack(alignment: .leading, spacing: 10) {
            PTRunningHead(title: "Month by month", folio: nil)
            VStack(alignment: .leading, spacing: 8) {
                BMBars(values: all.map { Double($0.pages) }, labels: letters, height: 100)
                if let busiest, busiest.pages > 0 {
                    Text("Most pages in \(BMNumber.month(busiest.month)): \(BMNumber.grouped(busiest.pages))")
                        .font(.caption)
                        .foregroundStyle(Color.ptMuted)
                }
            }
            .padding(14)
            .ptCard(cornerRadius: 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(all.map { "\(BMNumber.month($0.month)): \($0.pages) pages" }.joined(separator: ", "))
        }
    }
}
