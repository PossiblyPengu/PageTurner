import SwiftUI

/// Where the reader is in the book, as one soft track: a round thumb a finger can hold, a small dot where each chapter
/// begins, and a page either side to step to. Dragged, the thumb says the section it would land in; let go, the book
/// glides there. A dot tapped goes to its chapter, and an arrow held moves a chapter at a time. A reader who cannot
/// drag is not left with a track they cannot move — the steps are the same two pages, and the chapters are VoiceOver
/// actions.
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
    /// The start of a section — a dot tapped, or an arrow held.
    let onChapter: (Double) -> Void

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
            step("chevron.left", forward: false, label: "Back a page", chapter: "Held, moves back a chapter")
            track
            step("chevron.right", forward: true, label: "Forward a page", chapter: "Held, moves forward a chapter")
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
                    .onEnded { value in
                        // a tap that landed on a dot goes to that chapter, rather than a pixel either side of it
                        if let dot = dot(near: value, in: width) {
                            onChapter(dot)
                        } else {
                            onChange(fraction, false)
                        }
                    }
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
        // the dots are too small to find by touch, so the chapters are here instead
        .accessibilityActions {
            if !chapters.isEmpty {
                Button("Next chapter") { stepChapter(true) }
                Button("Previous chapter") { stepChapter(false) }
            }
        }
    }

    /// The dot a tap landed on — within a finger's reach of the track, and only when the dots are far enough apart
    /// that one of them is what was meant rather than the one beside it.
    private func dot(near value: DragGesture.Value, in width: CGFloat) -> Double? {
        guard width > 0, chapters.count <= 24,
              hypot(value.translation.width, value.translation.height) < 8
        else { return nil }
        return chapters.first { abs(($0.isFinite ? $0 : 0) * width - value.location.x) <= 12 }
    }

    /// The start of the section before or after the thumb's: from the middle of one, back to its own beginning first.
    private func stepChapter(_ forward: Bool) {
        let here = chapters.last { $0 <= fraction + 0.0005 }
        let target: Double?
        if forward {
            target = chapters.first { $0 > fraction + 0.001 }
        } else if let here, fraction - here > 0.001 {
            target = here
        } else {
            target = chapters.last { $0 < fraction - 0.001 }
        }
        guard let target else { return }
        onChapter(target)
    }

    /// A page either way: a tap turns it, and held the arrow moves a chapter at a time — the two are exclusive, so a
    /// hold never also turns a page on the way up.
    private func step(_ symbol: String, forward: Bool, label: String, chapter: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .frame(width: 32, height: 44)
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.4)
                    .onEnded { _ in stepChapter(forward) }
                    .exclusively(before: TapGesture().onEnded { onStep(forward) })
            )
            .foregroundStyle(.primary)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(label)
            .accessibilityHint(chapter)
    }
}
