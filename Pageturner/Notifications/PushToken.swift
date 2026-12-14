import Foundation

/// A push token, as this app keeps it, and whether to ask iOS for one. Pure, so the checks can work them out.
/// Apple hands the app a token only on an install whose signing profile carries the push entitlement: FlareStore's
/// distribution plans do (Basic, Pro, Premium), a free or shared certificate does not.
enum PushToken {
    /// The token iOS hands the app, as lowercase hex — two digits a byte, in the order Apple gave it. Nil when iOS
    /// hands nothing, rather than "" — an empty token is no token.
    static func hex(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        return data.map { String(format: "%02x", $0) }.joined()
    }

    /// Whether the app should ask iOS for a token: the reader wants notifications, and BookMaster is linked — with
    /// nothing to be told about, a token would sit on the phone for nobody.
    static func wanted(notifications: Bool, linked: Bool) -> Bool {
        notifications && linked
    }
}
