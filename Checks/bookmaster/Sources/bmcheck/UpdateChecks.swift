import Foundation

// Checks for which build Settings → Updates reports: the channel the reader follows, a build they skipped, and the
// other channel, which only says that a newer build is published there.
func runUpdateChecks() {
    section("Which build the app reports")
    let stable = UpdateRule.Build(channel: "stable", build: 412)
    let nightly = UpdateRule.Build(channel: "nightly", build: 901)

    let followed = UpdateRule.choose([stable, nightly], channel: "stable", skipped: 0)
    check("the channel followed is what the page reports", followed.newest == stable)
    check("…and the newer build on the other channel is not beside it", followed.elsewhere == nil)

    let other = UpdateRule.choose([stable], channel: "nightly", skipped: 0)
    check("the other channel's build is only mentioned", other.newest == nil && other.elsewhere == stable)

    let skipped = UpdateRule.choose([stable], channel: "stable", skipped: 412)
    check("a build the reader skipped is not offered", skipped.newest == nil && skipped.elsewhere == nil)

    let next = UpdateRule.choose([UpdateRule.Build(channel: "stable", build: 413)], channel: "stable", skipped: 412)
    check("…and the build after it is", next.newest?.build == 413)

    let otherSkip = UpdateRule.choose([stable, nightly], channel: "stable", skipped: 901)
    check("a skip on the other channel does not hide this one", otherSkip.newest == stable)

    let nothing = UpdateRule.choose([], channel: "stable", skipped: 0)
    check("nothing found says nothing", nothing.newest == nil && nothing.elsewhere == nil)
}
