import Foundation

/// Which cover a book wears, when the phone and BookMaster both have one — the same rule as BookMaster's
/// `coverBeats` and `coverMove` (shared/covers.ts there), held to the same cases (`contracts/covers.json`, run by the
/// Linux checks). Pure Foundation so those checks can run it.
///
/// A cover is a kind and a time. The reader's own choice (`pick`) beats anything but a later choice; the art inside
/// the book's own file (`file`) beats what a lookup found (`found`); between two of a kind the one already there
/// stays, so two devices never trade covers back and forth. Square art (an audiobook's) loses to any book-shaped
/// cover that is not a pick, whichever kind: a square jacket on a shelf of tall ones is the thing being replaced.
enum CoverSource: String, Codable, CaseIterable {
    case pick, file, found

    fileprivate var rank: Int {
        switch self {
        case .pick: return 3
        case .file: return 2
        case .found: return 1
        }
    }
}

struct CoverState: Equatable, Codable {
    var source: CoverSource?
    /// When it was set, in ms since 1970 — what orders two picks.
    var at: Double?
    var square: Bool = false

    static let none = CoverState(source: nil, at: nil, square: false)
}

enum CoverRule {
    /// Does `offer` replace `current`? Ties keep what is there.
    static func beats(_ offer: CoverState, _ current: CoverState) -> Bool {
        guard let offered = offer.source else { return false }
        guard let held = current.source else { return true }
        if offered == .pick { return held != .pick || (offer.at ?? 0) > (current.at ?? 0) }
        if held == .pick { return false }
        if offer.square != current.square { return !offer.square }
        return offered.rank > held.rank
    }

    enum Move: String, Codable {
        /// The phone's cover goes up to BookMaster.
        case push
        /// BookMaster's comes down to the phone.
        case pull
        case none
    }

    /// What the phone does with one book's cover, from its own (`local`) and BookMaster's (`remote`). After a move the
    /// next look finds nothing to do, so a cover settles instead of travelling every sync.
    static func move(local: CoverState, remote: CoverState) -> Move {
        if local.source == nil, remote.source == nil { return .none }
        if local.source == remote.source, local.at == remote.at { return .none }
        if beats(local, remote) { return .push }
        guard let theirs = remote.source else { return .none }
        // the book's own art stays on the phone that holds the book — another reader's file, or a lookup, is not
        // worth swapping for it — and only a pick takes its place
        if local.source == .file, theirs != .pick { return .none }
        return .pull
    }

    /// The cover a BookMaster shelf row describes. A row from before the rule has a link and no kind: a jacket
    /// BookMaster stores itself (`/api/covers/…`, sent up from a phone) counts as a file's, anything else as found.
    static func remote(url: String?, source: String?, at: Double?, square: Bool?) -> CoverState {
        guard let url, !url.trimmingCharacters(in: .whitespaces).isEmpty else { return .none }
        let kind = source.flatMap(CoverSource.init(rawValue:)) ?? (isOwnCover(url) ? .file : .found)
        return CoverState(source: kind, at: at ?? 0, square: square ?? false)
    }

    /// A jacket BookMaster serves from its own store.
    static func isOwnCover(_ url: String) -> Bool {
        url.trimmingCharacters(in: .whitespaces)
            .range(of: #"^(https?://[^/]+)?/api/covers/"#, options: .regularExpression) != nil
    }

    /// Square enough to be an album's art rather than a book's jacket. Jackets run about 2:3; anything within a
    /// tenth of 1:1 is square.
    static func isSquare(width: Double, height: Double) -> Bool {
        guard width > 0, height > 0 else { return false }
        return abs(width / height - 1) <= 0.1
    }

    /// The longest side a cover is sent up at: sharp on BookMaster's hero, small enough for one request.
    static let uploadPixels = 1200

    /// Now, as the rule's times are kept.
    static func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }
}
