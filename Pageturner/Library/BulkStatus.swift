import Foundation

/// What the select bar's Status ▸ offers a selection, and whether it asks before a place is thrown away.
///
/// One book's hold menu hides what the book already is; a batch does the same — an entry every ticked book already has
/// would change nothing. Want to Read and Reading are BookMaster's shelf, so they are offered only while it is linked.
/// Set Aside and Pick It Up Again are this phone's own (`SetAside`). Pure, so `Checks` runs it.
enum BulkStatus {
    struct Offer: Equatable {
        var wantToRead = false
        var reading = false
        var finished = false
        var setAside = false
        var pickUp = false
        var isEmpty: Bool { !wantToRead && !reading && !finished && !setAside && !pickUp }
    }

    /// A book this far through counts as finished — the app marks one at 1, BookMaster's roundings can land short.
    static let finishedMargin = 0.995

    /// A book at 0 is not started; a place worth keeping is what asks a question.
    static let startedMargin = 0.001

    /// What the selection offers: a shelf move while BookMaster is linked, finished for any book that is not, and set
    /// aside — or picked up again — for any that can be.
    static func offer(for books: [Book], linked: Bool) -> Offer {
        var offer = Offer()
        guard !books.isEmpty else { return offer }
        offer.wantToRead = linked && books.contains { $0.bmStatus != BMShelfStatus.wantToRead.rawValue }
        offer.reading = linked && books.contains { $0.bmStatus != BMShelfStatus.reading.rawValue }
        offer.finished = books.contains { ($0.progression ?? 0) < finishedMargin }
        offer.setAside = books.contains { SetAside.canSet($0) }
        offer.pickUp = books.contains { $0.setAside }
        return offer
    }

    /// Want to Read forgets a place, so a selection that has one asks first — `BookCellDialogs` asks for one book.
    static func asksBeforeWantToRead(_ books: [Book]) -> Bool {
        books.contains { ($0.progression ?? 0) > startedMargin }
    }
}

/// A book set aside: one the reader has stopped reading, without finishing it. The mark is kept with the book in the
/// library catalogue and is never sent to BookMaster, so it is this phone's own beside the shelves BookMaster keeps.
///
/// A book set aside is not one the reader is reading (`isReading`): it is left out of the book you are in on the
/// Reading tab, the ones under Also reading, the library's Reading shelf and the book the reminder names. Its place is
/// kept (so picking it up again goes back to where the reader stopped), it is not finished, and the streak, the plans
/// and the reminders go on counting it either way. Picking it up again, reading on or finishing it clears the mark;
/// starting it over clears it too. Pure, so `Checks` runs it.
enum SetAside {
    /// How far the place must have moved on to count as reading on: a hair — any page is far more — so a place
    /// reported a shade differently than it stood is not reading.
    static let readOnMargin = 0.0005

    /// A book can be set aside while it is not finished — a finished book is not set aside, and finishing one clears
    /// the mark — and only while it is not one already.
    static func canSet(_ book: Book) -> Bool {
        !book.setAside && (book.progression ?? 0) < BulkStatus.finishedMargin
    }

    /// Whether the book is one the reader is reading: begun, not finished, and not set aside — the book you are in on
    /// the Reading tab (`LibraryStore.continueBook`), the others under Also reading, the library's Reading shelf and
    /// the book the reminder names.
    static func isReading(_ book: Book) -> Bool {
        let p = book.progression ?? 0
        return !book.setAside && p > BulkStatus.startedMargin && p < BulkStatus.finishedMargin
    }

    /// Set the book aside. Nothing else about it moves: the place stays where the reader stopped.
    static func set(_ book: inout Book) {
        guard canSet(book) else { return }
        book.setAside = true
    }

    /// Pick it up again: the mark goes and the place stays where the reader stopped.
    static func pickUp(_ book: inout Book) {
        book.setAside = false
    }

    /// Finishing the book, or starting it over, clears the mark: a book that reached its end is finished instead, and
    /// one started from its beginning is not one the reader stopped.
    static func clear(_ book: inout Book) {
        book.setAside = false
    }

    /// A place written to the book: read to its end it is finished, not set aside, so the mark goes.
    static func cleared(at progress: Double, _ book: inout Book) {
        guard progress >= BulkStatus.finishedMargin else { return }
        book.setAside = false
    }

    /// The place moved on — the reader read (or listened) on from where the book stood when it was set aside, by more
    /// than a hair: it is being read again, so the mark goes. A place that has not moved, moved back a page, or is
    /// no number the app can read, leaves the mark alone.
    static func readOn(from stood: Double?, to now: Double?, _ book: inout Book) {
        guard book.setAside else { return }
        let before = stood ?? 0, after = now ?? 0
        guard before.isFinite, after.isFinite, after - before >= readOnMargin else { return }
        book.setAside = false
    }
}
