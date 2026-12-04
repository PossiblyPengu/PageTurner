import Foundation

/// What an import says when it is done.
///
/// A book already on the shelf is not a failure: nothing was lost, the reader's pick just met a book they have — so it is
/// said in its own alert ("Already in Your Library"), while what really went wrong keeps the failure title. When a batch
/// has both, the failure leads and the duplicates are still named, so nothing a pick did goes unsaid. Pure, so
/// `ios/Checks` runs it.
struct ImportReport: Equatable {
    /// Books already on the shelf, by title.
    var duplicates: [String] = []
    /// Files that could not be added, as "name: what went wrong".
    var failures: [String] = []

    var isEmpty: Bool { duplicates.isEmpty && failures.isEmpty }

    var title: String {
        guard failures.isEmpty else {
            return failures.count == 1 ? "Couldn’t Add a File" : "Couldn’t Add \(failures.count) Files"
        }
        return "Already in Your Library"
    }

    var message: String {
        var lines = duplicates.map { "“\($0)” is already in your library." }
        lines.append(contentsOf: failures)
        return lines.joined(separator: "\n")
    }
}
