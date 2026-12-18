import SwiftUI

/// A page's room: a scroll of sections on the poured paper, pulled to refresh.
struct BMPageScroll<Content: View>: View {
    let refresh: () async -> Void
    @ViewBuilder let content: () -> Content

    init(refresh: @escaping () async -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.refresh = refresh
        self.content = content
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                content()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .ptReadableWidth()
        }
        .ptPage()
        .ptSoftScrollEdges()
        .ptDockScroll()
        .refreshable { await refresh() }
    }
}

/// A book's jacket at a given width, bound as a book (`ptBound`): its art, or its title in cloth when none answers.
struct BMCover: View {
    let urls: [URL]
    let title: String
    var author: String?
    var width: CGFloat = 46

    var body: some View {
        RemoteCover(urls: urls, jacket: (title, author ?? ""))
            .frame(width: width, height: width * 1.5)
            .ptBound(pages: false)
            .accessibilityHidden(true)
    }
}

/// Five stars. With `onRate`, each is a button (the one already given clears it) and VoiceOver can adjust it.
struct BMStars: View {
    let rating: Int?
    var size: CGFloat = 15
    var onRate: ((Int?) -> Void)? = nil

    var body: some View {
        HStack(spacing: size * 0.25) {
            ForEach(1...5, id: \.self) { n in
                star(n)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(rating.map { $0 == 1 ? "1 star" : "\($0) stars" } ?? "Not rated")
        .accessibilityAdjustableAction { direction in
            guard let onRate else { return }
            let now = rating ?? 0
            switch direction {
            case .increment: onRate(min(5, now + 1))
            case .decrement: onRate(now <= 1 ? nil : now - 1)
            @unknown default: break
            }
        }
    }

    @ViewBuilder
    private func star(_ n: Int) -> some View {
        let filled = n <= (rating ?? 0)
        let image = Image(systemName: filled ? "star.fill" : "star")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(filled ? Color.ptAccent : Color.ptMuted)
        if let onRate {
            Button { onRate(rating == n ? nil : n) } label: { image.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            image
        }
    }
}

/// Where a book stands, as a small capsule.
struct BMStatusBadge: View {
    let status: String

    var body: some View {
        Text(BMShelf.label(forStatus: status))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.ptRaised, in: Capsule())
    }
}

/// What a page says while it waits for its first answer.
struct BMLoading: View {
    var body: some View {
        ProgressView()
            .controlSize(.large)
            .frame(maxWidth: .infinity, minHeight: 220)
    }
}

/// A read that failed: what BookMaster said, and the way to ask again.
struct BMFailure: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title2)
                .foregroundStyle(Color.ptMuted)
            Text("Couldn’t Reach BookMaster")
                .font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.ptMuted)
                .multilineTextAlignment(.center)
            Button("Try Again", action: retry)
                .ptButtonStyle(prominent: true)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .ptCard(cornerRadius: 20)
    }
}

/// One figure on a card: a word over a number.
struct BMFigure: View {
    let title: String
    let value: String
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.ptAccent)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)
                    .lineLimit(1)
            }
            Text(value)
                .font(.ptFolio(.title3))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .ptCard(cornerRadius: 16)
        .accessibilityElement(children: .combine)
    }
}

/// A goal on a card: what it is, how far, and a bar to its target.
struct BMGoalCard: View {
    let goal: BMGoal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(goal.title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                if goal.met {
                    Label("Done", systemImage: "checkmark.seal.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Color.ptAccent)
                }
                Text("\(Int((goal.progress * 100).rounded()))%")
                    .font(.ptFolio(.caption))
                    .foregroundStyle(Color.ptMuted)
            }
            PTRibbon(fraction: goal.progress)
            Text(goal.figure)
                .font(.caption)
                .foregroundStyle(Color.ptMuted)
        }
        .padding(14)
        .ptCard(cornerRadius: 18)
        .accessibilityElement(children: .combine)
    }
}

/// Bars for a run of days or months: tallest the most, an empty one a stub.
struct BMBars: View {
    let values: [Double]
    let labels: [String]
    var height: CGFloat = 84

