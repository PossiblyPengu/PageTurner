import SwiftUI
import UIKit

// The one place that knows about Liquid Glass. Everywhere else calls these
// helpers, so there is no `#available` at call sites: iOS 26 gets the real
// glass, earlier systems get the closest plain material.

// MARK: - Colour

extension Color {
    /// The seal: BookMaster's terracotta, the app's one loud colour — the bar under the filter being shown, a figure
    /// reached, a block of a control. The deeper clay in the lit room, the lighter one in the dark.
    static let ptAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xCE / 255, green: 0x8B / 255, blue: 0x55 / 255, alpha: 1)
            : UIColor(red: 0x9C / 255, green: 0x4E / 255, blue: 0x25 / 255, alpha: 1)
    })
}

extension Color {
    /// Text on a ptAccent fill: the page's white on the deep light-mode seal, ink on the lighter dark-mode one
    /// (white on that is only ~3:1).
    static let ptOnAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x14 / 255, green: 0x10 / 255, blue: 0x0C / 255, alpha: 1)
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
    /// other glass — group neighbours in a `PTGlassGroup` instead.
    @ViewBuilder
    func ptGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(Self.glass(tint: tint, interactive: interactive), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    /// Glass in a capsule — the app's floating chrome, soft and rounded.
    func ptGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        ptGlass(in: Capsule(), tint: tint, interactive: interactive)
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

// MARK: - Scrolling and tab bars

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

    /// The tab bar shrinks away as you scroll down and returns on scroll up.
    @ViewBuilder
    func ptMinimizingTabBar() -> some View {
        if #available(iOS 26, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    /// Extend a hero image or tint behind the bars it sits under.
    @ViewBuilder
    func ptBackgroundExtension() -> some View {
        if #available(iOS 26, *) {
            self.backgroundExtensionEffect()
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
