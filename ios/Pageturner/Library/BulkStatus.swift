import Foundation

/// What the select bar's Status ▸ offers a selection, and whether it asks before a place is thrown away.
///
/// One book's hold menu hides what the book already is; a batch does the same — an entry every ticked book already has
/// would change nothing. Want to Read and Reading are BookMaster's shelf, so they are offered only while it is linked.
/// Pure, so `ios/Checks` runs it.
enum BulkStatus {
    struct Offer: Equatable {
        var wantToRead = false
        var reading = false
        var finished = false
        var isEmpty: Bool { !wantToRead && !reading && !finished }
    }

    /// A book this far through counts as finished — the app marks one at 1, BookMaster's roundings can land short.
    static let finishedMargin = 0.995

    /// A book at 0 is not started; a place worth keeping is what asks a question.
    static let startedMargin = 0.001

    /// What the selection offers: a shelf move while BookMaster is linked, and finished for any book that is not.
    static func offer(for books: [Book], linked: Bool) -> Offer {
        var offer = Offer()
        guard !books.isEmpty else { return offer }
        offer.wantToRead = linked && books.contains { $0.bmStatus != BMShelfStatus.wantToRead.rawValue }
        offer.reading = linked && books.contains { $0.bmStatus != BMShelfStatus.reading.rawValue }
        offer.finished = books.contains { ($0.progression ?? 0) < finishedMargin }
        return offer
    }

    /// Want to Read forgets a place, so a selection that has one asks first — `BookCellDialogs` asks for one book.
    static func asksBeforeWantToRead(_ books: [Book]) -> Bool {
        books.contains { ($0.progression ?? 0) > startedMargin }
    }
}
