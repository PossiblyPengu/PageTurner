import Foundation

/// Whether a jacket found online may be written (`CoverWrite`): a lookup fills a gap, and the download takes
/// seconds, so a cover the reader chose while it ran must not be replaced by the one it found.
func runCoverWriteChecks() {
    section("A cover, chosen or found")

    var covers: Set<String> = ["/covers/have.jpg"]
    let exists: (String) -> Bool = { covers.contains($0) }

    check("a lookup leaves a cover the book already has",
          !CoverWrite.mayWrite(to: "/covers/have.jpg", onlyIfMissing: true, exists: exists))
    check("a lookup fills a book that has none",
          CoverWrite.mayWrite(to: "/covers/none.jpg", onlyIfMissing: true, exists: exists))
    check("a cover the reader picks replaces the one there",
          CoverWrite.mayWrite(to: "/covers/have.jpg", onlyIfMissing: false, exists: exists)
            && CoverWrite.mayWrite(to: "/covers/none.jpg", onlyIfMissing: false, exists: exists))

    // the race the finding describes: the fetch starts with no cover, the reader picks one while the image
    // downloads, and the fetched one must not land on top of it
    let late = "/covers/picked-while-fetching.jpg"
    let askedBeforeTheFetch = CoverWrite.mayWrite(to: late, onlyIfMissing: true, exists: exists)
    covers.insert(late)
    let askedAtTheWrite = CoverWrite.mayWrite(to: late, onlyIfMissing: true, exists: exists)
    check("a cover that appears while the fetch runs is kept", askedBeforeTheFetch && !askedAtTheWrite,
          "before \(askedBeforeTheFetch), after \(askedAtTheWrite)")

    // …and the real answer, from the file on disk
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cover-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("book.jpg")
    check("nothing at the path: a lookup may write", CoverWrite.mayWrite(to: file.path, onlyIfMissing: true))
    try? Data("jpeg".utf8).write(to: file)
    check("a cover at the path: a lookup may not", !CoverWrite.mayWrite(to: file.path, onlyIfMissing: true))
    check("an explicit choice may write over one", CoverWrite.mayWrite(to: file.path, onlyIfMissing: false))
}
