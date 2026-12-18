import SwiftUI

// Motion, in one place, so every animation steps aside for Reduce Motion — and everything that moves on its own (a cover
// floating, the pour's light drifting, a gleam crossing a button) also rests in Low Power Mode. A screen asks for motion
// by name here (`ptEntrance`, `ptFloat`, `ptGleam`, `PTCountUp`, `PTConfetti`…) and never writes its own `withAnimation`
// or `#available` for it.

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    func ptAnimation<V: Equatable>(_ animation: Animation = .smooth(duration: 0.3), value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }

    func ptSymbolSwap<V: Equatable>(on value: V) -> some View {
        self.contentTransition(.symbolEffect(.replace)).ptAnimation(.smooth(duration: 0.25), value: value)
    }

    func ptNumberRoll<V: Equatable>(on value: V) -> some View {
        self.contentTransition(.numericText()).ptAnimation(.smooth(duration: 0.3), value: value)
    }
}

/// Whether something may move by itself — not in answer to a touch: not in Low Power Mode, where the app trades polish
/// for battery (Reduce Motion is read from each view's environment).
enum PTMotion {
    static var ambient: Bool { !LowPower.on }
}

/// Covers and cards give a little under a finger, then spring back.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.3), value: configuration.isPressed)
    }
}

// MARK: - Arriving

/// A piece of a screen rising into place the first time it shows — up from a little below, out of a soft blur — after
/// the pieces above it, so a screen fills in from the top rather than appearing at once. Under Reduce Motion it fades.
private struct EntranceModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let delay: Double
    let rise: CGFloat
    @State private var shown = false

    func body(content: Content) -> some View {
        let settled = shown || reduceMotion
        return content
            .opacity(shown ? 1 : 0)
            .scaleEffect(settled ? 1 : 0.97, anchor: .top)
            .offset(y: settled ? 0 : rise)
            .blur(radius: settled ? 0 : 6)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    withAnimation(.easeOut(duration: 0.2)) { shown = true }
                } else {
                    withAnimation(.spring(duration: 0.7, bounce: 0.2).delay(delay)) { shown = true }
                }
            }
    }
}

/// A cover turning to face the reader as its page opens: in from a quarter turn on its spine, settling with a spring.
private struct TiltInModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        let settled = shown || reduceMotion
        return content
            .rotation3DEffect(.degrees(settled ? 0 : -32), axis: (x: 0.15, y: 1, z: 0),
                              anchor: .leading, perspective: 0.55)
            .scaleEffect(settled ? 1 : 0.86)
            .opacity(shown ? 1 : 0)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.spring(duration: 0.9, bounce: 0.28).delay(delay)) { shown = true }
                }
            }
    }
}

/// Something that arrives by a value of its own — a standing book's turn on its spine (`BookSolidView`) — rather than
/// by a modifier: `content` is drawn with `false` and then, with a spring, `true`, once, the first time it shows. Under
/// Reduce Motion it is `true` from the start.
struct PTArrival<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let delay: Double
    @ViewBuilder let content: (_ arrived: Bool) -> Content
    @State private var shown = false

    var body: some View {
        content(shown || reduceMotion)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.spring(duration: 1.1, bounce: 0.22).delay(delay)) { shown = true }
                }
            }
    }
}

/// Things in a scrolling column come up to full size as they come into view and ease away as they leave it.
private struct ScrollRevealModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = reduceMotion
        return content.scrollTransition(axis: .vertical) { view, phase in
            view
                .opacity(phase.isIdentity ? 1 : 0.35)
                .scaleEffect(still || phase.isIdentity ? 1 : 0.88)
                .blur(radius: still || phase.isIdentity ? 0 : 2)
        }
    }
}

extension View {
    /// Rises into place the first time it shows, `order` steps after the screen's first piece.
    func ptEntrance(_ order: Int = 0, step: Double = 0.07, rise: CGFloat = 24) -> some View {
        modifier(EntranceModifier(delay: 0.04 + Double(max(order, 0)) * step, rise: rise))
    }

    /// A cover turning on its spine to face the reader as it shows.
    func ptTiltIn(delay: Double = 0.08) -> some View {
        modifier(TiltInModifier(delay: delay))
    }

    /// Comes up to full size as it scrolls into view, and eases away as it scrolls out.
    func ptScrollReveal() -> some View {
        modifier(ScrollRevealModifier())
    }
}

// MARK: - Moving by itself

