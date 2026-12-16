import Foundation

/// The colours a passage can be highlighted in.
enum HighlightColor: String, CaseIterable, Identifiable {
    case yellow, green, blue, pink, purple

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// What a highlight made before colours existed (no colour saved) shows as.
    static let standard = HighlightColor.yellow

    init(saved: String?) {
        self = saved.flatMap(HighlightColor.init(rawValue:)) ?? .standard
    }
}

/// A book's highlights and notes as Markdown, to share or paste into another app — and the Highlights screen's export of
/// what is shown there, across books.
enum HighlightExport {
    static func markdown(title: String, author: String, highlights: [Highlight]) -> String {
        var lines = ["# \(title)"]
        if !author.isEmpty { lines += ["", "*\(author)*"] }

        // in reading order; the ones with no place go last, oldest first
        let ordered = highlights.sorted {
            ($0.progression ?? .infinity, $0.createdAt) < ($1.progression ?? .infinity, $1.createdAt)
        }
        for highlight in ordered {
            let block = block(highlight)
            guard !block.isEmpty else { continue }
            lines += ["", "---", ""]
            lines += block
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// One book's part of the Highlights screen and its export: the book, its title and author, and the highlights of
    /// its that are shown.
    struct Part: Identifiable {
        /// The book's id — the screen's own, so two books of one title stand apart.
        let id: UUID
        var title: String
        var author: String
        var highlights: [Highlight]

        init(id: UUID = UUID(), title: String, author: String, highlights: [Highlight]) {
            self.id = id
            self.title = title
            self.author = author
            self.highlights = highlights
        }
    }

    /// The highlights shown on the Highlights screen, grouped under their books as the shared Markdown writes them and as
    /// the screen draws them with Group by Book on: each book's highlights newest first, a book kept only while one of its
    /// highlights is shown (`block`), and the book whose newest highlight is newest first. `parts` are one a book, their
    /// highlights whatever the screen's search words and colour filter let through. Pure, so `Checks` runs it; the screen
    /// draws these parts and `shown(_:)` writes them.
    static func grouped(_ parts: [Part]) -> [Part] {
        parts
            .map { part in
                var part = part
                part.highlights = part.highlights
                    .filter { !block($0).isEmpty }
                    .sorted { $0.createdAt > $1.createdAt }
                return part
            }
            .filter { !$0.highlights.isEmpty }
            .sorted { ($0.highlights[0].createdAt) > ($1.highlights[0].createdAt) }
    }

    /// The Highlights screen's export: the highlights shown there, across books, as Markdown. A heading for each book —
    /// its title, then its author — and under it each highlight and its note, newest first; the book whose newest
    /// highlight is newest comes first (`grouped`). Only the parts handed over are written (what the screen's search words
    /// and colour filter let through); a book with nothing in it has no heading, and nothing shown writes nothing.
    static func shown(_ parts: [Part]) -> String {
        let written = grouped(parts)
        var lines: [String] = []
        for part in written {
            if !lines.isEmpty { lines.append("") }
            lines.append("# \(part.title)")
            if !part.author.isEmpty { lines += ["", "*\(part.author)*"] }
            for highlight in part.highlights {
                lines += ["", "---", ""]
                lines += block(highlight)
            }
        }
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    /// One highlight and its note, as its block: a quote, the note, and the place it was made. Nothing for a highlight
    /// with neither text nor note — there is nothing to write.
    private static func block(_ highlight: Highlight) -> [String] {
        let text = highlight.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = highlight.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty || !note.isEmpty else { return [] }
        var lines: [String] = []
        if !text.isEmpty {
            // a quote block: every line prefixed, blank lines kept inside it
            lines += text.components(separatedBy: .newlines).map { $0.isEmpty ? ">" : "> \($0)" }
        }
        if !note.isEmpty {
            lines += text.isEmpty ? [] : [""]
            lines.append("**Note:** \(note)")
        }
        var place: [String] = []
        if let chapter = highlight.chapter?.trimmingCharacters(in: .whitespaces), !chapter.isEmpty {
            place.append(chapter)
        }
        if let progression = highlight.progression {
            place.append("\(Int((min(max(progression, 0), 1) * 100).rounded()))%")
        }
        if !place.isEmpty { lines += ["", "*\(place.joined(separator: " · "))*"] }
        return lines
    }

    /// A file name for the export: "Dune – Highlights.md", with anything a file
    /// system dislikes taken out.
    static func fileName(for title: String) -> String {
        "\(cleaned(title)) – Highlights.md"
    }

    /// The file name for the Highlights screen's export: the one book's title when every highlight shown is its own
    /// ("Dune — highlights.md"), else the app's own ("Pageturner — highlights.md"); cleaned as `fileName(for:)` does.
    static func fileName(showing parts: [Part]) -> String {
        let named = grouped(parts)
        let title = named.count == 1 ? (named.first?.title ?? "") : "Pageturner"
        return "\(cleaned(title)) — highlights.md"
    }

    /// A title made fit for a file name, and "Book" when nothing is left.
    private static func cleaned(_ title: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        var base = title.components(separatedBy: bad).joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if base.isEmpty { base = "Book" }
        return String(base.prefix(80))
    }
}
