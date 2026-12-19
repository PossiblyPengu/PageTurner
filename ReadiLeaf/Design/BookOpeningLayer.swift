import SwiftUI
import UIKit

/// A book opening (`AppRouter.opening`), drawn over everything in a window of its own (`BookOpeningHost`): it starts
/// from the actual 3D book standing on the book's page (`BookDetailSheet`'s `coverFrame`) while that page is still
/// there — the book there turns to face the reader and grows to fill the screen, its front board swinging open on its
/// spine over the first page in the reader's own colour; the reader is put up under it (`AppRouter.openingCovered`),
/// the book's page is put away under it once it covers the screen (`AppRouter.openingFilled`), and the page then fades
/// into the reader. The timeline is `BookOpening`'s (Linux-checked, and BookMaster's `src/lib/bookOpening.ts` has the
/// same numbers). Under Reduce Motion, or from a book that is not on the screen, nothing is drawn and the reader comes
/// up at once. Nothing under it can be touched while it runs (about a second).
struct BookOpeningLayer: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        if let opening = router.opening {
            BookOpeningScene(opening: opening)
                // a new opening starts from the book's page, not from where the last one was
                .id(opening.id)
        }
    }
}

/// The opening's own window, over the app's windows (the book's page, a sheet, too): the opening starts from the
/// standing book on that page while the page is still up, and the page stays up under the opening until the page in
/// the reader's colour covers the screen. One window at a time; it goes with the opening (`AppRouter.opening` nil).
@MainActor
enum BookOpeningHost {
    private static var window: UIWindow?

    /// Show the opening in a window of its own while there is one, and put the window away once there is not.
    static func sync(router: AppRouter, library: LibraryStore) {
        guard let opening = router.opening else {
            if let window {
                window.isHidden = true
                window.rootViewController = nil
                self.window = nil
            }
            return
        }
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            // no screen to put it up on (never in the foreground): the book opens straight in
            router.openingCovered(opening, opened: false)
            router.openingDone(opening)
            return
        }
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        // over the book's page, and over every other window the app has put up
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        window.backgroundColor = .clear
        window.isOpaque = false
        let host = UIHostingController(rootView: BookOpeningLayer()
            .environment(router).environmentObject(library))
        host.view.backgroundColor = .clear
        host.view.isOpaque = false
        window.rootViewController = host
        window.isHidden = false
        self.window = window
    }
}

private struct BookOpeningScene: View {
    let opening: CoverOpening
    @EnvironmentObject private var library: LibraryStore
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 on the standing book, 1 the book filling the screen (linear in time: `BookOpening.pose` eases).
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

    /// Off the standing book and open, then the reader under the page, then the page fades into it.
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
        // once the book has grown to the screen, the page in the reader's colour covers it all: the book's page
        // (still up under the opening) is put away unseen
        DispatchQueue.main.asyncAfter(deadline: .now() + BookOpening.duration * BookOpening.grown + 0.02) {
            router.openingFilled(opening)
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

    /// The book's own thumbnail (cached): the cover the book wears, as on its page.
    private var cover: UIImage? { library.coverThumbnail(for: opening.book, maxPixels: 1200) }
}

/// The book at one point of the opening: the screen behind dimmed, the page in the reader's own colour growing with
/// it, and the actual 3D book there — the book's own solid (`SolidBook`), standing as it does on its page, turning to
/// face the reader and growing to fill the screen while its front board swings open on its spine over the page.
/// Animatable on `progress`, so one linear animation drives the whole of `BookOpening.pose`.
private struct OpeningPose: ViewModifier, Animatable {
    var progress: Double
    let from: BookOpening.Box
    let to: BookOpening.Box
    let book: Book
    let page: Color
    let cover: UIImage?

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let pose = BookOpening.pose(at: progress, from: from, to: to)
        let box = pose.box
        let size = CGSize(width: max(box.width, 1), height: max(box.height, 1))
        let centre = CGPoint(x: box.x + box.width / 2, y: box.y + box.height / 2)
        // how far the book has grown to the screen (0 on the page, 1 filling it): the page in the reader's colour has
        // filled the screen behind it and the book has turned to face the reader
        let grown = min(max(pose.scrim / BookOpening.scrimMost, 0), 1)
        // the standing book turns to face the reader as it grows; its front board swings open on its spine — the
        // timeline takes the cover to edge-on (90°), the solid swings it on to lie open (180°)
        let spin = BookSolidView.standing * (1 - grown)
        let lean = BookSolidView.restingLean * (1 - grown)
        return ZStack(alignment: .topLeading) {
            Color.black.opacity(pose.scrim)
            // the page, in the reader's colour, growing with the book and filling the screen under it
            page
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.28 * (1 - grown)), radius: 16, y: 10)
                .opacity(grown)
                .position(centre)
            // the actual 3D book: the standing book on its page, turning to face the reader and growing to fill the
            // screen, its front board swinging open over the first page
            SolidBook(book: book, cover: cover, spin: spin, lean: lean, rest: spin,
                      open: pose.angle * 2, page: page)
                .frame(width: size.width, height: size.height)
                .position(centre)
        }
        .allowsHitTesting(false)
    }
}