/// A book standing on a surface, never quite still: it rises and settles and turns a degree on its spine, slowly.
private struct FloatModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let lift: CGFloat
    let tilt: Double
    let period: Double
    let active: Bool
    /// One end of the float, turned by the task below. Kept as state in a single view tree: switching to a different
    /// tree for "still" tore the book down and built it again on every pause, and its arrival made it vanish first.
    @State private var up = false

    func body(content: Content) -> some View {
        let moving = active && !reduceMotion && PTMotion.ambient
        return content
            .offset(y: moving ? (up ? -lift : lift * 0.35) : 0)
            .rotation3DEffect(.degrees(moving ? (up ? tilt : -tilt) : 0),
                              axis: (x: 0.25, y: 1, z: 0), perspective: 0.5)
            .animation(.easeInOut(duration: moving ? period / 2 : 0.35), value: up)
            .task(id: moving) {
                guard moving else {
                    up = false
                    return
                }
                while !Task.isCancelled {
                    up.toggle()
                    guard !Task.isCancelled else { return }
                    try? await Task.sleep(nanoseconds: UInt64(max(period / 2, 0.1) * 1_000_000_000))
                }
            }
    }
}

/// A band of light crossing a button — once as it shows, or every few seconds for the one that matters on a screen.
private struct GleamModifier<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shape: S
    let tint: Color
    /// Seconds between gleams; nil for once, as it shows.
    let every: Double?
    @State private var fired = 0

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion || !PTMotion.ambient {
            content
        } else {
            content
                .overlay {
                    GeometryReader { geo in
                        band(geo.size)
                    }
                    .clipShape(shape)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .onAppear { fired += 1 }
        }
    }

    @ViewBuilder
    private func band(_ size: CGSize) -> some View {
        let width = max(size.width, 1)
        let light = LinearGradient(colors: [.clear, tint, .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: max(width * 0.45, 24), height: max(size.height, 1) * 2.4)
            .rotationEffect(.degrees(18))
            .position(x: width / 2, y: size.height / 2)
        if let every {
            light.keyframeAnimator(initialValue: -1.0, repeating: true) { view, x in
                view.offset(x: CGFloat(x) * width * 0.85)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-1.0, duration: max(every, 1))
                    CubicKeyframe(1.0, duration: 1.1)
                }
            }
        } else {
            light.keyframeAnimator(initialValue: -1.0, trigger: fired) { view, x in
                view.offset(x: CGFloat(x) * width * 0.85)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-1.0, duration: 0.55)
                    CubicKeyframe(1.0, duration: 1.0)
                }
            }
        }
    }
}

/// Something drifting between two places, slowly and for ever — the light on the pour. Resting at the first place under
/// Reduce Motion and in Low Power Mode.
private struct DriftModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let from: CGSize
    let to: CGSize
    let scale: CGFloat
    let period: Double

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion || !PTMotion.ambient {
            content.offset(from)
        } else {
            content.phaseAnimator([false, true]) { view, there in
                view
                    .scaleEffect(there ? scale : 1)
                    .offset(there ? to : from)
            } animation: { _ in
                .easeInOut(duration: period / 2)
            }
        }
    }
}

extension View {
    /// Rises and settles and turns a degree on its spine, slowly, while `active`.
    func ptFloat(lift: CGFloat = 5, tilt: Double = 2.5, period: Double = 6, active: Bool = true) -> some View {
        modifier(FloatModifier(lift: lift, tilt: tilt, period: period, active: active))
    }

    /// Drifts between two offsets (and two sizes), there and back, over `period` seconds.
    func ptDrift(from: CGSize, to: CGSize, scale: CGFloat = 1, period: Double = 8) -> some View {
        modifier(DriftModifier(from: from, to: to, scale: scale, period: period))
    }

    /// One shape sliding from where it was to where it is now — the gem under the shelf being shown, moving to the next.
    @ViewBuilder
    func ptMatched<ID: Hashable>(_ id: ID, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            self.matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }

    /// A band of light crossing it inside `shape`: once as it shows, or every `every` seconds.
    func ptGleam<S: Shape>(in shape: S, tint: Color = .white.opacity(0.45), every: Double? = nil) -> some View {
        modifier(GleamModifier(shape: shape, tint: tint, every: every))
    }
}

// MARK: - Symbols

private struct SymbolBounce<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: V

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.symbolEffect(.bounce, value: value)
        }
    }
}

