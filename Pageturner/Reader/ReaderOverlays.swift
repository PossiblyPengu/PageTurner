import SwiftUI

/// Night Light's layer: a soft tint of the theme's terracotta (warmth) and a lowering (dim) over the page view alone —
/// under every control and sheet. Nothing shows unless the reader turned Night Light on (`NightLight`).
struct ReaderVeil: View {
    let nightLight: Bool
    let warmth: Double
    let dim: Double

    var body: some View {
        ZStack {
            if nightLight {
                let warm = NightLight.tint(warmth: warmth)
                if warm > 0 {
                    // the theme's terracotta, multiplied over the page — never a colour of its own
                    Color.ptAccent.opacity(warm).blendMode(.multiply)
                }
                let shade = NightLight.shade(dim: dim)
                if shade > 0 {
                    Color.black.opacity(shade)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The reading ruler: everything but a band of a few lines is dimmed, and a handle at the edge moves the band.
struct ReadingRuler: View {
    @Binding var y: Double
    private let band: CGFloat = 104

    var body: some View {
        GeometryReader { geo in
            let height = max(geo.size.height, 1)
            let center = CGFloat(min(max(y, 0.08), 0.92)) * height
            ZStack {
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: geo.size))
                    p.addRect(CGRect(x: 0, y: center - band / 2, width: geo.size.width, height: band))
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 60)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    .contentShape(Rectangle().inset(by: -8))
                    .position(x: geo.size.width - 22, y: center)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("ruler"))
                            .onChanged { value in
                                y = Double(min(max(value.location.y / height, 0.08), 0.92))
                            }
                    )
                    .accessibilityLabel("Reading ruler")
                    .accessibilityHint("Drag to move it")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: y = min(y + 0.05, 0.92)
                        case .decrement: y = max(y - 0.05, 0.08)
                        @unknown default: break
                        }
                    }
            }
            .coordinateSpace(name: "ruler")
        }
        .ignoresSafeArea()
    }
}
