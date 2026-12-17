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

    private nonisolated static let tokenKey = "push-token"
    private nonisolated static let accountKey = "push-token-account"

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

    /// Settings → Diagnostics' **Test a Push**: both halves of a push, by hand. The notification one sets off is put
    /// up first — the app's own, so it needs no token, and the delegate shows it as the reader asked for it — and a
    /// tap on it opens Together, as a notice that named no item does. Then the look a push wakes: the app asks
    /// BookMaster what is new and tells it (`Notifier.refresh`), and the line says what came of it, and whether this
    /// install has a token at all — which is the half that decides whether a real push could ever arrive.
    func test() async {
        tested = nil
        guard await NoticePost.allowed() else {
            tested = "Notifications are turned off for ReadiLeaf in iOS Settings."
            Log.event("push", "test: no notification would be shown")
            return
        }
        Log.event("push", "test: a push's wake-up, by hand")
        // the notification goes up first, through the one door: the reader asked to see one, so a book open does not
        // quiet it (`NoticeKind.showsInFront`), and a tap on it opens Together, as a notice that named no item does
        let posted = await NoticePost.now(
            .pushTest,
            body: "A push only wakes ReadiLeaf to look at BookMaster — this is the notification it would put up.",
            id: PushToken.testPrefix + UUID().uuidString)
        if !posted { Log.error("push", "test: the notification could not be posted") }
        // what a push sets off, once the notification is up: the look, whose answer the line says
        let told = await Notifier.shared.refresh(notify: true)
        let look = told == 0
            ? "BookMaster has nothing new to tell."
            : "The look told \(told) new \(told == 1 ? "thing" : "things")."
        tested = tokenState + " " + look
        Log.event("push", "test: " + (tested ?? "no answer"))
    }

    /// What this install's push can do: a token, or why there is none — a real push can only arrive with one, and
    /// the test's notification arrives either way.
    private var tokenState: String {
        if token != nil { return "This install has a push token." }
        return refused.map { "No push token on this install: \($0)" }
            ?? "No push token: BookMaster is not linked, or notifications are off."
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
