import SwiftUI

/// How the library lays its books out: a wall of covers, one book per line, or a bookcase of spines.
enum LibraryLayout: String, CaseIterable, Identifiable {
    case covers, list, bookcase

    var id: String { rawValue }

    var label: String {
        switch self {
        case .covers: return "Covers"
        case .list: return "List"
        case .bookcase: return "Bookcase"
        }
    }

    var symbol: String {
        switch self {
        case .covers: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .bookcase: return "books.vertical"
        }
    }
}

/// The marks a spine carries at its head and whether it wears the bloom, worked out once so the spine's view is only
/// drawing. The same short marks the cover has, drawn small in the spine's ink: headphones for an audiobook, a cloud
/// for a book in Google Drive, a quiet archive box for one whose file was removed, a quiet closed book for one set aside.
struct SpineMarks: Equatable {
    /// Symbol names, in the order they sit down the head of the spine: `headphones`, `cloud`, `archivebox`, `book.closed`.
    var symbols: [String] = []
    /// Whether the book is finished or listened through: the small white bloom at the spine's foot.
    var finished = false

    init(book: Book, inCloud: Bool, removed: Bool) {
        if book.isAudio { symbols.append("headphones") }
        if inCloud { symbols.append("cloud") }
        if removed { symbols.append("archivebox") }
        if book.setAside { symbols.append("book.closed") }
        finished = (book.progression ?? 0) >= BulkStatus.finishedMargin
    }
}

/// One book standing on a bookcase shelf: its spine in the cover's most prominent colour, the title and author
/// running down it, rolled at its sides as a bound spine is — with the book's marks at its head, and the white bloom
/// at its foot when the book is finished.
struct BookSpine: View {
    let book: Book
    /// The spine's colour (0xRRGGBB): the cover's most prominent colour, or its jacket's cloth.
    let tone: Int
    let width: CGFloat
    let height: CGFloat
    /// Still in Google Drive, not on the phone.
    var inCloud = false
    /// Its file was removed to free the space: a quiet archive-box mark.
    var removed = false
    var selected = false

    private var byline: String {
        book.author.isEmpty ? (book.series ?? "") : book.author
    }

    private var ink: Color { Self.ink(for: tone) }