    var body: some View {
        let most = values.max() ?? 0
        HStack(alignment: .bottom, spacing: values.count > 20 ? 2 : 5) {
            ForEach(values.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(values[i] > 0 ? Color.ptAccent : Color.ptRaised)
                        .frame(height: most > 0 ? max(4, height * values[i] / most) : 4)
                    Text(labels.indices.contains(i) ? labels[i] : "")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height + 16, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// One row of the shelf: its jacket, title, author, where it stands and how far — and a mark when the book is on
/// this iPhone.
struct BMRowCard: View {
    let row: BMShelfRow
    var onPhone = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BMCover(urls: row.coverURLs, title: row.title, author: row.author, width: 46)
            VStack(alignment: .leading, spacing: 5) {
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let author = row.author, !author.isEmpty {
                    Text(author).font(.caption).foregroundStyle(Color.ptMuted).lineLimit(1)
                }
                HStack(spacing: 6) {
                    BMStatusBadge(status: row.status)
                    if let upNext = row.upNext {
                        Text("Up next \(upNext)").font(.caption2).foregroundStyle(Color.ptMuted)
                    } else if row.status == "read", let rating = row.rating {
                        BMStars(rating: rating, size: 10)
                    } else if let percent = BMPercent.label(BMPercent.through(currentPage: nil, totalPages: nil,
                                                                            percent: row.percent, audio: row.isAudio)) {
                        Text(percent)
                            .font(.ptFolio(.caption2))
                            .foregroundStyle(Color.ptMuted)
                    }
                }
            }
            Spacer(minLength: 0)
            if onPhone {
                Image(systemName: row.isAudio ? "headphones" : "iphone")
                    .font(.caption)
                    .foregroundStyle(Color.ptMuted)
                    .accessibilityLabel("On this iPhone")
            }
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.ptMuted.opacity(0.7))
                .accessibilityHidden(true)
        }
        .padding(12)
        .ptCard(cornerRadius: 16)
        .contentShape(Rectangle())
    }
}

/// A run of word chips that wraps onto as many lines as it needs.
struct BMChips: View {
    let words: [String]
    var action: ((String) -> Void)? = nil

    var body: some View {
        BMFlow(spacing: 8) {
            ForEach(words, id: \.self) { word in
                if let action {
                    Button { action(word) } label: { Text(word).font(.footnote.weight(.medium)).ptChip(false) }
                        .buttonStyle(.plain)
                } else {
                    Text(word).font(.footnote.weight(.medium)).ptChip(false)
                }
            }
        }
    }
}

/// Lays its children out left to right, starting a new line when one would run past the edge.
struct BMFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: width.isFinite ? width : widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += line + spacing
                line = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

/// The shelf's rows matched to the library's books, worked out when either changes rather than on every redraw: the
/// key is cheap to build, the match is not.
struct BMShelfMatchKey: Hashable {
    var rows: [String]
    var books: [String]

    init(rows: [BMShelfRow], books: [Book]) {
        self.rows = rows.map { "\($0.userBookId)|\($0.title)|\($0.author ?? "")|\($0.isbn ?? "")" }
        self.books = books.map { "\($0.id)|\($0.bookmasterId ?? "")|\($0.title)|\($0.author)" }
    }
}

extension BookMaster {
    /// A write a page made, its failure said once in the app's banner rather than lost.
    func attempt(_ work: @escaping @MainActor () async throws -> Void) {
        Task { @MainActor in
            do { try await work() } catch { notice = error.localizedDescription }
        }
    }

    /// A shelf row moved to another status from a native page: through the library book when this iPhone has it
    /// (`moveToShelf` keeps the book's own fields with it, and forgets its place for Want to read), else the row alone.
    func setStatus(_ status: BMShelfStatus, pin: String, book: Book?, library: LibraryStore) {
        if let book {
            moveToShelf(status, bookID: book.id, library: library)
        } else {
            attempt { try await self.shelve(pin: pin, status: status) }
        }
    }

    /// Stars given, or taken back (nil), on the row and on this iPhone's copy.
    func rate(_ rating: Int?, pin: String, book: Book?, library: LibraryStore) {
        attempt {
            try await self.shelve(pin: pin, rating: .some(rating))
            if let book { library.updateBookMaster(book.id) { $0.bmRating = rating } }
        }
    }

