import SwiftUI

/// The BookMaster tab's opening — the reading year, bound as a book: its cover and title page, with the year's figures
/// beside it, and its contents — a chapter for each of the tab's pages, numbered as a book's front matter numbers them
/// and saying what lies on each. Choosing a chapter opens it.
struct BMContentsPage: View {
    @State private var overview: BMOverview?
    private let bookMaster = BookMaster.shared

    private var chapters: [(page: BMPage, deck: String)] {
        [
            (.today, "What you are reading today, and what comes next."),
            (.shelf, "Every book you keep — want to read, reading, read, set aside."),
            (.together, "The other reader, what they suggest, and what they are reading."),
            (.progress, "Your level, your figures, your goals and your badges."),
            (.find, "Search the catalogues, or scan a barcode."),
            (.series, "The series you are part-way through, in order."),
            (.wrapped, "A year in books, month by month."),
            (.profile, "Your name, the quotes you keep, and your library’s export."),
        ]
    }

    var body: some View {
        let year = Calendar.current.component(.year, from: Date())
        let name = bookMaster.user?.displayName ?? bookMaster.user?.username
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                frontispiece(year: year, name: name)
                contents
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .ptReadableWidth()
        }
        .ptPage()
        .ptSoftScrollEdges()
        .ptDockScroll()
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        if let fresh = try? await bookMaster.fetchOverview() { overview = fresh }
    }

    /// The year book's cover, and its title page beside it: what the year is called, whose it is, and what it holds.
    private func frontispiece(year: Int, name: String?) -> some View {
        HStack(alignment: .top, spacing: 16) {
            BMYearCover(year: year, reader: name)
                .frame(width: 104)
            VStack(alignment: .leading, spacing: 8) {
                PTEyebrow("BookMaster")
                Text("The Reading Year")
                    .font(.ptDisplay(.title))
                    .fixedSize(horizontal: false, vertical: true)
                if let name {
                    Text(name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(2)
                }
                if let overview {
                    Text(figures(overview))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.ptMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Every book, every page and every day you read, kept in one place.")
                    .font(.footnote)
                    .foregroundStyle(Color.ptMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// "24 books · 9,820 pages · 12 days in a row", or what there is to say of it.
    private func figures(_ overview: BMOverview) -> String {
        var parts: [String] = []
        if overview.booksThisYear > 0 {
            parts.append("\(overview.booksThisYear) \(overview.booksThisYear == 1 ? "book" : "books")")
        }
        if overview.pagesThisYear > 0 { parts.append("\(BMNumber.grouped(overview.pagesThisYear)) pages") }
        let streak = overview.stats.currentStreak
        if streak > 0 { parts.append(streak == 1 ? "1 day in a row" : "\(streak) days in a row") }
        return parts.isEmpty ? "Nothing read yet this year" : parts.joined(separator: " · ")
    }

    /// The contents: a chapter to the page, numbered as a book's front matter numbers them, each saying what lies on
    /// it — and ruled under.
    private var contents: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Contents").font(.ptDisplay(.title3))
                    Spacer(minLength: 8)
                    Text("Eight chapters").font(.ptFolio(.caption)).foregroundStyle(Color.ptMuted)
                }
                BMRule()
            }
            .padding(.bottom, 2)
            ForEach(chapters.indices, id: \.self) { index in
                let chapter = chapters[index]
                NavigationLink(value: BMDestination.chapter(chapter.page)) {
                    HStack(alignment: .top, spacing: 14) {
                        Text(BMChapter.roman(index + 1))
                            .font(.ptSerif(.title3))
                            .foregroundStyle(Color.ptAccent)
                            .frame(width: 30, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(chapter.page.title).font(.ptDisplay(.title3))
                            Text(chapter.deck)
                                .font(.footnote)
                                .foregroundStyle(Color.ptMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.ptMuted.opacity(0.7))
                            .padding(.top, 5)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Chapter \(BMChapter.roman(index + 1)), \(chapter.page.title)")
                .accessibilityHint(chapter.deck)
                BMRule()
            }
        }
    }
}
