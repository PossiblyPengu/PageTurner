import SwiftUI
import UIKit

// The one place that knows about Liquid Glass. Everywhere else calls these
// helpers, so there is no `#available` at call sites: iOS 26 gets the real
// glass, earlier systems get the closest plain material.

// MARK: - Colour

extension Color {
    /// The seal: the app's leaf green, the one loud colour — the bar under the filter being shown, a figure
    /// reached, a block of a control. The deeper leaf in the lit room, the lighter one in the dark.
    static let ptAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x8A / 255, green: 0xBF / 255, blue: 0x73 / 255, alpha: 1)
            : UIColor(red: 0x3F / 255, green: 0x6B / 255, blue: 0x3A / 255, alpha: 1)
    })
}

extension Color {
    /// Text on a ptAccent fill: the page's white on the deep light-mode seal, ink on the lighter dark-mode one
    /// (white on that is only ~3:1).
    static let ptOnAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x0F / 255, green: 0x14 / 255, blue: 0x0D / 255, alpha: 1)
            : UIColor(red: 0xFF / 255, green: 0xFD / 255, blue: 0xF8 / 255, alpha: 1)
    })
}

extension Color {
    /// 0xRRGGBB.
    init(rgb: Int) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255)
    }
}

// MARK: - Glass behind a floating control

extension View {
    /// Liquid Glass behind a control that floats above content; a thin
    /// material before iOS 26. Never put it on content, and don't stack it on
    /// other glass — group neighbours in a `PTGlassGroup` instead. With no `tint` of its own the glass takes the one
    /// its surroundings set (`ptGlassTint`) — the reader's bars, the book's colour.
    func ptGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(PTGlassSurface(shape: shape, tint: tint, interactive: interactive))
    }

    /// Glass in a capsule — the app's floating chrome, soft and rounded.
    func ptGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        ptGlass(in: Capsule(), tint: tint, interactive: interactive)
    }

    /// The colour every glass control inside takes on, unless it asks for its own: a breath of it, the glass still
    /// glass. The reader's bars take the book's cover colour this way.
    func ptGlassTint(_ tint: Color?) -> some View {
        environment(\.ptGlassTint, tint)
    }
}

private struct PTGlassTintKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    /// The colour glass controls inside take on (`View.ptGlassTint`); nil for plain glass.
    var ptGlassTint: Color? {
        get { self[PTGlassTintKey.self] }
        set { self[PTGlassTintKey.self] = newValue }
    }
}

private struct PTGlassSurface<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.ptGlassTint) private var surroundings

    @ViewBuilder
    func body(content: Content) -> some View {
        let tint = self.tint ?? surroundings.map { $0.opacity(0.28) }
        if #available(iOS 26, *) {
            content.glassEffect(Self.glass(tint: tint, interactive: interactive), in: shape)
        } else {
            content.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.6)) }
                }
            }
        }
    }

    @available(iOS 26, *)
    private static func glass(tint: Color?, interactive: Bool) -> Glass {
        var glass: Glass = .regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
}

/// Neighbouring glass shapes blend and morph together inside one container.
struct PTGlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - Buttons

extension View {
    /// Prominent: the suite's gem (`PTGemButtonStyle` in `Theme.swift`) — the one button that matters on a screen.
    /// Otherwise `.glass` on iOS 26, `.bordered` before.
    @ViewBuilder
    func ptButtonStyle(prominent: Bool = false) -> some View {
        if prominent {
            self.buttonStyle(PTGemButtonStyle())
        } else {
            if #available(iOS 26, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
        }
    }
}

/// A round icon button on glass — the reader's back button, the player's
/// close button. The label is for VoiceOver; the icon is for everyone else.
struct PTIconButton: View {
    let systemImage: String
    let label: String
    var size: CGFloat = 44
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint ?? Color.primary)
        .ptGlass(in: Circle(), interactive: true)
        .accessibilityLabel(label)
    }
}

// MARK: - Scrolling and width

extension View {
    /// Content scrolls softly under the bars rather than hitting a hard edge.
    @ViewBuilder
    func ptSoftScrollEdges() -> some View {
        if #available(iOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
    }

    /// Caps content at a comfortable reading width and centres it — cards and
    /// text stop stretching edge to edge on iPad and in landscape.
    func ptReadableWidth(_ width: CGFloat = 720) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}
