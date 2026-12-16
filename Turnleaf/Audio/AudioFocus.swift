import Foundation
import Observation

/// One audible thing at a time.
///
/// Read-aloud and the audiobook player are separate engines that share one audio
/// session, so nothing stopped them playing over each other. Whichever starts
/// claims focus and the other is paused — not stopped, so it can be resumed. The
/// one that claims also gets the lock-screen buttons (`RemoteControls`).
@MainActor
@Observable
final class AudioFocus {
    static let shared = AudioFocus()

    @ObservationIgnored private var owners: [String: () -> Void] = [:]
    /// Who has the lock-screen buttons: the audiobook or read-aloud, whichever took the stage last and is still
    /// there (a voice sample has no buttons, so never counts). The now-playing strip follows it (`NowPlayingBar`).
    private(set) var holder: String?

    private init() {}

    /// Register something that makes sound, how to quieten it, and (if it has them) what the
    /// lock-screen and headset buttons do while it owns them.
    /// `claiming: false` registers without taking the stage — what is already making sound keeps the buttons.
    func register(_ id: String, pause: @escaping () -> Void, remote: RemoteControls.Handlers? = nil,
                  claiming: Bool = true) {
        owners[id] = pause
        if let remote { RemoteControls.shared.register(id, remote, claiming: claiming) }
        holder = RemoteControls.shared.activeOwner
    }

    func unregister(_ id: String) {
        owners[id] = nil
        RemoteControls.shared.unregister(id)
        holder = RemoteControls.shared.activeOwner
    }

    /// `id` is about to make sound: pause everything else, and hand it the buttons.
    /// The pauses are copied out first — a pause that unregisters itself must
    /// not mutate `owners` underneath this loop.
    func claim(_ id: String) {
        let pauses = owners.filter { $0.key != id }.map(\.value)
        for pause in pauses { pause() }
        RemoteControls.shared.activate(id)
        holder = RemoteControls.shared.activeOwner
    }

    /// Nothing of ours is open, playing or paused — a brief sound (a voice sample)
    /// may then give the audio session back when it is done.
    var isIdle: Bool { owners.isEmpty }

    /// `id` is the only sound source registered — the session really is its own
    /// to put down (a paused audiobook must not release it while read-aloud is
    /// speaking through it).
    func soleOwner(_ id: String) -> Bool { owners.count == 1 && owners[id] != nil }

    func pauseAll() {
        for pause in owners.values.map({ $0 }) { pause() }
    }
}
