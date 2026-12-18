import SwiftUI

/// The BookMaster tab is the reader's reading year, bound as a book: not a dashboard of stacked lists but an almanac,
/// a page at a time. Every page is drawn from these pieces — the running head, the masthead, the sections ruled by
/// hairlines rather than boxed in cards — and the tab's root is the year book's cover and its contents.

/// A hairline across the page: the rule a head, a figure or an entry is set under, as an almanac's tables are ruled.
struct BMRule: View {
    var body: some View {
        Rectangle()
            .fill(Color.ptHairline)
            .frame(height: 0.6)
            .accessibilityHidden(true)
    }
}

/// The running head of an almanac page: what page this is — the chapter and its numeral, or the page above it — and
/// the year at the far end, over a rule.
struct BMRunningHead: View {
    /// The chapter this page is, when it is one of the reading year's own pages.
    var chapter: BMPage? = nil
    /// What the head says when the page is not a chapter's: the page above this one (a book's Shelf, a series' Series).
    var above: String? = nil

    var body: some View {
        let year = String(Calendar.current.component(.year, from: Date()))
        let lead: String = {
            if let chapter {
                return "Chapter \(BMChapter.roman(BMChapter.number(of: chapter))) · \(chapter.title)"
            }
            return above ?? "BookMaster"
        }()
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(lead)
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.1)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.ptAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Text(year)
                    .font(.ptFolio(.caption2))
                    .foregroundStyle(Color.ptMuted)
            }
            BMRule()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lead)
        .accessibilityValue(year)
    }
}

/// The masthead of an almanac page: what the page is called, in the display serif, one line under that says what it
/// holds, and a figure at the far end where the page counts something.
struct BMMasthead: View {
    let title: String
    var deck: String? = nil
    var folio: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(.ptDisplay(.largeTitle))
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let folio {
                    Text(folio)
                        .font(.ptFolio(.caption))
                        .foregroundStyle(Color.ptMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            if let deck, !deck.isEmpty {
                Text(deck)
                    .font(.subheadline)
                    .foregroundStyle(Color.ptMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A section of an almanac page: its title in the display serif, a figure or a way on at the far end, over a rule —
/// and what it holds below, ruled by hairlines rather than stacked as cards.
struct BMSection<Content: View, Action: View>: View {
    let title: String
    var folio: String? = nil
    @ViewBuilder let action: () -> Action
    @ViewBuilder let content: () -> Content

    init(title: String, folio: String? = nil, @ViewBuilder action: @escaping () -> Action,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.folio = folio
        self.action = action
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(title)
                        .font(.ptDisplay(.title3))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if let folio {
                        Text(folio)
                            .font(.ptFolio(.caption))
                            .foregroundStyle(Color.ptMuted)
                            .lineLimit(1)
                    }
                    action()
                }
                BMRule()
            }
            content()
        }
    }
}

extension BMSection where Action == EmptyView {
    init(title: String, folio: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, folio: folio, action: { EmptyView() }, content: content)
    }
}

/// The year book's cover: the reader's reading year bound as a book — the poured leaf green, a ruled frame, "A Reading
/// Year" over the year in the display serif, and the reader's name under it. The one loud thing on the tab's contents.
struct BMYearCover: View {
    let year: Int
    var reader: String?

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            ZStack {
                LinearGradient.ptHero
                // the board's light, as every cover's: a breath from the top leading corner, a shade at the foot
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.10), location: 0),
                    .init(color: .clear, location: 0.38),
                    .init(color: .clear, location: 0.7),
                    .init(color: .black.opacity(0.16), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
                RoundedRectangle(cornerRadius: max(1, w * 0.02), style: .continuous)
                    .strokeBorder(.white.opacity(0.26), lineWidth: max(0.6, w * 0.007))
                    .padding(w * 0.075)
                VStack(spacing: w * 0.045) {
                    Text("A Reading Year")
                        .font(.system(size: max(7, w * 0.07), weight: .semibold))
                        .tracking(w * 0.012)
                        .textCase(.uppercase)
                    Text(verbatim: String(year))
                        .font(.system(size: w * 0.34, weight: .bold, design: .serif))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    if let reader, !reader.isEmpty {
                        Rectangle()
                            .fill(.white.opacity(0.5))
                            .frame(width: w * 0.2, height: max(0.5, w * 0.008))
                        Text(reader.uppercased())
                            .font(.system(size: max(5.5, w * 0.058), weight: .medium, design: .serif))
                            .tracking(w * 0.008)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .opacity(0.88)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, w * 0.16)
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
        // bound as a book: the spine in the year's deep green, the page block past the fore-edge
        .ptBound(cloth: 0x1C3D1D)
        .accessibilityHidden(true)
    }
}
