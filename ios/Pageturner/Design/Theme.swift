import SwiftUI
import UIKit

// The look, in one place: **calm**. Soft shapes, warm quiet colours, and movement that settles rather than snaps.
// The covers are the loud thing on a screen; everything the app draws around them stays quiet — rounded generously (a
// corner is never sharp, a line is never hard), and spacing is room rather than rules. Colours are the book's, softened
// into washes. Every screen draws through these helpers, so the app feels one way from end to end. System controls
// (bars, sheets, menus, glass) stay the system's.

extension Color {
    /// A colour that differs in the dark room. 0xRRGGBB each.
    fileprivate static func soft(light: Int, dark: Int) -> Color {
        Color(UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                           blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
        })
    }

    /// The room a screen sits in: warm, quiet paper — never a hard white.
    static let ptPage = soft(light: 0xF8F4ED, dark: 0x131110)
    /// A card laid gently on it.
    static let ptCard = soft(light: 0xFFFDFA, dark: 0x1C1917)
    /// A surface resting behind content, a shade in from the room.
    static let ptRaised = soft(light: 0xEFE8DC, dark: 0x272220)
    /// The softest line: a suggestion of an edge, never a drawn rule.
    static let ptHairline = soft(light: 0xE6DCCC, dark: 0x352E28)
    /// Small supporting text — a count, a chapter's name, a percent: quieter than `.secondary`, and still 4.5:1 or better on
    /// the page, on a card and on a wash of a book's colour. (`.tertiary` is under 2:1 on cream; it is for a chevron.)
    static let ptMuted = soft(light: 0x6B6258, dark: 0xA39B91)

    /// The seal — `Color.ptAccent` in `Glass.swift`, beside the glass it tints — is the one colour that is not the
    /// book's: a small figure, the filter being shown, a button's fill.

    /// A book's other colours: soft, washed, for tags and Settings rows. Always a shape or a word, never a paragraph.
    static let ptBrass = soft(light: 0x9C7A46, dark: 0xD0B183)
    static let ptVerdigris = soft(light: 0x5E7F74, dark: 0x93B3A8)
    static let ptDenim = soft(light: 0x64809E, dark: 0x9BB6CE)
    static let ptPlum = soft(light: 0x8A7294, dark: 0xB6A0C0)
    static let ptSage = soft(light: 0x748A70, dark: 0xA0B69C)
    static let ptBrick = soft(light: 0xB0675F, dark: 0xD39C95)
}

// MARK: - Type

extension Font {
    /// A book's own name, in a book's face: calm serif, and never heavier than the page it is on.
    static func ptSerif(_ style: Font.TextStyle, weight: Font.Weight = .medium) -> Font {
        .system(style, design: .serif).weight(weight)
    }

    /// A title, soft and round: what a screen says at its largest, in the rounded face the rest of the app uses.
    static func ptDisplay(_ style: Font.TextStyle = .title) -> Font {
        .system(style, design: .rounded).weight(.semibold)
    }

    /// Figures — counts, times, percentages — rounded, and kept in their columns.
    static func ptFolio(_ style: Font.TextStyle = .caption) -> Font {
        .system(style, design: .rounded).weight(.medium).monospacedDigit()
    }
}

enum PTAppearance {
    /// Rounded navigation titles, large and inline — set once at launch. A bar's *background* is never touched (the
    /// system's glass is the point); only the lettering.
    static func install() {
        // called while the app is being made, on the main thread
        MainActor.assumeIsolated {
            func rounded(_ size: CGFloat, _ weight: UIFont.Weight, _ style: UIFont.TextStyle) -> UIFont {
                let base = UIFont.systemFont(ofSize: size, weight: weight)
                let descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
                return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: size))
            }
            let bar = UINavigationBar.appearance()
            bar.largeTitleTextAttributes = [.font: rounded(33, .semibold, .largeTitle)]
            bar.titleTextAttributes = [.font: rounded(17, .semibold, .headline)]
        }
    }
}

