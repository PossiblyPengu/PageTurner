import Foundation

/// The search cache the library answers from after the first look (`LibrarySearchCache`):
/// answers survive relaunch and the stamp makes them stale.
func librarySearchCacheChecks() {
    section("Library search cache")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    LibrarySearchCache.directory = root

    let stamp = 42
    let hits = [
        LibrarySearch.Hit(bookID: UUID(), title: "Dune", locatorJSON: "{\"href\":\"chapter1.xhtml\"}", progression: 0.25),
    ]

    check("nothing saved reads as nothing", LibrarySearchCache.read("sand", stamp: stamp) == nil)
    check("what is written is read back", {
        LibrarySearchCache.write(hits, for: "sand", stamp: stamp)
        return LibrarySearchCache.read("sand", stamp: stamp)?.map(\.title) == ["Dune"]
    }())
    check("a different stamp answers nothing", {
        LibrarySearchCache.write(hits, for: "sand", stamp: stamp)
        return LibrarySearchCache.read("sand", stamp: stamp + 1) == nil
    }())
    check("a different query answers nothing", LibrarySearchCache.read("spice", stamp: stamp) == nil)
    check("a query again writes the same answer", {
        LibrarySearchCache.write(hits, for: "sand", stamp: stamp)
        LibrarySearchCache.write(hits, for: "sand", stamp: stamp)
        return LibrarySearchCache.read("sand", stamp: stamp)?.count == 1
    }())
    check("a query with a slash in it is kept too, not looked for in a folder", {
        LibrarySearchCache.write(hits, for: "a/b", stamp: stamp)
        return LibrarySearchCache.read("a/b", stamp: stamp)?.map(\.title) == ["Dune"]
    }())
}
