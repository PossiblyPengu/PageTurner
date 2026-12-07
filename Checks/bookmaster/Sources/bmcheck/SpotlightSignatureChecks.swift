import Foundation

/// What makes Spotlight index a book again (`SpotlightSignature`): its details, and the jacket it shows.
func spotlightSignatureChecks() {
    section("What reindexes a Spotlight entry")

    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("spotlight-checks-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: folder) }
    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

    func book(_ title: String) -> Book {
        Book(id: UUID(), title: title, author: "Ursula K. Le Guin", fileName: "x.epub",
             fileNames: ["x.epub"], addedAt: Date(timeIntervalSince1970: 1_780_000_000))
    }

    let one = book("A Wizard of Earthsea")
    let two = book("The Tombs of Atuan")
    let cover = folder.appendingPathComponent("\(one.id.uuidString).jpg")
    try? Data(repeating: 0x11, count: 400).write(to: cover)

    func signature(_ books: [Book], covers: [UUID: URL] = [:]) -> [String] {
        SpotlightSignature.of(books) { covers[$0.id] }
    }

    let both = signature([one, two], covers: [one.id: cover])
    check("a book with a jacket and one without are told apart", both.count == 2 && both[0] != both[1], "\(both)")
    check("the same library twice is the same key", signature([one, two], covers: [one.id: cover]) == both)

    var renamed = one
    renamed.title = "Earthsea"
    let afterTitle = signature([renamed, two], covers: [one.id: cover])
    check("a new title is a new key", afterTitle[0] != both[0], afterTitle[0])
    check("and leaves the other books alone", afterTitle[1] == both[1])

    // the reader picks a jacket: the file is written again, under the same name
    try? Data(repeating: 0x22, count: 900).write(to: cover)
    let afterJacket = signature([one, two], covers: [one.id: cover])
    check("a jacket written again is a new key", afterJacket[0] != both[0], afterJacket[0])
    check("the book without a cover is not dragged along", afterJacket[1] == both[1])

    // the same jacket, now a png: its place in the key changes too
    let png = folder.appendingPathComponent("\(one.id.uuidString).png")
    try? Data(repeating: 0x22, count: 900).write(to: png)
    let asPNG = signature([one, two], covers: [one.id: png])
    check("a jacket under another name is a new key", asPNG[0] != afterJacket[0], asPNG[0])

    try? fm.removeItem(at: cover)
    try? fm.removeItem(at: png)
    let without = signature([one, two], covers: [one.id: cover])
    check("a cover file gone is a new key", without[0] != asPNG[0], without[0])
    check("a cover that stays gone is the same key twice", signature([one, two], covers: [one.id: cover]) == without)
    check("a missing file stamps nothing", SpotlightSignature.stamp(of: cover) == "")
}
