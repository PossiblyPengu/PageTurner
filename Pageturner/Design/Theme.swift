import SwiftUI
import UIKit

// The look, in one place — the suite's: **poured**. Pageturner speaks the language BookMaster, Kindred and Quest Log
// speak on the web: warm paper with a wash of the app's colour pooled in its corners; soft, deep cards; one loud
// surface on a screen — the terracotta poured, white ink on it — for the thing you came for; a serif for anything with a
// name; small labels in spaced capitals; the one button that matters filled like a gem. Covers are still the loudest
// thing on a screen that has them. Every screen draws through these helpers, so the app is one piece with the web apps.
// System controls (bars, sheets, menus, glass) stay the system's.

extension Color {
    /// A colour that differs in the dark room. 0xRRGGBB each.
    fileprivate static func soft(light: Int, dark: Int) -> Color {
        Color(UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                           blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
        })
    }

    /// The room a screen sits in: warm paper — never a hard white.
    static let ptPage = soft(light: 0xF8F4ED, dark: 0x131110)
    /// A card laid on it.
    static let ptCard = soft(light: 0xFFFDFA, dark: 0x1E1A17)
    /// A surface resting behind content, a shade in from the room.
    static let ptRaised = soft(light: 0xEFE8DC, dark: 0x2A2421)
    /// The softest line: the edge of a card, a divider — a suggestion, never a drawn rule.
    static let ptHairline = soft(light: 0xE6DCCC, dark: 0x3A322C)
    /// Small supporting text — a count, a chapter's name, a percent: quieter than `.secondary`, and still 4.5:1 or better on
    /// the page, on a card and on a wash of a book's colour. (`.tertiary` is under 2:1 on cream; it is for a chevron.)
    static let ptMuted = soft(light: 0x6B6258, dark: 0xA39B91)

    /// The seal — `Color.ptAccent` in `Glass.swift`, beside the glass it tints — is the app's own colour: an eyebrow, the
    /// filter being shown, a figure reached.

    /// The poured pair: the suite's terracotta hero (BookMaster's `--hero-a` / `--hero-b`), the same in both rooms.
    /// White ink on it is 5:1 at its lightest corner.
    static let ptHeroA = Color(rgb: 0xB05630)
    static let ptHeroB = Color(rgb: 0x682C18)

    /// A gem — a filled button, the shelf being shown, a bar's fill — poured top to bottom: the seal, lit at the top.
    /// `ptOnAccent` ink on it (white in the lit room, near-black in the dark one) is 5:1 or better from end to end.
    static let ptGemTop = soft(light: 0xA9582D, dark: 0xD8996A)
    static let ptGemBottom = soft(light: 0x844220, dark: 0xBC7442)

    /// What a shadow is made of: warm brown in the lit room, plain dark in the other.
    static let ptShadow = soft(light: 0x3A2412, dark: 0x000000)

    /// The other colours, for the tiles on Settings rows. Always a shape or a word, never a paragraph.
    static let ptDenim = soft(light: 0x64809E, dark: 0x9BB6CE)
    static let ptPlum = soft(light: 0x8A7294, dark: 0xB6A0C0)
    static let ptSage = soft(light: 0x748A70, dark: 0xA0B69C)
    static let ptBrick = soft(light: 0xB0675F, dark: 0xD39C95)
}

