import SwiftUI

/// A book opening from its cover (`AppRouter.opening`), over everything: the cover comes off the shelf and grows to
/// fill the screen, swinging open on its spine over a page in the reader's own colour; the reader is put up under it
/// (`AppRouter.openingCovered`) and the page fades into it. The timeline is `BookOpening`'s (Linux-checked, and
/// BookMaster's `src/lib/bookOpening.ts` has the same numbers); the swing is the reader's flip turn's — hinged on the
/// leading edge, the eye 1,400 points away on a phone, further on a wider screen. Under Reduce Motion, or from a cover
/// that is not on the screen, nothing is drawn and the reader comes up at once. Nothing under it can be touched while it
/// runs (about a second).
struct BookOpeningLayer: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        if let opening = router.opening {
            BookOpeningScene(opening: opening)
                // a new opening starts from the shelf, not from where the last one was
                .id(opening.id)
        }
    }
}

private struct BookOpeningScene: View {
    let opening: CoverOpening
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 on the shelf, 1 the page filling the screen (linear in time: `BookOpening.pose` eases).
    @State private var progress = 0.0
    /// The page fading into the reader.
    @State private var fading = false
    @State private var started = false
    /// Whether this opening moves at all (decided once, on appearing).
    @State private var moving = true

    var body: some View {
        GeometryReader { proxy in
            let screen = proxy.frame(in: .global)
            let from = opening.from.offsetBy(dx: -screen.minX, dy: -screen.minY)
            let box = { (r: CGRect) in BookOpening.Box(x: r.minX, y: r.minY, width: r.width, height: r.height) }
            ZStack(alignment: .topLeading) {
                if moving {
                    Color.clear
                        .modifier(OpeningPose(
                            progress: progress, from: box(from), to: box(CGRect(origin: .zero, size: proxy.size)),
                            eye: BookOpening.eye(across: Double(proxy.size.width)),
                            book: opening.book, page: pageColour, cover: cover))
                        .opacity(fading ? 0 : 1)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            // nothing under it is touched while it runs
            .contentShape(Rectangle())
            .onTapGesture {}
            .onAppear {
                guard !started else { return }
                started = true
                let screenBox = BookOpening.Box(x: 0, y: 0, width: proxy.size.width, height: proxy.size.height)
                begin(moving: BookOpening.wanted(from: box(from), screen: screenBox, reduceMotion: reduceMotion))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Off the shelf and open, then the reader under the page, then the page fades into it.
    private func begin(moving: Bool) {
        self.moving = moving
        #if DEBUG
        // the simulator's photograph of the opening part way (`-PTDebugOpeningAt 0.5`): posed there, and held
        if moving, let at = DebugScenario.openingAt {
            progress = at
            return
        }
        #endif
        guard moving else {
            router.openingCovered(opening, opened: false)
            router.openingDone(opening)
            return
        }
        withAnimation(.linear(duration: BookOpening.duration)) {
            progress = 1
        } completion: {
            router.openingCovered(opening, opened: true)
            // a frame for the reader to be laid out under the page before it shows through
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: BookOpening.fade)) {
                    fading = true
                } completion: {
                    router.openingDone(opening)
                }
            }
        }
    }

    /// The colour the reader's page will be: the book's theme (its own look's, or the shared one's), with the
    /// evening's applied, as `ReaderModel.activeSettings`.
    private var pageColour: Color {
        Color(rgb: BookLooks.settings(for: opening.book.id)
            .resolved(night: ReaderSettings.isNight(Date())).theme.background)
    }

    /// The shelf's own thumbnail (cached): the cover that was tapped.
    private var cover: UIImage? { library.coverThumbnail(for: opening.book, maxPixels: 640) }
}

/// The book at one point of the opening: the screen behind dimmed, the page, and the cover over it swung open on its
/// spine. Animatable on `progress`, so one linear animation drives the whole of `BookOpening.pose`.
private struct OpeningPose: ViewModifier, Animatable {
    var progress: Double
    let from: BookOpening.Box
    let to: BookOpening.Box
    /// How far off the eye stands (`BookOpening.eye`).
    let eye: Double
    let book: Book
    let page: Color
    let cover: UIImage?

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let pose = BookOpening.pose(at: progress, from: from, to: to)
        let size = CGSize(width: pose.box.width, height: pose.box.height)
        let centre = CGPoint(x: pose.box.x + pose.box.width / 2, y: pose.box.y + pose.box.height / 2)
        let lifted = sin(pose.angle * .pi / 180)
        return ZStack(alignment: .topLeading) {
            Color.black.opacity(pose.scrim)
            // the page, in the reader's colour, and the cover's shadow along the spine while it is lifting
            page
                .overlay(alignment: .leading) {
                    LinearGradient(colors: [.black.opacity(0.22 * lifted * (1 - lifted * 0.6)), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: size.width * 0.3)
                }
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.28 * (1 - progress)), radius: 16, y: 10)
                .position(centre)
            face
                .frame(width: size.width, height: size.height)
                // darker as it turns away from the light
                .overlay { Color.black.opacity(pose.shade) }
                .ptBound(cloth: cover == nil ? BookJacket.colour(title: book.title, author: book.author) : BookJacket.defaultCloth,
                         pages: false)
                .projectionEffect(Self.swing(pose.angle, size: size, eye: eye))
                .opacity(pose.angle < 89.5 ? 1 : 0)
                .position(centre)
        }
        .allowsHitTesting(false)
    }

    /// The art, filling the book as it grows (cropped, never stretched), or the jacket of a book with none.
    @ViewBuilder
    private var face: some View {
        if let cover {
            Color.clear.overlay { Image(uiImage: cover).resizable().scaledToFill() }.clipped()
        } else {
            JacketView(title: book.title, author: book.author)
        }
    }

    /// The cover turned `degrees` open on its leading edge, its fore-edge toward the eye (`BookOpening.swing`: on a
    /// phone the reader's flip turn's eye, 1,400 points away; further on a wider screen).
    static func swing(_ degrees: Double, size: CGSize, eye: Double) -> ProjectionTransform {
        let m = BookOpening.swing(degrees, height: Double(size.height), eye: eye).map { CGFloat($0) }
        var p = ProjectionTransform()
        (p.m11, p.m12, p.m13) = (m[0], m[1], m[2])
        (p.m21, p.m22, p.m23) = (m[3], m[4], m[5])
        (p.m31, p.m32, p.m33) = (m[6], m[7], m[8])
        return p
    }
}
