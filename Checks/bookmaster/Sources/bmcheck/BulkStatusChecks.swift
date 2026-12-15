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
    func aside(_ progress: Double) -> Book {
        var b = at(progress)
        SetAside.set(&b)
        return b
    }

    let none = BulkStatus.offer(for: [], linked: true)
    check("a selection with nothing in it offers nothing", none.isEmpty)

    let unlinked = BulkStatus.offer(for: [at(0.4)], linked: false)
    check("unlinked, finished is the only shelf thing here to say",
          unlinked == BulkStatus.Offer(wantToRead: false, reading: false, finished: true, setAside: true),
          "\(unlinked)")

    let linked = BulkStatus.offer(for: [at(0.4), at(0)], linked: true)
    check("linked, all three are offered",
          linked == BulkStatus.Offer(wantToRead: true, reading: true, finished: true, setAside: true),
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

    section("Set aside")

    var a = at(0.4)
    SetAside.set(&a)
    check("a book part way through is set aside", a.setAside)
    check("its place is kept, so picking it up goes back to where it stopped", a.progression == 0.4)

    var started = at(0)
    SetAside.set(&started)
    check("a book not started can be set aside too", started.setAside)

    var done = at(1)
    SetAside.set(&done)
    check("a finished book is not set aside", !done.setAside)

    var nearly = at(0.999)
    SetAside.set(&nearly)
    check("a book at 99.9% is finished, not set aside", !nearly.setAside)

    check("a book at the finished margin is finished too", !SetAside.canSet(at(BulkStatus.finishedMargin)))

    var up = aside(0.4)
    SetAside.pickUp(&up)
    check("picking it up again clears the mark", !up.setAside)
    check("…and the place is kept", up.progression == 0.4)

    var fin = aside(0.4)
    SetAside.clear(&fin)
    check("finishing it clears the mark", !fin.setAside)

    var again = aside(0.4)
    SetAside.clear(&again)
    check("starting it over clears the mark too", !again.setAside)

    var shortOfEnd = aside(0.4)
    SetAside.cleared(at: 0.5, &shortOfEnd)
    check("a place short of its end is not finishing it", shortOfEnd.setAside)
    SetAside.cleared(at: 1, &shortOfEnd)
    check("read to its end, the mark is cleared", !shortOfEnd.setAside && shortOfEnd.progression == 0.4)

    section("The book you are in")
    check("a book part way through is one you are reading", SetAside.isReading(at(0.4)))
    check("one not started, one finished and one set aside are not",
          !SetAside.isReading(at(0)) && !SetAside.isReading(at(1))
              && !SetAside.isReading(at(BulkStatus.finishedMargin)) && !SetAside.isReading(aside(0.4)))
    var picked = aside(0.4)
    SetAside.pickUp(&picked)
    check("picked up again, it is one you are reading once more", SetAside.isReading(picked))

    var on = aside(0.4)
    SetAside.readOn(from: 0.4, to: 0.41, &on)
    check("read on a page, it is one you are reading again", !on.setAside)
    var same = aside(0.4)
    SetAside.readOn(from: 0.4, to: 0.4, &same)
    check("a place that has not moved leaves the mark", same.setAside)
    var back = aside(0.4)
    SetAside.readOn(from: 0.4, to: 0.39, &back)
    check("a page back leaves the mark where it was", back.setAside)
    var hair = aside(0.4)
    SetAside.readOn(from: 0.4, to: 0.4 + SetAside.readOnMargin / 2, &hair)
    check("a hair's difference — the place a book opens at — is not reading on", hair.setAside)
    var odd = aside(0.4)
    SetAside.readOn(from: .nan, to: 0.5, &odd)
    check("a place the app cannot read is no reading on either", odd.setAside)
    var fresh = at(0)
    SetAside.set(&fresh)
    SetAside.readOn(from: fresh.progression, to: 0.02, &fresh)
    check("a book set aside unstarted is brought back when it is started", !fresh.setAside)
    var unplaced = aside(0.4)
    SetAside.readOn(from: nil, to: 0.2, &unplaced)
    check("one with no place before reads on into one too", !unplaced.setAside)

    let only = BulkStatus.offer(for: [aside(0.4)], linked: false)
    check("a selection of a set-aside book offers Pick It Up Again, not Set Aside again",
          only.pickUp && !only.setAside, "\(only)")

    let both = BulkStatus.offer(for: [aside(0.4), at(0.2)], linked: false)
    check("a selection with one to set aside and one set aside offers both",
          both.setAside && both.pickUp, "\(both)")

    let allDone = BulkStatus.offer(for: [at(1), at(0.999)], linked: false)
    check("finished books offer neither", !allDone.setAside && !allDone.pickUp && allDone.isEmpty, "\(allDone)")
}