extension LinearGradient {
    /// The hero: terracotta poured from its light corner (top-leading) to its deep one.
    static var ptHero: LinearGradient {
        LinearGradient(colors: [.ptHeroA, .ptHeroB], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// A gem, lit from above.
    static var ptGem: LinearGradient {
        LinearGradient(colors: [.ptGemTop, .ptGemBottom], startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Type

extension Font {
    /// A book's own name, in a book's face.
    static func ptSerif(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif).weight(weight)
    }

    /// A title — what a screen or a card says at its largest: the display serif, bold (the web apps' Fraunces).
    static func ptDisplay(_ style: Font.TextStyle = .title) -> Font {
        .system(style, design: .serif).weight(.bold)
    }

    /// A big figure — minutes read, books finished, a streak: the display serif, kept in its columns.
    static func ptFigure(_ style: Font.TextStyle = .largeTitle) -> Font {
        .system(style, design: .serif).weight(.bold).monospacedDigit()
    }

    /// Small figures — counts, times, percentages — kept in their columns.
    static func ptFolio(_ style: Font.TextStyle = .caption) -> Font {
        .system(style).weight(.semibold).monospacedDigit()
    }
}

enum PTAppearance {
    /// Serif navigation titles, large and inline — the display face, set once at launch. A bar's *background* is never
    /// touched (the system's glass is the point); only the lettering.
    static func install() {
        // called while the app is being made, on the main thread
        MainActor.assumeIsolated {
            func serif(_ size: CGFloat, _ weight: UIFont.Weight, _ style: UIFont.TextStyle) -> UIFont {
                let base = UIFont.systemFont(ofSize: size, weight: weight)
                let descriptor = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
                return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: size))
            }
            let bar = UINavigationBar.appearance()
            bar.largeTitleTextAttributes = [.font: serif(34, .bold, .largeTitle)]
            bar.titleTextAttributes = [.font: serif(17, .semibold, .headline)]
        }
    }
}

// MARK: - Labels

/// The small label above a title — "CONTINUE READING", "THIS WEEK": the app's colour, bold, in spaced capitals. White
/// on a poured surface. (VoiceOver reads the words as written, not spelt out.)
struct PTEyebrow: View {
    let text: String
    var colour: Color = .ptAccent

    init(_ text: String, colour: Color = .ptAccent) {
        self.text = text
        self.colour = colour
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.5)
            .textCase(.uppercase)
            .foregroundStyle(colour)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The head of a section: its name as an eyebrow — spaced capitals in the app's colour — and a count at the other end
/// of the line.
struct PTRunningHead: View {
    let title: String
    var folio: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.caption.weight(.bold))
                .tracking(1.3)
                .textCase(.uppercase)
                .foregroundStyle(Color.ptAccent)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let folio {
                Text(folio)
                    .font(.ptFolio(.caption))
                    .foregroundStyle(Color.ptMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A book's place: a rounded bar, poured like a gem, that glides to where the reader is — and fills from nothing the
/// first time it shows. On a poured surface it is white on a veil of white.
struct PTRibbon: View {
    let fraction: Double
    var onHero = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        GeometryReader { geo in
            // a width the layout could not settle (a view being measured) is no bar rather than one off the edge
            let width = geo.size.width.isFinite ? geo.size.width : 0
            let f = grown || reduceMotion ? min(max(fraction.isFinite ? fraction : 0, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(onHero ? Color.white.opacity(0.24) : Color.ptRaised)
                Group {
                    if onHero {
                        Capsule().fill(Color.white)
                    } else {
                        Capsule().fill(LinearGradient(colors: [.ptGemTop, .ptGemBottom],
                                                      startPoint: .leading, endPoint: .trailing))
                    }
                }
                .frame(width: max(width * f, f > 0 ? 6 : 0))
                // a place that changes settles into the new one rather than snapping to it
                .ptAnimation(.spring(duration: 0.7, bounce: 0.05), value: f)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
        .onAppear {
            guard !grown else { return }
            if reduceMotion {
                grown = true
            } else {
                withAnimation(.spring(duration: 1.1, bounce: 0.12).delay(0.2)) { grown = true }
            }
        }
    }
}

/// A symbol on a small poured tile — a Settings row, a feature, a card's head. The suite's terracotta by default, or a
/// colour of the book's poured the same way.
struct PTIconTile: View {
    let systemImage: String
    var tint: Color? = nil
    var size: CGFloat = 30

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        return Image(systemName: systemImage)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            // a tile says hello as it shows: its symbol bounces once
            .ptSymbolBounceOnAppear(delay: 0.3)
            .frame(width: size, height: size)
            .background {
                ZStack {
                    if let tint {
                        shape.fill(tint)
                        // the same pour as the hero: lit at the top corner, deep at the bottom one
                        shape.fill(LinearGradient(colors: [.white.opacity(0.16), .black.opacity(0.26)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                    } else {
                        shape.fill(LinearGradient.ptHero)
                    }
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .clear],
                                                      startPoint: .top, endPoint: .center), lineWidth: 0.75)
                }
                .shadow(color: (tint ?? Color.ptHeroB).opacity(0.4), radius: size * 0.22, y: size * 0.14)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// The button that matters on a screen: a capsule poured like a gem, lit along its top edge, with the label in the ink
/// that reads on it. `ptButtonStyle(prominent: true)` is this; `.controlSize(.large)` makes it the larger size.
struct PTGemButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        let large = controlSize == .large || controlSize == .extraLarge
        return configuration.label
            .font((large ? Font.body : Font.subheadline).weight(.semibold))
            .foregroundStyle(Color.ptOnAccent)
            .padding(.horizontal, large ? 24 : 18)
            .padding(.vertical, large ? 15 : 12)
            .background {
                Capsule()
                    .fill(LinearGradient.ptGem)
                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .clear],
                                                                   startPoint: .top, endPoint: .center),
                                                    lineWidth: 1))
                    .shadow(color: Color.ptGemBottom.opacity(isEnabled ? 0.45 : 0), radius: 12, y: 8)
            }
            // light crosses it once as it shows: the one button that matters catches the eye
            .ptGleam(in: Capsule(), tint: .white.opacity(0.34))
            .contentShape(Capsule())
            .saturation(isEnabled ? 1 : 0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.9 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// The button on a poured surface: a white pill, its label in the deep end of the pour.
struct PTHeroButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.ptHeroB)
            .padding(.horizontal, 24)
            .padding(.vertical, 15)
            .background {
                Capsule()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
            }
            // the way back into the book catches the light every few seconds
            .ptGleam(in: Capsule(), tint: Color.ptHeroA.opacity(0.2), every: 5)
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.92 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

// MARK: - Surfaces

/// The loud surface: the suite's terracotta, poured — a glow at its top corner, a shade at the bottom one, a faint ring
/// off its edge, a lit top rim and a long warm shadow. One per screen at most, for the thing you came for. Everything
/// on it is white.
private struct PTHeroSurface: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .foregroundStyle(.white)
            .tint(.white)
            // anything the system draws on it (a menu's label, a progress view, a glass button) takes the dark room's
            // light ink
            .environment(\.colorScheme, .dark)
            .background {
                ZStack {
                    LinearGradient.ptHero
                    RadialGradient(colors: [.white.opacity(0.14), .clear], center: .topTrailing,
                                   startRadius: 0, endRadius: 340)
                    RadialGradient(colors: [.black.opacity(0.24), .clear], center: .bottomLeading,
                                   startRadius: 0, endRadius: 300)
                    PTHeroLight()
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .clear],
                                                           startPoint: .top, endPoint: .center), lineWidth: 1))
                .shadow(color: Color.ptHeroB.opacity(0.5), radius: 30, y: 20)
                .shadow(color: Color.ptHeroB.opacity(0.3), radius: 8, y: 4)
                .accessibilityHidden(true)
            }
            .contentShape(shape)
    }
}

