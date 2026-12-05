import SwiftUI

/// Where the reader is in the book, as one soft track: a round thumb a finger can hold, a small dot where each chapter
/// begins, and a page either side to step to. Dragged, the thumb says the section it would land in; let go, the book
/// glides there. A reader who cannot drag is not left with a track they cannot move — the steps are the same two pages.
struct ReaderScrubber: View {
    /// Where the thumb is, 0…1.
    @Binding var progression: Double
    /// Where each chapter begins, 0…1.
    let chapters: [Double]
    /// What the section the thumb is over is called, for VoiceOver and the tooltip the footer shows.
    let mark: (Double) -> String?
    /// A drag changed the value, and whether it is still going.
    let onChange: (Double, _ editing: Bool) -> Void
    /// A page either way — the reader stepping without a swipe.
    let onStep: (Bool) -> Void

    /// The chapter the thumb is nearest, so crossing into another is felt rather than only seen.
    private var nearestChapter: Int? {
        chapters.isEmpty ? nil : chapters.enumerated().min {
            abs($0.element - fraction) < abs($1.element - fraction)
        }?.offset
    }

    /// Where the reader is, kept inside the book whatever the drag sends.
    private var fraction: Double {
        min(max(progression.isFinite ? progression : 0, 0), 1)
    }

    var body: some View {
        HStack(spacing: 0) {
            step("chevron.left", label: "Back a page") { onStep(false) }
            track
            step("chevron.right", label: "Forward a page") { onStep(true) }
        }
        .frame(minHeight: 44)
        .sensoryFeedback(.selection, trigger: nearestChapter)
    }

    private var track: some View {
        GeometryReader { geo in
            let width = geo.size.width.isFinite ? geo.size.width : 0
            let middle = geo.size.height / 2
            // the thumb is round and as wide as a finger wants, and stays whole at either end of the book
            let thumb = min(max(width * fraction, 11), max(width - 11, 11))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.ptRaised).frame(width: width, height: 6)
                Capsule()
                    .fill(Color.ptAccent.opacity(0.85))
                    .frame(width: max(width * fraction, 0), height: 6)
                // a chapter's beginning: a quiet dot on the track, the thumb wins over it
                ForEach(Array(chapters.enumerated()), id: \.offset) { _, tick in
                    Circle()
                        .fill(Color.primary.opacity(0.16))
                        .frame(width: 4, height: 4)
                        .position(x: min(max(tick.isFinite ? tick : 0, 0), 1) * width, y: middle)
                }
                Circle()
                    .fill(Color.ptAccent)
                    .frame(width: 22, height: 22)
                    .position(x: thumb, y: middle)
                    .shadow(color: Color.ptAccent.opacity(0.30), radius: 6, y: 2)
            }
            .frame(width: width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let f = width > 0 ? min(max(value.location.x / width, 0), 1) : 0
                        progression = f
                        onChange(f, true)
                    }
                    .onEnded { _ in onChange(fraction, false) }
            )
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Position in book")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent\(mark(fraction).map { ", \($0)" } ?? "")")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onStep(true)
            case .decrement: onStep(false)
            @unknown default: break
            }
        }
    }

    private func step(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
    }
}
