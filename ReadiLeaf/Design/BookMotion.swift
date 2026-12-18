import CoreMotion
import Foundation

/// The phone's own turning, given to the standing book (`BookSolidView`) as a sway (`BookSway`): turn the phone and the
/// book, which stays where it stands in the room, turns the other way and settles — so the light moves over its cover
/// and the book reads as a thing with depth, not a picture. One motion manager serves every book on screen, and runs
/// only while one is: device motion needs no permission, and with no book showing nothing is read.
@MainActor
final class BookMotion {
    static let shared = BookMotion()

    private let manager = CMMotionManager()
    private var sway = BookSway()
    private var watchers: [UUID: @MainActor (Double) -> Void] = [:]
    private var lastStamp: TimeInterval?
    private var told = 0.0

    /// Start telling `report` how far the phone's turn has swayed the book, in degrees, until `forget(_:)`.
    func watch(_ id: UUID, _ report: @escaping @MainActor (Double) -> Void) {
        watchers[id] = report
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        sway.rest()
        lastStamp = nil
        told = 0
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            // numbers out of the reading first: the reading itself is not safe to carry across
            let rate = motion.rotationRate.y, stamp = motion.timestamp
            MainActor.assumeIsolated { self?.feed(rate: rate, at: stamp) }
        }
    }

    func forget(_ id: UUID) {
        watchers[id] = nil
        guard watchers.isEmpty else { return }
        manager.stopDeviceMotionUpdates()
        lastStamp = nil
    }

    private func feed(rate: Double, at stamp: TimeInterval) {
        let before = lastStamp
        lastStamp = stamp
        guard let before else { return }
        sway.turn(rate: rate, over: stamp - before)
        // only a change an eye could see is worth drawing again
        guard abs(sway.angle - told) > 0.05 else { return }
        told = sway.angle
        for report in watchers.values { report(told) }
    }
}