/// The pour's light, alive: a glow wandering about its top corner and the rings off its edges breathing in and out,
/// slowly — the loud surface is never quite still. At rest under Reduce Motion and in Low Power Mode.
///
/// The rings hang in overlays on a clear base, which takes exactly the surface's size: in a ZStack of
/// `.frame(maxWidth: .infinity, maxHeight: .infinity)` frames each frame was at least its 300-pt ring, so a hero
/// shorter than that grew a background taller than itself — poured up under the bar and down over the next heading.
private struct PTHeroLight: View {
    var body: some View {
        Color.clear
            .overlay(alignment: .topTrailing) {
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.16), .clear], center: .center,
                                         startRadius: 0, endRadius: 150))
                    .frame(width: 300, height: 300)
                    .ptDrift(from: CGSize(width: 90, height: -110), to: CGSize(width: -30, height: -30), scale: 1.2, period: 9)
            }
            .overlay(alignment: .topTrailing) {
                Circle()
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 32)
                    .frame(width: 300, height: 300)
                    .ptDrift(from: CGSize(width: 84, height: -84), to: CGSize(width: 66, height: -66), scale: 1.07, period: 11)
            }
            .overlay(alignment: .bottomLeading) {
                Circle()
                    .strokeBorder(Color.white.opacity(0.05), lineWidth: 18)
                    .frame(width: 180, height: 180)
                    .ptDrift(from: CGSize(width: -72, height: 64), to: CGSize(width: -56, height: 48), scale: 1.1, period: 13)
            }
            .allowsHitTesting(false)
    }
}