// MARK: - The soft pieces of a screen

/// A corner of a screen: a small soft dot, then a quiet word — "· Also reading" — and a count at the other end of the
/// line. Nothing drawn above it, nothing tracked, nothing in capitals.
struct PTRunningHead: View {
    let title: String
    var folio: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(Color.ptAccent.opacity(0.45))
                .frame(width: 6, height: 6)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let folio {
                Text(folio)
                    .font(.ptFolio(.caption2))
                    .foregroundStyle(Color.ptMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The softest divider: a hairline that suggests an edge without drawing one.
struct PTRule: View {
    var body: some View {
        Capsule()
            .fill(Color.ptHairline.opacity(0.8))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A book's place, as a soft rounded bar that glides to where the reader is — never a hard block jumping there.
struct PTRibbon: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            // a width the layout could not settle (a view being measured) is no bar rather than one off the edge
            let width = geo.size.width.isFinite ? geo.size.width : 0
            let f = min(max(fraction.isFinite ? fraction : 0, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.ptRaised).frame(height: 5)
                Capsule()
                    .fill(Color.ptAccent)
                    .frame(width: max(width * f, f > 0 ? 5 : 0), height: 5)
                    // a place that changes settles into the new one rather than snapping to it
                    .ptAnimation(.spring(duration: 0.7, bounce: 0.05), value: f)
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// A button on a card or on a book's colour: a soft white capsule, the label resting on it.
struct PTSolidButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.black)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(Color.white, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - Surfaces

extension View {
    /// A soft card: generous round corners, a warm surface, a whisper of the book's colour when it is about one book,
    /// and the softest shadow — something resting on the page, never a panel standing on it.
    func ptCard(cornerRadius: CGFloat = 18, tint: Color? = nil) -> some View {
        // the radius is a hint: it is brought into the app's soft range, never sharpened
        let radius = min(max(cornerRadius, 12), 26)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background {
                ZStack {
                    shape.fill(Color.ptCard)
                    // a card about one book takes a wash of that book's colour
                    if let tint { shape.fill(tint.opacity(0.10)) }
                }
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.06), radius: 14, y: 4)
    }

    /// A soft block across the width of a screen: the same rounding and warmth, for a section rather than a card.
    func ptLeaf(tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return self
            .background {
                ZStack {
                    shape.fill(Color.ptCard)
                    if let tint { shape.fill(tint.opacity(0.10)) }
                }
            }
            .clipShape(shape)
    }

    /// A filter, a tab of a screen: the word at rest on nothing, and the one being shown on a soft wash of the seal
    /// with an edge that is a suggestion, not a rule.
    func ptIndexTab(_ active: Bool) -> some View {
        let shape = Capsule()
        return self
            .background(shape.fill(active ? Color.ptAccent.opacity(0.14) : Color.clear))
            .overlay(shape.strokeBorder(Color.ptHairline.opacity(active ? 0.7 : 0.35), lineWidth: 0.5))
    }

    /// The room behind a screen — plain, warm, edge to edge.
    func ptPage() -> some View {
        background { Color.ptPage.ignoresSafeArea() }
    }

    /// A soft wash of a book's colour behind a screen: the room takes that book's light, faintly.
    func ptStage(_ colour: Color) -> some View {
        background {
            ZStack {
                Color.ptPage
                colour.opacity(0.10)
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - Lists

/// A `List` on the room: the canvas behind it, the system's grey gone, and its rows on nothing.
struct PTList<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        List { content }
            .scrollContentBackground(.hidden)
            .background(Color.ptPage.ignoresSafeArea())
            .listRowSeparatorTint(Color.ptHairline)
            .listRowBackground(Color.clear)
    }
}

/// A `Form` on the room.
struct PTForm<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        Form { content }
            .scrollContentBackground(.hidden)
            .background(Color.ptPage.ignoresSafeArea())
            .listRowSeparatorTint(Color.ptHairline)
            .listRowBackground(Color.clear)
    }
}
