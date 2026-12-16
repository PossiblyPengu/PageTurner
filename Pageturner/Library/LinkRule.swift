import Foundation

/// What a link is, from its address alone: a book file the importer takes (an EPUB, a PDF, a zip of books, an
/// audiobook), a catalogue (an `.opds` feed, which opens the online catalogues instead of downloading), or neither.
/// Pure, so the checks can work it out — what a server says about the file is never asked here.
enum LinkRule {
    /// The kinds of file a link may name, as the importer knows them: what the picker offers (`LibraryView`), and
    /// the rest of the extensions an import reads (a comic, a text, a book made from one).
    static let bookExtensions: Set<String> = [
        "epub", "pdf", "zip", "cbz", "fb2", "fbz", "txt", "md", "markdown", "rtf", "html", "htm",
    ]

    /// Whether a file that came down is a web page standing in for the book — a sign-in or quota page answering 200
    /// with HTML — rather than the book. Not when the link named a web page (`.html`, `.htm`): that book *is* HTML,
    /// and a server sends it as `text/html`, so every one of them was refused.
    static func refusesWebPage(contentType: String?, name: String) -> Bool {
        guard contentType?.lowercased().contains("text/html") == true else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return ext != "html" && ext != "htm"
    }

    enum Kind: Equatable {
        /// A book file, in the extension it comes as.
        case book(String)
        /// A catalogue: the online catalogues open instead.
        case catalogue
    }

    /// What `url` is, or nil for an address the importer has nothing to do with: another scheme (`mailto:`, `file:`,
    /// the app's own), a link ending in a slash (a page, not a file), or a name with no extension it takes. A
    /// catalogue is `/opds` at the end of an address as often as `catalog.opds` — the path itself names it.
    static func kind(of url: URL) -> Kind? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else {
            return nil
        }
        // a link ending in a slash is a page, not a file — even one whose last part carries an extension:
        // `URL.path` drops the trailing slash, so the address itself says where the path ends
        if let path = url.absoluteString.split(separator: "?", maxSplits: 1).first?
            .split(separator: "#", maxSplits: 1).first, path.hasSuffix("/") {
            return nil
        }
        let last = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        if last == "opds" || ext == "opds" { return .catalogue }
        guard bookExtensions.contains(ext) || Book.audioExtensions.contains(ext) else { return nil }
        return .book(ext)
    }

    /// A typed address as a URL: "https://" is added when the text names no scheme at all (a pasted
    /// "gutenberg.org/ebooks/2701.epub"). Nil when it names no host — a word, or half an address.
    static func url(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // a scheme is a word and a colon before the first slash: "https:", "mailto:", "pageturner:"
        let named = trimmed.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) != nil
        guard let url = URL(string: named ? trimmed : "https://" + trimmed), url.host != nil else { return nil }
        return url
    }

    /// The name the file lands under: the address's last part, as a file name is written — its percent escapes
    /// undone, and the characters a file system refuses turned into spaces. Nil when it names no file.
    static func name(of url: URL) -> String? {
        guard !url.pathExtension.isEmpty else { return nil }
        let raw = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        let cleaned = raw.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|"))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// How far a download has got, 0…1 — nil while the server has said nothing about its size (a chunked answer),
    /// so the bar shows a spinner rather than a ribbon at nothing.
    static func fraction(received: Int64, total: Int64?) -> Double? {
        guard let total, total > 0, received >= 0 else { return nil }
        return min(1, Double(received) / Double(total))
    }

    /// What a refused link says: the server's answer, in the words the reader would use — the same wording a
    /// catalogue's own refusal gets (`OPDSError`).
    static func failure(for status: Int) -> String {
        switch status {
        case 401, 403: return "The server wants a username and password."
        case 404, 410: return "The server has no such file."
        case 429: return "The server is asking to be left alone for a moment."
        case 500 ... 599: return "The server could not give the file (it answered \(status))."
        default: return "The server answered \(status)."
        }
    }
}