    private var marks: SpineMarks { SpineMarks(book: book, inCloud: inCloud, removed: removed) }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let marks = marks
            let markSize = min(10, max(7, w * 0.3))
            // the marks sit at the head, above where the title begins: two a row, so a narrow spine holds four
            let rows = stride(from: 0, to: marks.symbols.count, by: 2).map {
                Array(marks.symbols[$0 ..< min($0 + 2, marks.symbols.count)])
            }
            let head = max(7, w * 0.24)
            let badge = rows.isEmpty ? 0 : CGFloat(rows.count) * markSize + CGFloat(rows.count - 1) * 2
            let bloom = max(10, min(16, w * 0.52))
            let foot = marks.finished ? bloom + max(5, w * 0.18) + 3 : 0
            // the title runs down the spine below the marks and above the bloom, never across either
            let topInset = rows.isEmpty ? 11 : max(11, head + badge + 3)
            let bottomInset = 11 + foot
            let titleWidth = max(0, h - topInset - bottomInset)
            let shift = (topInset - bottomInset) / 2
            let titleSize = max(9, min(13, w * 0.46))
            let bylineSize = max(7, min(9.5, w * 0.32))
            let radius = min(3, w * 0.1)
            ZStack {
                Color(rgb: tone)
                // the spine's roll: darker where it turns away at either side, a light down it
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.3), location: 0),
                    .init(color: .white.opacity(0.16), location: 0.3),
                    .init(color: .clear, location: 0.55),
                    .init(color: .black.opacity(0.24), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
                // a breath of light at the head, a shade at the foot
                LinearGradient(colors: [.white.opacity(0.08), .clear, .black.opacity(0.12)],
                               startPoint: .top, endPoint: .bottom)
                // the two rules a bound spine carries at its head and foot
                VStack(spacing: 0) {
                    Rectangle().fill(ink.opacity(0.28)).frame(height: 0.8)
                    Spacer(minLength: 0)
                    Rectangle().fill(ink.opacity(0.28)).frame(height: 0.8)
                }
                .padding(.vertical, max(6, w * 0.24))
                .padding(.horizontal, max(4, w * 0.18))
                // title, then the author after it, turned to run down the spine
                HStack(spacing: max(4, w * 0.16)) {
                    Text(book.title)
                        .font(.system(size: titleSize, weight: .semibold, design: .serif))
                        .layoutPriority(1)
                    if !byline.isEmpty {
                        Text(byline.uppercased())
                            .font(.system(size: bylineSize, weight: .medium))
                            .tracking(0.5)
                            .opacity(0.82)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(ink)
                .frame(width: titleWidth, alignment: .center)
                .rotationEffect(.degrees(90))
                .offset(y: shift)
                // the short marks the cover carries, small at the head and in the spine's ink
                if !rows.isEmpty {
                    VStack(spacing: 2) {
                        ForEach(rows.indices, id: \.self) { index in
                            HStack(spacing: 2) {
                                ForEach(rows[index], id: \.self) { symbol in
                                    Image(systemName: symbol)
                                        .font(.system(size: markSize, weight: .semibold))
                                        .foregroundStyle(ink.opacity(symbol == "cloud" ? 0.9 : 0.82))
                                        .frame(width: markSize + 1, height: markSize + 1)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, head)
                }
                // a finished book wears the white bloom at its foot
                if marks.finished {
                    VineBloom(size: bloom)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, max(5, w * 0.18))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(ink.opacity(0.12), lineWidth: 0.5)
            }
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.28), radius: 2.5, x: 1, y: 2)
        .overlay(alignment: .top) {
            if selected { tick.offset(y: -6) }
        }
        .accessibilityHidden(true)
    }

    /// A small tick above the spine while books are being ticked.
    private var tick: some View {
        ZStack {
            Circle().fill(Color.ptAccent)
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .heavy))
                .foregroundStyle(Color.ptOnAccent)
        }
        .frame(width: 15, height: 15)
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
    }

    /// White on a dark spine, near-black on a pale one — the spine's colour is the cover's, so it can be either.
    private static func ink(for tone: Int) -> Color {
        let r = Double((tone >> 16) & 0xFF) / 255
        let g = Double((tone >> 8) & 0xFF) / 255
        let b = Double(tone & 0xFF) / 255
        let lightness = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return lightness > 0.6 ? Color(rgb: 0x241E17) : .white
    }
}

/// The paper board a row of spines stands on: a pale shelf with a lit top edge and a soft shadow beneath.
struct BookcaseShelf: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(LinearGradient(colors: [Color(rgb: 0xF3EADB), Color(rgb: 0xD8C7A9)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(height: 9)
            .overlay(alignment: .top) {
                Rectangle().fill(.white.opacity(0.55)).frame(height: 1).padding(.horizontal, 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(.black.opacity(0.12)).frame(height: 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 3, y: 3)
    }
}

/// A book pulled from the bookcase: its cover, title and author, and the one button that opens it.
struct BookcasePullout: View {
    let book: Book
    let cover: UIImage?
    let action: String
    let symbol: String
    let open: () -> Void

    private var byline: String {
        book.author.isEmpty ? (book.series ?? "") : book.author
    }

    private var spoken: String {
        byline.isEmpty ? book.title : "\(book.title), \(byline)"
    }

    var body: some View {
        HStack(spacing: 14) {
            Button(action: open) {
                HStack(spacing: 12) {
                    BookCoverView(book: book, cover: cover)
                        .frame(width: 58)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(book.title)
                            .font(.ptDisplay(.headline))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if !byline.isEmpty {
                            Text(byline)
                                .font(.caption)
                                .foregroundStyle(Color.ptMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .accessibilityHint("Opens the book")

            Button(action: open) {
                Label(action, systemImage: symbol)
            }
            .ptButtonStyle(prominent: true)
            .accessibilityLabel("\(action) \(book.title)")
        }
        .padding(14)
        .ptCard(cornerRadius: 20)
    }
}
