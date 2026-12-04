import Foundation

/// What a launch may clear from the folder a removal holds its files in while the Undo is offered (`HeldFiles`). A second
/// store in the same process — the scheduled backup's — must leave it alone, or the Undo brings back a book with no file.
func heldFilesChecks() {
    section("Files held for an Undo")

    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("held-checks-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: folder) }

    func hold() {
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data("a book".utf8).write(to: folder.appendingPathComponent("Dune.epub"))
    }
    func held() -> Bool { fm.fileExists(atPath: folder.path) }

    let cases: [(name: String, launching: Bool, first: Bool, cleared: Bool)] = [
        ("a launch's first store clears what an earlier run left", true, true, true),
        ("a store built for a background task clears nothing", false, true, false),
        ("a second store in the same process clears nothing", true, false, false),
        ("and neither does a background second one", false, false, false),
    ]
    for c in cases {
        hold()
        let cleared = HeldFiles.sweep(folder, launching: c.launching, firstInProcess: c.first)
        check(c.name, cleared == c.cleared && held() != c.cleared,
              "cleared \\(cleared), still held \\(held())")
    }

    check("nothing left to clear is a clean sweep", HeldFiles.sweep(folder, launching: true, firstInProcess: true) && !held())
}
