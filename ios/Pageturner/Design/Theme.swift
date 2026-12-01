import SwiftUI
import UIKit

// The look, in one place: warm paper and ink, as BookMaster draws it (`BookMaster/src/index.css`, the `paper-*` and
// accent ramps), so the app and the web apps read as one suite. Surfaces are paper; titles are serif; a book's colour
// comes from its cover. System controls (bars, sheets, menus, glass) are left to the system.

extension Color {
    /// A colour that differs in the dark room. 0xRRGGBB each.
    fileprivate static func paper(light: Int, dark: Int) -> Color {
        Color(UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                           blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
        })
    }

    /// The page: what screens sit on (BookMaster's `paper-950`).
    static let ptPage = paper(light: 0xF3EEE6, dark: 0x0E0B09)
    /// A card or a cell on the page (`paper-900`).
    static let ptCard = paper(light: 0xFFFEFB, dark: 0x1E1915)
    /// A raised surface: fills, chips at rest, inputs (`paper-800`).
    static let ptRaised = paper(light: 0xEEE8DF, dark: 0x2C2520)
    /// The line round a card or a chip (`paper-700`).
    static let ptHairline = paper(light: 0xE4DACB, dark: 0x3C322B)

    /// The suite's other earthy hues (`denim`, `plum`, `sage`, `brick`): settings icons, tags — never text.
    static let ptDenim = paper(light: 0x4A7094, dark: 0x7EA2C0)
    static let ptPlum = paper(light: 0x7A5C86, dark: 0xA88CB4)
    static let ptSage = paper(light: 0x587A5C, dark: 0x7EA082)
    static let ptBrick = paper(light: 0xB04A42, dark: 0xC6726A)
}

// MARK: - Type

extension Font {
    /// New York, the system serif: a book's title, a big heading. Everything that is a control stays San Francisco.
    static func ptSerif(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif).weight(weight)
    }
}

enum PTAppearance {
    /// Serif navigation titles, large and inline — set once at launch. A bar's *background* is never touched (the system's
    /// glass is the point); only the lettering.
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

// MARK: - Surfaces

extension View {
    /// A card: paper on the page, a hairline round it and a breath of shadow.
    func ptCard(cornerRadius: CGFloat = 18, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background {
                ZStack {
                    shape.fill(Color.ptCard)
                    // a card for one book takes a wash of its colour
                    if let tint { shape.fill(tint.opacity(0.10)) }
                }
            }
            .overlay(shape.strokeBorder(Color.ptHairline, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
    }

    /// The page behind a scrolling screen.
    func ptPage() -> some View {
        background(Color.ptPage.ignoresSafeArea())
    }
}

/// A `List` on the page: paper behind it instead of the system's grey.
struct PTList<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        List { content }
            .scrollContentBackground(.hidden)
            .background(Color.ptPage.ignoresSafeArea())
    }
}

/// A `Form` on the page.
struct PTForm<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        Form { content }
            .scrollContentBackground(.hidden)
            .background(Color.ptPage.ignoresSafeArea())
    }
}
