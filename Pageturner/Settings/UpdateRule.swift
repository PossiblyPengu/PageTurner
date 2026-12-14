import Foundation

/// Which build **Settings → Updates** reports (`Updater.check`). Every green build on main is a release, in one feed:
/// the newest it lists is reported when it is newer than the build running and the reader has not skipped it. Foundation
/// only, so the Linux checks run every case.
enum UpdateRule {
    /// The build to report, or nil: the feed's newest, when it is above the one running and not the one skipped. A build
    /// number only ever rises, so a skipped build stops being offered and the release after it is not.
    static func choose(newest: Int?, installed: Int, skipped: Int) -> Int? {
        guard let newest, newest > installed, newest != skipped else { return nil }
        return newest
    }
}
