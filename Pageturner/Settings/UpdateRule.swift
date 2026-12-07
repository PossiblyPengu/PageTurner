import Foundation

/// Which build **Settings → Updates** reports (`Updater.check`): the channel the reader follows first, a build they
/// skipped never, and the other channel only to say that a newer build is published there. Foundation only, so the
/// Linux checks run every case.
enum UpdateRule {
    /// A build as a feed lists it: the channel it was published on and its number, which only ever rises.
    struct Build: Equatable {
        let channel: String
        let build: Int
    }

    /// What the page says: the build to report, and — when the channel followed has nothing — the newer build that is on
    /// the other one, which the page only mentions.
    struct Choice: Equatable {
        let newest: Build?
        let elsewhere: Build?
    }

    /// The choice from what the feeds listed, the channel followed and the build the reader skipped.
    static func choose(_ found: [Build], channel: String, skipped: Int) -> Choice {
        // a build the reader skipped is not offered again; the build after it is
        let offered = found.filter { $0.build != skipped }
        // the channel followed is what the page reports, and the other only says that a newer build is over there
        let newest = offered.filter { $0.channel == channel }.max { $0.build < $1.build }
        let elsewhere = newest == nil ? offered.max { $0.build < $1.build } : nil
        return Choice(newest: newest, elsewhere: elsewhere)
    }
}