/// A symbol that bounces once as it shows.
private struct SymbolBounceOnAppear: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let delay: Double
    @State private var bounced = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content
                .symbolEffect(.bounce, value: bounced)
                .task {
                    try? await Task.sleep(nanoseconds: UInt64(max(delay, 0) * 1_000_000_000))
                    bounced = true
                }
        }
    }
}

/// A symbol that breathes while something is going on — a streak alive, a voice speaking.
private struct SymbolBreathe: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion || !PTMotion.ambient {
            content
        } else {
            if #available(iOS 18.0, *) {
                content.symbolEffect(.breathe, isActive: active)
            } else {
                content.symbolEffect(.pulse, isActive: active)
            }
        }
    }
}

/// A waveform's bars lighting one after another while sound plays.
private struct SymbolPlaying: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion || !PTMotion.ambient {
            content
        } else {
            content.symbolEffect(.variableColor.iterative.reversing, isActive: active)
        }
    }
}

extension View {
    /// The symbols in it bounce each time `value` changes.
    func ptSymbolBounce<V: Equatable>(on value: V) -> some View {
        modifier(SymbolBounce(value: value))
    }

    /// The symbols in it bounce once as it shows.
    func ptSymbolBounceOnAppear(delay: Double = 0.25) -> some View {
        modifier(SymbolBounceOnAppear(delay: delay))
    }

    /// The symbols in it breathe while `active`.
    func ptSymbolBreathe(active: Bool = true) -> some View {
        modifier(SymbolBreathe(active: active))
    }

    /// A waveform symbol's bars light in turn while `active`.
    func ptSymbolPlaying(active: Bool) -> some View {
        modifier(SymbolPlaying(active: active))
    }
}

// MARK: - Figures

/// A figure that counts up to its value the first time it shows, and runs to each new value after — minutes read, a
/// percent, a week. VoiceOver hears the value, never the numbers in between.
struct PTCountUp: View {
    let value: Double
    let format: (Double) -> String
    var delay: Double = 0.15
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    @State private var started = false

    var body: some View {
        PTCountingText(value: started ? shown : (reduceMotion ? value : 0), format: format)
            .accessibilityLabel(format(value))
            .onAppear {
                guard !started else { return }
                started = true
                if reduceMotion {
                    shown = value
                } else {
                    shown = 0
                    withAnimation(.smooth(duration: 1.1).delay(delay)) { shown = value }
                }
            }
            .onChange(of: value) { _, new in
                if reduceMotion {
                    shown = new
                } else {
                    withAnimation(.smooth(duration: 0.6)) { shown = new }
                }
            }
    }
}

/// The text of a figure in motion: SwiftUI hands it every value between the old one and the new.
private struct PTCountingText: View, Animatable {
    var value: Double
    let format: (Double) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(format(value))
    }
}

// MARK: - Celebrating

/// A burst of paper in the suite's colours — a book finished, the day's goal reached. Each change of `trigger` throws
/// one; it falls, turning and fluttering, and is gone in under three seconds. Nothing under Reduce Motion, and it never
/// takes a touch.
struct PTConfetti: View {
    let trigger: Int
    /// Where the paper is thrown from, as a share of the view's size.
    var origin = UnitPoint(x: 0.5, y: 0.3)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?

    fileprivate static let life: TimeInterval = 2.8
    private static let pieces: [PTConfettiPiece] = (0 ..< 72).map { PTConfettiPiece(seed: $0) }
    private static let palette: [Color] = [
        .ptHeroA, .ptGemTop, .ptHeroB, .ptSage, .ptDenim, .ptPlum, .ptBrick, Color(rgb: 0xE4B04A), Color(rgb: 0xF3E3C8),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: start == nil)) { timeline in
            Canvas { context, size in
                guard let start else { return }
                let time = timeline.date.timeIntervalSince(start)
                guard time >= 0, time < Self.life else { return }
                let from = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
                let reach = min(max(size.width, 240), 640)
                for piece in Self.pieces {
                    piece.draw(in: context, at: time, from: from, reach: reach, palette: Self.palette)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { _, _ in fire() }
    }

    private func fire() {
        guard !reduceMotion else { return }
        let now = Date()
        start = now
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64((Self.life + 0.2) * 1_000_000_000))
            if start == now { start = nil }
        }
    }
}

/// One piece of the paper: thrown up and out, slowed by the air, falling at its own pace, turning and flipping.
private struct PTConfettiPiece {
    let angle: Double
    let speed: Double
    let spin: Double
    let flip: Double
    let sway: Double
    let width: CGFloat
    let height: CGFloat
    let colour: Int
    let delay: Double
    let round: Bool

