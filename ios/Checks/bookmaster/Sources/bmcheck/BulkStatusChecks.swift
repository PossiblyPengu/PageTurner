import Foundation

/// What a selection is offered by Status ▸, and when it asks first (`BulkStatus`).
func bulkStatusChecks() {
    section("Status for a selection")

    func book(_ title: String) -> Book {
        Book(id: UUID(), title: title, author: "Ursula K. Le Guin", fileName: "x.epub",
             fileNames: ["x.epub"], addedAt: Date(timeIntervalSince1970: 1_780_000_000))
    }
    func at(_ progress: Double, status: String? = nil) -> Book {
        var b = book("T")
        b.progression = progress
        b.bmStatus = status
        return b
    }

    let none = BulkStatus.offer(for: [], linked: true)
    check("a selection with nothing in it offers nothing", none.isEmpty)

    let unlinked = BulkStatus.offer(for: [at(0.4)], linked: false)
    check("unlinked, finished is the only thing here to say",
          unlinked == BulkStatus.Offer(wantToRead: false, reading: false, finished: true), "\(unlinked)")

    let linked = BulkStatus.offer(for: [at(0.4), at(0)], linked: true)
    check("linked, all three are offered", linked == BulkStatus.Offer(wantToRead: true, reading: true, finished: true),
          "\(linked)")

    let reading = BulkStatus.offer(for: [at(0.4, status: "reading"), at(0.2, status: "reading")], linked: true)
    check("books that are all Reading are not offered Reading", !reading.reading)
    check("and the rest still are", reading.wantToRead && reading.finished)

    let wtr = BulkStatus.offer(for: [at(0, status: "want_to_read")], linked: true)
    check("a book already Want to Read is not sent there again", !wtr.wantToRead)
    check("but its own shelf can still be left", wtr.reading)

    let mixed = BulkStatus.offer(for: [at(0, status: "want_to_read"), at(0.3)], linked: true)
    check("one that is not is enough to offer it", mixed.wantToRead)

    let finished = BulkStatus.offer(for: [at(1), at(0.999)], linked: true)
    check("finished books are not marked finished", !finished.finished)
    check("but a book at 0.9 still is", BulkStatus.offer(for: [at(0.9)], linked: true).finished)

    check("an unstarted book is moved to Want to Read without a question",
          !BulkStatus.asksBeforeWantToRead([at(0), at(0)]))
    check("a place in one is worth asking about", BulkStatus.asksBeforeWantToRead([at(0), at(0.3)]))
    check("a book only just started counts too", BulkStatus.asksBeforeWantToRead([at(0.002)]))
}