    /// Off the shelf on BookMaster. This iPhone's copy stays a book of the library, no longer pinned to the row.
    func unshelve(pin: String, book: Book?, library: LibraryStore) {
        attempt {
            try await self.shelve(pin: pin, unshelve: true)
            guard let book else { return }
            library.updateBookMaster(book.id) { b in
                b.bookmasterId = nil
                b.bmStatus = nil
                b.bmRating = nil
                b.bmRemotePercent = nil
                b.bmUpNext = nil
            }
        }
    }

    /// The row put on Up next (at the end), or taken off it.
    func toggleUpNext(pin: String, book: Book?, library: LibraryStore) {
        let ids = BMToday.upNext(shelfRows).map(\.userBookId)
        let queued = !ids.contains(pin)
        let next = queued ? BMUpNext.adding(pin, to: ids) : ids.filter { $0 != pin }
        attempt {
            try await self.setUpNext(next)
            if let book { library.updateBookMaster(book.id) { $0.bmUpNext = queued } }
        }
    }

    /// The row moved one place earlier (`-1`) or later (`1`) on Up next.
    func moveUpNext(pin: String, by step: Int) {
        let ids = BMToday.upNext(shelfRows).map(\.userBookId)
        guard let from = ids.firstIndex(of: pin) else { return }
        let to = step < 0 ? from - 1 : from + 2
        guard to >= 0, to <= ids.count else { return }
        attempt { try await self.setUpNext(BMUpNext.moved(ids, from: from, to: to)) }
    }
}

/// What a shelf row's hold menu offers: read it here, where it stands, Up next, and taking it off the shelf. The same
/// on the shelf, Today and a book's page.
struct BMRowMenu: View {
    let row: BMShelfRow
    let book: Book?
    let onRemove: () -> Void
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    private let bookMaster = BookMaster.shared

    var body: some View {
        if let book {
            Button { router.open(book, library: library) } label: {
                Label(book.isAudio ? "Listen on iPhone" : "Read on iPhone", systemImage: book.isAudio ? "headphones" : "book")
            }
        }
        Menu {
            ForEach(BMShelfStatus.allCases) { status in
                Button {
                    bookMaster.setStatus(status, pin: row.userBookId, book: book, library: library)
                } label: {
                    if row.status == status.rawValue {
                        Label(status.label, systemImage: "checkmark")
                    } else {
                        Text(status.label)
                    }
                }
            }
        } label: {
            Label("Status", systemImage: "bookmark")
        }
        if row.status != "reading" {
            Button { bookMaster.toggleUpNext(pin: row.userBookId, book: book, library: library) } label: {
                if row.upNext != nil {
                    Label("Take Off Up Next", systemImage: "text.badge.minus")
                } else {
                    Label("Add to Up Next", systemImage: "text.badge.plus")
                }
            }
        }
        if let place = row.upNext {
            if place > 1 {
                Button { bookMaster.moveUpNext(pin: row.userBookId, by: -1) } label: {
                    Label("Move Earlier", systemImage: "arrow.up")
                }
            }
            if place < BMToday.upNext(bookMaster.shelfRows).count {
                Button { bookMaster.moveUpNext(pin: row.userBookId, by: 1) } label: {
                    Label("Move Later", systemImage: "arrow.down")
                }
            }
        }
        Divider()
        Button(role: .destructive, action: onRemove) {
            Label("Remove from Shelf…", systemImage: "trash")
        }
    }
}

/// Asks before a row comes off the shelf. Attached to the row's own view (iOS 26 draws a dialog as a popover over the
/// view it is on), shown while `removing` is this row.
struct BMRemoveDialog: ViewModifier {
    let row: BMShelfRow
    let book: Book?
    @Binding var removing: String?
    @EnvironmentObject private var library: LibraryStore

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Remove “\(row.title)” from your BookMaster shelf?",
            isPresented: Binding(get: { removing == row.userBookId }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove from Shelf", role: .destructive) {
                BookMaster.shared.unshelve(pin: row.userBookId, book: book, library: library)
                removing = nil
            }
        } message: {
            Text(book == nil ? "It comes off your shelf on BookMaster too."
                             : "It comes off your shelf on BookMaster; the book stays in your library on this iPhone.")
        }
    }
}