    init(seed: Int) {
        var dice = PTDice(seed: UInt64(seed + 1) &* 0x9E37_79B9)
        angle = -Double.pi / 2 + (dice.next() - 0.5) * 2.3
        speed = 0.45 + dice.next() * 0.8
        spin = (dice.next() - 0.5) * 10
        flip = 1.2 + dice.next() * 2.8
        sway = dice.next() * 6.3
        width = CGFloat(5 + dice.next() * 4)
        height = CGFloat(8 + dice.next() * 7)
        colour = Int(dice.next() * 997)
        delay = dice.next() * 0.14
        round = dice.next() < 0.22
    }

    func draw(in context: GraphicsContext, at time: Double, from origin: CGPoint, reach: CGFloat, palette: [Color]) {
        let t = time - delay
        guard t > 0 else { return }
        // thrown, and slowed by the air: it covers less and less of its throw
        let drag = 1.7
        let thrown = (1 - exp(-drag * t)) / drag
        let velocity = speed * Double(reach) * 1.1
        // and falling no faster than paper falls
        let fall = 170 * (t - thrown)
        let x = Double(origin.x) + cos(angle) * velocity * thrown + sin(t * 3 + sway) * 7
        let y = Double(origin.y) + sin(angle) * velocity * thrown + fall
        var piece = context
        piece.opacity = max(0, min(1, (PTConfetti.life - time) / 0.7))
        piece.translateBy(x: CGFloat(x), y: CGFloat(y))
        piece.rotate(by: .radians(spin * t))
        piece.scaleBy(x: CGFloat(cos(flip * t * .pi)), y: 1)
        let rect = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
        let path = round ? Path(ellipseIn: CGRect(x: -width / 2, y: -width / 2, width: width, height: width))
            : Path(roundedRect: rect, cornerRadius: 1.5)
        piece.fill(path, with: .color(palette[colour % palette.count]))
    }
}

/// The same throw every time: a little seeded generator (SplitMix64), so the paper is chosen once, not per frame.
private struct PTDice {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / 9_007_199_254_740_992
    }
}

/// Rings spreading out from behind a control while something plays — the sound, drawn. Gone when it stops, under
/// Reduce Motion and in Low Power Mode.
struct PTPulseRings: View {
    let active: Bool
    var colour: Color = .ptAccent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if active, !reduceMotion, PTMotion.ambient {
                ring(lead: 0)
                ring(lead: 1.2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ring(lead: Double) -> some View {
        Circle()
            .stroke(colour, lineWidth: 2)
            .keyframeAnimator(initialValue: 0.0, repeating: true) { view, p in
                view
                    .scaleEffect(CGFloat(1 + 0.5 * p))
                    .opacity(0.5 * (1 - p))
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(0.0, duration: max(lead, 0.01))
                    CubicKeyframe(1.0, duration: 2.4)
                    LinearKeyframe(1.0, duration: max(1.2 - lead, 0.01))
                }
            }
            .transition(.opacity)
    }
}

// MARK: - A cover opening into its page (iOS 18)

private struct PTZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// The namespace the shell's zoom transitions are matched in: a cover on a shelf and the book's page opened from it.
    var ptZoomNamespace: Namespace.ID? {
        get { self[PTZoomNamespaceKey.self] }
        set { self[PTZoomNamespaceKey.self] = newValue }
    }
}

private struct ZoomSource<ID: Hashable>: ViewModifier {
    @Environment(\.ptZoomNamespace) private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            if let namespace, !reduceMotion {
                content.matchedTransitionSource(id: id, in: namespace)
            } else {
                content
            }
        } else {
            content
        }
    }
}

private struct ZoomDestination<ID: Hashable>: ViewModifier {
    @Environment(\.ptZoomNamespace) private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            if let namespace, !reduceMotion {
                content.navigationTransition(.zoom(sourceID: id, in: namespace))
            } else {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    /// Where a presentation keyed `id` grows out of (a cover on the shelf), from iOS 18. Earlier, nothing.
    func ptZoomSource<ID: Hashable>(_ id: ID) -> some View {
        modifier(ZoomSource(id: id))
    }

    /// A sheet that grows out of the view marked `ptZoomSource(id)` and shrinks back into it, from iOS 18.
    func ptZoomDestination<ID: Hashable>(_ id: ID) -> some View {
        modifier(ZoomDestination(id: id))
    }
}
