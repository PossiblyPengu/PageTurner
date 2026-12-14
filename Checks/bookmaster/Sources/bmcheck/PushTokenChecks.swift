import Foundation

/// A push token (`PushToken`): Apple's bytes as hex, and when the app asks for one — the two halves that can be
/// worked out without an iPhone and a signing profile.
func pushTokenChecks() {
    section("A push token")
    check("a token is its bytes in lowercase hex, in the order Apple gave them",
          PushToken.hex(Data([0x0a, 0xff, 0x01])) == "0aff01",
          PushToken.hex(Data([0x0a, 0xff, 0x01])) ?? "none")
    check("a byte under 0x10 keeps its leading zero", PushToken.hex(Data([0x00, 0x10])) == "0010",
          PushToken.hex(Data([0x00, 0x10])) ?? "none")
    check("a 32-byte token is 64 digits", PushToken.hex(Data(repeating: 0, count: 32))?.count == 64)
    check("nothing from iOS is no token", PushToken.hex(Data()) == nil)

    section("When to ask for a token")
    check("notifications on and BookMaster linked", PushToken.wanted(notifications: true, linked: true))
    check("nothing is told about without the link", !PushToken.wanted(notifications: true, linked: false))
    check("nor without the reader asking", !PushToken.wanted(notifications: false, linked: true))
    check("nor with neither", !PushToken.wanted(notifications: false, linked: false))
}
