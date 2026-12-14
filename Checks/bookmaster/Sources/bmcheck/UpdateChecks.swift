import Foundation

// Checks for which build Settings → Updates reports: every green build is a release in one feed, and its newest is
// offered when it is newer than the build running and not one the reader skipped.
func runUpdateChecks() {
    section("Which build the app reports")
    check("a newer release is reported", UpdateRule.choose(newest: 495, installed: 494, skipped: 0) == 495)
    check("the build running is not", UpdateRule.choose(newest: 494, installed: 494, skipped: 0) == nil)
    check("…nor an older one (a feed behind the build installed)",
          UpdateRule.choose(newest: 490, installed: 494, skipped: 0) == nil)
    check("a build the reader skipped is not offered", UpdateRule.choose(newest: 495, installed: 494, skipped: 495) == nil)
    check("…and the release after it is", UpdateRule.choose(newest: 496, installed: 494, skipped: 495) == 496)
    check("a feed that listed nothing says nothing", UpdateRule.choose(newest: nil, installed: 494, skipped: 0) == nil)
}