extension View {
    /// The poured surface (`PTHeroSurface`): the one loud thing on a screen. White ink; buttons on it take
    /// `PTHeroButtonStyle`, a progress bar `PTRibbon(onHero: true)`, a label `PTEyebrow(_, colour: .white)`.
    func ptHero(cornerRadius: CGFloat = 30) -> some View {
        modifier(PTHeroSurface(cornerRadius: cornerRadius))
    }

    /// A card: generous round corners, a warm surface with a hairline edge, a whisper of the book's colour when it is
    /// about one book, and a deep soft shadow — something resting on the page.
    func ptCard(cornerRadius: CGFloat = 24, tint: Color? = nil) -> some View {
        // the radius is a hint: it is brought into the app's soft range, never sharpened
        let radius = min(max(cornerRadius, 16), 30)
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
            .overlay(shape.strokeBorder(Color.ptHairline.opacity(0.75), lineWidth: 0.5).allowsHitTesting(false))
            // the shadow is cast by a copy of the card behind it, so it is not clipped and nothing on the card casts one
            .background {
                shape
                    .fill(Color.ptCard)
                    .shadow(color: Color.ptShadow.opacity(0.05), radius: 2, y: 1)
                    .shadow(color: Color.ptShadow.opacity(0.2), radius: 24, y: 14)
                    .accessibilityHidden(true)
            }
    }

    /// A filter chip: at rest a card-coloured capsule with a hairline edge; the one being shown poured like a gem. Chips
    /// that share a `namespace` pass the gem between them: it slides to the next one shown rather than jumping.
    func ptChip(_ active: Bool, in namespace: Namespace.ID? = nil) -> some View {
        self
            .foregroundStyle(active ? Color.ptOnAccent : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background {
                if active {
                    Capsule()
                        .fill(LinearGradient.ptGem)
                        .shadow(color: Color.ptGemBottom.opacity(0.35), radius: 8, y: 5)
                        .ptMatched("pt-chip-gem", in: namespace)
                } else {
                    Capsule()
                        .fill(Color.ptCard)
                        .overlay(Capsule().strokeBorder(Color.ptHairline, lineWidth: 0.5))
                }
            }
            .contentShape(Capsule())
    }

    /// The room behind a screen: warm paper edge to edge, the app's colour pooled faintly in its corners.
    func ptPage() -> some View {
        background { PTRoom().ignoresSafeArea() }
    }
}

/// The room: warm paper with the seal pooled faintly at its top-leading corner and the pour at the other side.
struct PTRoom: View {
    var body: some View {
        ZStack {
            Color.ptPage
            RadialGradient(colors: [Color.ptAccent.opacity(0.12), .clear], center: .topLeading,
                           startRadius: 0, endRadius: 440)
            RadialGradient(colors: [Color.ptHeroA.opacity(0.06), .clear], center: UnitPoint(x: 1, y: 0.6),
                           startRadius: 0, endRadius: 380)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Lists

/// A `List` on the room: the canvas behind it, the system's grey gone.
struct PTList<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        List { content }
            .scrollContentBackground(.hidden)
            .background(PTRoom().ignoresSafeArea())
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
            .background(PTRoom().ignoresSafeArea())
            .listRowSeparatorTint(Color.ptHairline)
            .listRowBackground(Color.clear)
    }
}
