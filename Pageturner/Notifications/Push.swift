import Observation
import UIKit

/// The install's push registration: an install signed by a distribution certificate — FlareStore's Basic, Pro or
/// Premium — carries the push entitlement in its profile, so iOS hands the app a device token; a free or shared
/// certificate does not, and registration fails quietly there. The app asks for a token when the reader wants
/// notifications and BookMaster is linked (`PushToken.wanted`), keeps it on this phone for that account, and shows it
/// in Settings → Diagnostics.
///
/// **Nothing sends to it yet.** APNs delivers only for the team that owns the signing certificate, so a sender needs
/// an APNs key for that team (FlareStore's) or a route of its own on BookMaster. Until one is there, the app's own
/// polling is what tells the reader (`Notifier`, `BackgroundKeepAlive`), and a push that does arrive is answered
/// through that same path.
@Observable
@MainActor
final class Push {
    static let shared = Push()

    /// The token iOS handed this install, as hex (`PushToken.hex`) — nil before iOS answers, and on an install
    /// whose certificate carries no push entitlement.
    private(set) var token: String?
    /// Why iOS would not hand this install a token: a free or shared certificate, or the network's answer. Not kept
    /// between launches, so an install that is signed again tries again.
    private(set) var refused: String?
    /// The account the token belongs to, so a second reader on this phone starts without the first one's.
    private(set) var tokenAccount: String?
    /// What the last test came of, for the page that asked (`test`).
    private(set) var tested: String?

    private static let tokenKey = "push-token"
    private static let accountKey = "push-token-account"

    private init() {
        token = UserDefaults.standard.string(forKey: Self.tokenKey)
        tokenAccount = UserDefaults.standard.string(forKey: Self.accountKey)
    }

    /// Ask iOS for a token when the reader wants notifications and BookMaster is linked — and forget one that
    /// belongs to another account (or to none) when either goes. Called at launch, when the switch changes, and when
    /// the link is made or ends. iOS answers once, through `registered` or `failed`, so it is only asked while this
    /// account has no answer.
    func refresh() {
        let account = BookMaster.shared.user?.username
        guard PushToken.wanted(notifications: Notifier.shared.enabled, linked: BookMaster.shared.isLinked) else {
            if token != nil || tokenAccount != nil { forget() }
            return
        }
        if tokenAccount != account { forget() }
        guard token == nil, refused == nil else { return }
        UIApplication.shared.registerForRemoteNotifications()
        Log.event("push", "asked iOS for a token: notifications are on and BookMaster is linked")
    }

    /// iOS handed the install a token: kept on this phone, for the account that is linked now.
    func registered(token data: Data) {
        guard let hex = PushToken.hex(data) else {
            Log.error("push", "iOS handed no token: nothing is kept")
            return
        }
        let account = BookMaster.shared.user?.username
        token = hex
        tokenAccount = account
        refused = nil
        let defaults = UserDefaults.standard
        defaults.set(hex, forKey: Self.tokenKey)
        defaults.set(account, forKey: Self.accountKey)
        Log.event("push", "a token for this install, \(hex.count) digits"
            + (account.map { ", for \($0)" } ?? ", for no account"))
    }

    /// iOS would not: a free or shared certificate carries no push entitlement, and iOS says so here.
    func failed(_ error: Error) {
        token = nil
        tokenAccount = nil
        refused = error.localizedDescription
        Log.event("push", "no token on this install: \(error.localizedDescription)")
    }

    /// Settings → Diagnostics' **Test a Push**: hands the app exactly what a push hands it — nothing but a wake-up — so
    /// the receiving half is taken the way a push takes it: the app looks at BookMaster once and tells what is new
    /// through the banner, the notification and the inbox (`Notifier.refresh`). The answer says what came of it. APNs is
    /// not in this at all: nothing sends to the install yet.
    func test() async {
        tested = nil
        guard token != nil else {
            tested = refused.map { "No push token on this install: \($0)" }
                ?? "No push token yet: notifications are off, or BookMaster is not linked."
            return
        }
        Log.event("push", "test: a push's wake-up, by hand")
        let told = await Notifier.shared.refresh(notify: true)
        tested = told == 0
            ? "The app looked: BookMaster has nothing new to tell."
            : "A push would have told \(told) new \(told == 1 ? "thing" : "things")."
        Log.event("push", "test: " + (tested ?? "no answer"))
    }

    /// A push arrived behind the app: it says only that BookMaster has something new, so the app looks and tells it
    /// through the one path everything else does (`Notifier`) — a banner if it is in front, a notification if not, and
    /// the inbox behind both. `completion` is iOS's: it keeps the app awake until the look is done.
    func received(_ userInfo: [AnyHashable: Any], completion: @escaping () -> Void) {
        let id = userInfo["id"] as? String
        Log.event("push", "awake behind the app"
            + (id.map { " for \($0)" } ?? "") + ": looking for what is new")
        Task {
            await Notifier.shared.refresh(notify: true)
            completion()
        }
    }

    /// The account (or the switch) went: the token is not this install's to hand on, so it goes too.
    private func forget() {
        token = nil
        tokenAccount = nil
        refused = nil
        UserDefaults.standard.removeObject(forKey: Self.tokenKey)
        UserDefaults.standard.removeObject(forKey: Self.accountKey)
    }
}
