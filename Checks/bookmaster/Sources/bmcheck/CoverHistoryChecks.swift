import Foundation

/// The covers a book wore before its current one (`CoverHistory`): newest kept first, three at most, and the
/// files of the ones let go are named so they can be removed.
func runCoverHistoryChecks() {
    section("A cover kept for undo")

    func entry(_ key: String, _ source: CoverSource = .pick, at: Double = 0) -> CoverHistory.Entry {
        CoverHistory.Entry(key: key, source: source, at: at, square: false)
    }

    var kept = CoverHistory.pushing(entry("a"), onto: [])
    check("the first kept cover is the one kept", kept.entries.map(\.key) == ["a"] && kept.dropped.isEmpty,
          "\(kept.entries.map(\.key))")

    kept = CoverHistory.pushing(entry("b"), onto: kept.entries)
    check("a newer cover goes in front", kept.entries.map(\.key) == ["b", "a"],
          "\(kept.entries.map(\.key))")

    kept = CoverHistory.pushing(entry("b"), onto: kept.entries)
    check("keeping the same cover twice is not two entries", kept.entries.map(\.key) == ["b", "a"],
          "\(kept.entries.map(\.key))")

    kept = CoverHistory.pushing(entry("d"), onto: [entry("c"), entry("b"), entry("a")])
    check("only three earlier covers are kept", kept.entries.count == CoverHistory.limit,
          "\(kept.entries.count)")
    check("the oldest cover is the one let go", kept.dropped.map(\.key) == ["a"] && kept.entries.last?.key == "b",
          "dropped \(kept.dropped.map(\.key)), kept \(kept.entries.map(\.key))")

    let empty = CoverHistory.pushing(entry("a"), onto: [])
    check("nothing is dropped before the limit", empty.dropped.isEmpty)

    let keys = Set((0 ..< 40).map { _ in CoverHistory.newKey(for: UUID()) })
    check("two kept covers never share a file", keys.count == 40)

    let book = UUID()
    check("a kept cover's file is named for its book",
          CoverHistory.newKey(for: book).hasPrefix(book.uuidString + "-"))
}
