import AVFoundation
import Foundation
import ImageIO
import ReadiumShared
import ReadiumZIPFoundation
import SwiftUI
import UIKit

struct Bookmark: Identifiable, Codable, Hashable {
    let id: UUID
    /// Chapter/excerpt shown in the list.
    var title: String
    /// Position, as a Readium `Locator` in JSON.
    var locatorJSON: String
    /// 0…1 through the whole book when saved.
    var progression: Double?
    /// The moment in an audiobook, in seconds from the start of the book, for a bookmark made in the player;
    /// nil for a page's bookmark.
    var audioPosition: TimeInterval?
    var createdAt: Date
    /// What the reader wrote about the page, if anything (`BookmarkNote`).
    var note: String?
    /// The colour the bookmark is marked in (`HighlightColor`'s raw value); nil is the standard yellow.
    var color: String?

    init(id: UUID = UUID(), title: String, locatorJSON: String, progression: Double?,
         audioPosition: TimeInterval? = nil, createdAt: Date = Date(),
         note: String? = nil, color: String? = nil) {
        self.id = id
        self.title = title
        self.locatorJSON = locatorJSON
        self.progression = progression
        self.audioPosition = audioPosition
        self.createdAt = createdAt
        self.note = note
        self.color = color
    }
}

/// Dates in library.json and in backups. The catalogue is written as seconds since
/// 1970 (and the old web app's backups as milliseconds), but earlier builds wrote and
/// read Foundation's default — seconds since 2001 — and a mismatch between the two
/// moved every date forward 31 years with each save.
enum StoredDate {
    /// 2001-01-01 minus 1970-01-01, in seconds: how far one mismatched save moves a date.
    private static let referenceGap: TimeInterval = 978_307_200

    static func read(_ raw: Double?, now: Date = Date()) -> Date? {
        guard let raw, raw.isFinite else { return nil }
        // seconds now ≈ 1.7e9, milliseconds ≈ 1.7e12, so 1e11 cleanly separates them
        var date: Date
        if raw > 1e11 {
            date = Date(timeIntervalSince1970: raw / 1000)
        } else if raw >= 946_684_800 {
            // 2000-01-01 in 1970-based seconds: anything under it can't be a real
            // 1970-based date, so it is read as an early build's 2001-based one
            date = Date(timeIntervalSince1970: raw)
        } else if raw > 0 {
            date = Date(timeIntervalSinceReferenceDate: raw)
        } else {
            return nil
        }
        // nothing in the library was made in the future — a date that is was moved on by
        // whole gaps, so walk it back
        let limit = now.addingTimeInterval(86_400)
        var walks = 0
        while date > limit, walks < 12 {
            date = date.addingTimeInterval(-referenceGap)
            walks += 1
        }
        return date > limit ? nil : date
    }
}

/// Numbers out of a file. The catalogue is normally written by the app, but a corrupt write, a hand-edited
/// library.json or a foreign backup can hold a NaN, an infinity, or a number past the end — and `Int(_:)` on
/// one of those is a crash, while the player and the progress rings can do nothing with them either.
enum StoredNumber {
    static func read(_ raw: Double?, in range: ClosedRange<Double>) -> Double? {
        guard let raw, raw.isFinite, range.contains(raw) else { return nil }
        return raw
    }
}

/// A place marked in an audiobook.
struct AudioClip: Identifiable, Codable, Hashable {
    var id = UUID()
    /// Seconds from the start of the book.
    var time: TimeInterval
    var chapter: String?
    var note = ""
    /// Seconds since 1970.
    var created: Double = Date().timeIntervalSince1970

    var createdAt: Date { Date(timeIntervalSince1970: created) }
}

struct Book: Identifiable, Codable, Hashable {
    /// Extensions AVPlayer handles directly (m4b/m4a are MPEG-4 audio).
    static let audioExtensions: Set<String> = [
        "m4b", "m4a", "mp3", "aac", "wav", "flac", "ogg", "oga", "opus", "caf",
    ]

    let id: UUID
    var title: String
    var author: String
    /// File name inside the Books folder — the first track for audiobooks.
    var fileName: String
    /// All tracks, in play order. Equals `[fileName]` for single-file books.
    var fileNames: [String] = []
    /// Original track display names (audiobooks import as `<id>-<n>.<ext>`,
    /// so the source basenames are kept here for the chapter picker).
    var trackTitles: [String] = []
    var addedAt: Date
    var lastOpenedAt: Date?
    /// Reading position, as a Readium `Locator` in JSON.
    var locatorJSON: String?
    /// Audiobook position in seconds from the start of the first track.
    var audioPosition: TimeInterval?
    /// 0…1 through the whole book.
    var progression: Double?
    var bookmarks: [Bookmark] = []
    var highlights: [Highlight] = []
    /// The BookMaster shelf row this book is pinned to, once a push has made one.
    var bookmasterId: String?
    /// What BookMaster's shelf says about this book (status, rating, how far
    /// it thinks you are, whether it is queued up next) — display only.
    var bmStatus: String?
    var bmRating: Int?
    var bmRemotePercent: Double?
    var bmUpNext: Bool?
    /// A blurb for the detail page — from the EPUB's own metadata or an online lookup.
    var bookDescription: String?
    var year: String?
    var isbn: String?
    /// Open Library work id ("OL45804W") — what BookMaster keeps on its catalogue rows.
    var openLibraryId: String?
    /// A real page count, learned on open — a PDF's pages, a page-listed
    /// EPUB's print pages. Pushed to BookMaster as `total_pages` so the
    /// percent can be said in pages there.
    var pages: Int?
    /// Where its chapters begin, learned when it was opened (`ChapterCache`): kept, so a second open reads them back
    /// instead of locating every contents entry again. The first file's size and date decide whether it still fits.
    var chapterCache: ChapterCache?
    /// Names of the shelves this book is on.
    var collections: [String] = []
    /// When the "pick up where BookMaster has you" offer was last declined for this book.
    var resumeDismissedAt: Date?
    /// The series the book belongs to and its place in it, when the file says.
    var series: String?
    var seriesIndex: Double?
    /// The speed this audiobook is played at, kept per book.
    var audioRate: Double?
    /// Places marked in an audiobook, with an optional note.
    var audioClips: [AudioClip] = []
    /// Words and phrases saved from the book to look up later.
    var words: [SavedWord] = []
    /// Set when the book was added from Google Drive: the Drive files it is made of. Its files come down when asked
    /// for (`DriveDownloads`), and the book stays in the library, with its place, whether they are on the device or not.
    var drive: GoogleDrive.Source?
    /// The PDF this book is the text version of (`makeTextVersion`), and where each of its pages begins in this
    /// book — what the reader's switch between the two goes by.
    var textVersionOf: UUID?
    var pageSpots: [PDFText.PageSpot]?
    /// Its file was removed on purpose to free the space (a finished book, most often): the book stays — place,
    /// highlights, notes, rating — and is read again when its file is given back (`LibraryStore.relink`). Without
    /// it, a book with no file looks like one whose file went missing.
    var fileRemoved: Bool = false
    /// Set aside: the reader has stopped reading it, without finishing it (`SetAside`). Kept with the book in this
    /// catalogue and never sent to BookMaster; the place is kept, so picking it up again goes back to where they
    /// stopped. Finishing the book or starting it over clears it.
    var setAside: Bool = false
    /// The date the reader means to finish the book by, in seconds since 1970 — the plan Book Info's Finish By… makes,
    /// which the Reading tab says under its ribbon. Nil when no date is set; a date that has gone and a book that is
    /// finished both clear it (`FinishPlan.isStale`).
    var planDue: Double?
    /// What kind of cover the book wears and since when (`CoverRule`): `pick` for one the reader chose, `file` for the
    /// art in its own file, `found` for a lookup's. Nil on a cover from before the rule, which counts as the file's.
    /// `coverSquare` is nil until the cover has been measured.
    var coverSource: String?
    var coverAt: Double?
    var coverSquare: Bool?
    /// The covers this book wore before its current one, newest first (`CoverHistory`). Kept on this phone only, so a
    /// pick can be undone; never sent to BookMaster.
    var coverHistory: [CoverHistory.Entry] = []

    var ext: String { fileName.split(separator: ".").last.map(String.init)?.lowercased() ?? "" }
    /// The local name keeps the file's extension, except Drive parts whose Drive name
    /// had none — then the parts' own names say whether the book is audio.
    var isAudio: Bool {
        Self.audioExtensions.contains(ext)
            || (drive?.parts.contains { Self.audioExtensions.contains(($0.name as NSString).pathExtension.lowercased()) } ?? false)
    }
}

/// A word or short phrase saved from a book, with the line it was found in.
struct SavedWord: Identifiable, Codable, Hashable {
    let id: UUID
    var word: String
    /// A little of the text either side of it, cut at word edges.
    var context: String?
    var chapter: String?
    var createdAt: Date
    /// A short definition (`WordStudy.definition`); "" when one was looked for and there is none, nil until then.
    var definition: String?
    /// What the reader wrote it means.
    var meaning: String?
    /// The review's box (`WordStudy.graded`) and when the word is due again; nil before its first review.
    var box: Int?
    var dueAt: Date?

    init(id: UUID = UUID(), word: String, context: String? = nil, chapter: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.word = word
        self.context = context
        self.chapter = chapter
        self.createdAt = createdAt
    }

    /// A selection tidied into a word: spaces collapsed, quotes and stops at the edges dropped (the ones inside, as
    /// in "don't", stay). Nil when nothing is left or it is longer than a short phrase — a sentence is a highlight.
    static func clean(_ selection: String) -> String? {
        let edge = CharacterSet.punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines)
        let trimmed = selection.trimmingCharacters(in: edge)
        let parts = trimmed.split(whereSeparator: \.isWhitespace)
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        let word = parts.joined(separator: " ")
        return word.count <= 48 ? word : nil
    }

    /// "…the weather had turned sullen and grey…": up to `reach` characters either side, started and ended on whole
    /// words, with an ellipsis only where text was cut. Nil when there is nothing around the word.
    static func context(before: String?, word: String, after: String?, reach: Int = 60) -> String? {
        func collapse(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let head = collapse(before ?? ""), tail = collapse(after ?? "")
        guard !head.isEmpty || !tail.isEmpty else { return nil }

        // when text was cut, the partial word at the cut goes with it
        var lead = String(head.suffix(reach))
        let cutLead = head.count > reach
        if cutLead { lead = lead.firstIndex(of: " ").map { String(lead[lead.index(after: $0)...]) } ?? "" }
        var rest = String(tail.prefix(reach))
        let cutRest = tail.count > reach
        if cutRest { rest = rest.lastIndex(of: " ").map { String(rest[..<$0]) } ?? "" }

        // a space joins the word to its neighbours only where the page had one (not after an opening quote)
        let spaceBefore = before?.last?.isWhitespace ?? true
        let spaceAfter = after?.first?.isWhitespace ?? true
        return (cutLead ? "…" : "")
            + (lead.isEmpty ? "" : lead + (spaceBefore ? " " : ""))
            + word
            + (rest.isEmpty ? "" : (spaceAfter ? " " : "") + rest)
            + (cutRest ? "…" : "")
    }
}

struct Highlight: Identifiable, Codable, Hashable {
    let id: UUID
    /// Position + selected text, as a Readium `Locator` in JSON.
    var locatorJSON: String
    /// The selected text, shown in the list.
    var text: String
    var createdAt: Date
    /// A `HighlightColor` raw value. Nil is the standard yellow — what a highlight
    /// made before colours existed has.
    var color: String?
    /// The reader's own note on the passage.
    var note: String?
    /// The chapter it was in and how far through the book (0…1), noted when it
    /// was made — for the export, and to list highlights in reading order.
    var chapter: String?
    var progression: Double?
    /// Whether it has been sent to BookMaster as a quote — so "send new highlights" never sends one twice.
    var quoted: Bool?

    init(
        id: UUID = UUID(), locatorJSON: String, text: String, createdAt: Date = Date(),
        color: String? = nil, note: String? = nil, chapter: String? = nil, progression: Double? = nil,
        quoted: Bool? = nil
    ) {
        self.id = id
        self.locatorJSON = locatorJSON
        self.text = text
        self.createdAt = createdAt
        self.color = color
        self.note = note
        self.chapter = chapter
        self.progression = progression
        self.quoted = quoted
    }
}

extension Bookmark {
    /// `createdAt` is read the way the catalogue's other dates are — the default
    /// decoder would take seconds since 1970 as seconds since 2001.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        locatorJSON = try c.decode(String.self, forKey: .locatorJSON)
        progression = try c.decodeIfPresent(Double.self, forKey: .progression)
        // a bookmark kept before the player marked places in an audiobook has no moment there
        audioPosition = StoredNumber.read(try? c.decodeIfPresent(Double.self, forKey: .audioPosition),
                                          in: 0 ... 1_000_000_000)
        createdAt = StoredDate.read(try? c.decodeIfPresent(Double.self, forKey: .createdAt)) ?? Date()
        // a bookmark kept before notes and colours existed has neither
        note = try c.decodeIfPresent(String.self, forKey: .note)
        color = try c.decodeIfPresent(String.self, forKey: .color)
    }
}

extension Highlight {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        locatorJSON = try c.decode(String.self, forKey: .locatorJSON)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        createdAt = StoredDate.read(try? c.decodeIfPresent(Double.self, forKey: .createdAt)) ?? Date()
        color = try c.decodeIfPresent(String.self, forKey: .color)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        chapter = try c.decodeIfPresent(String.self, forKey: .chapter)
        progression = try c.decodeIfPresent(Double.self, forKey: .progression)
        quoted = try c.decodeIfPresent(Bool.self, forKey: .quoted)
    }
}

/// A bookmark's note and colour, named and picked from a small sheet over the page (`BookmarkNoteSheet`) or from the
/// Bookmarks list. A note emptied removes it; the standard yellow is kept as no colour at all, exactly as a
/// highlight's is (`HighlightNote`). Pure, so `Checks` runs it.
enum BookmarkNote {
    /// What a bookmark's row offers: **Edit Note** for one with a note, **Add Note** for one without.
    static func label(_ note: String?) -> String {
        kept(note) == nil ? "Add Note" : "Edit Note"
    }

    /// The field's words as they are kept: spaces and new lines at the edges dropped, and nil when nothing is left.
    static func kept(_ note: String?) -> String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The bookmark's colour as a `HighlightColor`, the standard yellow for one never coloured.
    static func colour(_ bookmark: Bookmark) -> HighlightColor {
        HighlightColor(saved: bookmark.color)
    }

    /// The bookmark with its note and colour as the sheet's Done saves them: the words kept, or no note at all when
    /// the field was emptied, and the colour picked — the standard yellow kept as no colour. Everything else about the
    /// bookmark stays as it was; no colour given leaves the one it had.
    static func saving(_ note: String?, color: HighlightColor? = nil, on bookmark: Bookmark) -> Bookmark {
        var saved = bookmark
        saved.note = kept(note)
        if let color { saved.color = color == .standard ? nil : color.rawValue }
        return saved
    }
}

/// A highlight's note changed without opening its book — the Highlights screen's sheet: what its row offers, what the
/// note field keeps, and the highlight with its note and colour saved. A note emptied removes it, so a highlight with
/// no note has none at all; the standard yellow is kept as no colour at all. Pure, so `Checks` runs it.
enum HighlightNote {
    /// What a highlight's row offers: **Edit Note** for one with a note, **Add Note** for one without.
    static func label(_ note: String?) -> String {
        kept(note) == nil ? "Add Note" : "Edit Note"
    }

    /// The field's words as they are kept: spaces and new lines at the edges dropped, and nil when nothing is left.
    static func kept(_ note: String?) -> String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The highlight with its note and colour as the sheet's Done saves them: the words kept, or no note at all when
    /// the field was emptied, and the colour picked — the standard yellow kept as no colour, as the reader's editor
    /// writes it. Everything else about the highlight stays as it was; no colour leaves the one it had.
    static func saving(_ note: String?, color: HighlightColor? = nil, on highlight: Highlight) -> Highlight {
        var saved = highlight
        saved.note = kept(note)
        if let color { saved.color = color == .standard ? nil : color.rawValue }
        return saved
    }
}

/// A highlight as the Highlights screen copies it, without opening its book: the passage, with its note under it when
/// it has one — and the note alone for a highlight with no text. Nothing to copy for a highlight with neither. Pure,
/// so `Checks` runs it.
enum HighlightCopy {
    /// Whether there is something to copy: a highlight with no text and no note has nothing — its row is not offered
    /// **Copy**.
    static func offers(_ highlight: Highlight) -> Bool {
        words(highlight) != nil
    }

    /// What the pasteboard is given: the passage, a blank line and its note under it when it has one, or the note
    /// alone when the highlight has no text. Nil when there is nothing to copy. Spaces and new lines at the edges of
    /// either are dropped, as the note's own are kept (`HighlightNote.kept`).
    static func words(_ highlight: Highlight) -> String? {
        let passage = highlight.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = HighlightNote.kept(highlight.note) ?? ""
        if passage.isEmpty, note.isEmpty { return nil }
        if passage.isEmpty { return note }
        if note.isEmpty { return passage }
        return passage + "\n\n" + note
    }
}

extension Book {
    /// Older library.json files predate `bookmarks`/`fileNames`/`audioPosition`
    /// — decode leniently so the catalogue keeps loading on the missing keys.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decode(String.self, forKey: .author)
        fileName = try c.decode(String.self, forKey: .fileName)
        func date(_ key: CodingKeys) -> Date? {
            StoredDate.read(try? c.decodeIfPresent(Double.self, forKey: key))
        }
        addedAt = date(.addedAt) ?? Date()
        lastOpenedAt = date(.lastOpenedAt)
        locatorJSON = try c.decodeIfPresent(String.self, forKey: .locatorJSON)
        audioPosition = StoredNumber.read(try? c.decodeIfPresent(Double.self, forKey: .audioPosition), in: 0 ... 1_000_000_000)
        // a place a hair past the end is the end (a rounding at the last page must not read as unread)
        progression = StoredNumber.read(try? c.decodeIfPresent(Double.self, forKey: .progression), in: 0 ... 1.001)
            .map { min($0, 1) }
        bookmarks = try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        highlights = try c.decodeIfPresent([Highlight].self, forKey: .highlights) ?? []
        fileNames = try c.decodeIfPresent([String].self, forKey: .fileNames) ?? [fileName]
        trackTitles = try c.decodeIfPresent([String].self, forKey: .trackTitles) ?? []
        bookmasterId = try c.decodeIfPresent(String.self, forKey: .bookmasterId)
        bmStatus = try c.decodeIfPresent(String.self, forKey: .bmStatus)
        bmRating = try c.decodeIfPresent(Int.self, forKey: .bmRating)
        bmRemotePercent = StoredNumber.read(try? c.decodeIfPresent(Double.self, forKey: .bmRemotePercent), in: 0 ... 100)
        bmUpNext = try c.decodeIfPresent(Bool.self, forKey: .bmUpNext)
        bookDescription = try c.decodeIfPresent(String.self, forKey: .bookDescription)
        year = try c.decodeIfPresent(String.self, forKey: .year)
        isbn = try c.decodeIfPresent(String.self, forKey: .isbn)
        openLibraryId = try c.decodeIfPresent(String.self, forKey: .openLibraryId)
        pages = try c.decodeIfPresent(Int.self, forKey: .pages)
        collections = try c.decodeIfPresent([String].self, forKey: .collections) ?? []
        resumeDismissedAt = date(.resumeDismissedAt)
        series = try c.decodeIfPresent(String.self, forKey: .series)
        seriesIndex = StoredNumber.read(try? c.decodeIfPresent(Double.self, forKey: .seriesIndex), in: 0 ... 10_000)
        audioRate = StoredNumber.read(try? c.decodeIfPresent(Double.self, forKey: .audioRate), in: 0.1 ... 16)
        audioClips = (try? c.decodeIfPresent([AudioClip].self, forKey: .audioClips)) ?? []
        words = (try? c.decodeIfPresent([SavedWord].self, forKey: .words)) ?? []
        drive = try? c.decodeIfPresent(GoogleDrive.Source.self, forKey: .drive)
        textVersionOf = try c.decodeIfPresent(UUID.self, forKey: .textVersionOf)
        pageSpots = try? c.decodeIfPresent([PDFText.PageSpot].self, forKey: .pageSpots)
        fileRemoved = (try? c.decodeIfPresent(Bool.self, forKey: .fileRemoved)) ?? false
        setAside = (try? c.decodeIfPresent(Bool.self, forKey: .setAside)) ?? false
        planDue = StoredDate.read(try? c.decodeIfPresent(Double.self, forKey: .planDue))?.timeIntervalSince1970
        coverSource = (try? c.decodeIfPresent(String.self, forKey: .coverSource)).flatMap { $0 }
            .flatMap { CoverSource(rawValue: $0)?.rawValue }
        coverAt = StoredNumber.read(try? c.decodeIfPresent(Double.self, forKey: .coverAt), in: 0 ... 1e15)
        coverSquare = (try? c.decodeIfPresent(Bool.self, forKey: .coverSquare)).flatMap { $0 }
        coverHistory = (try? c.decodeIfPresent([CoverHistory.Entry].self, forKey: .coverHistory)) ?? []
    }

    /// The cover this book wears, as `CoverRule` weighs it — `hasCover` being whether its cover file is there. A
    /// cover from before the rule counts as the file's own, set at no particular time.
    func coverState(hasCover: Bool) -> CoverState {
        guard hasCover else { return .none }
        return CoverState(source: coverSource.flatMap(CoverSource.init(rawValue:)) ?? .file,
                          at: coverAt ?? 0, square: coverSquare ?? false)
    }

    /// Record what kind of cover the book now wears.
    mutating func noteCover(_ source: CoverSource?, at: Double? = CoverRule.now(), square: Bool?) {
        coverSource = source?.rawValue
        coverAt = source == nil ? nil : at
        coverSquare = source == nil ? nil : square
    }

    /// How a BookMaster push names this book.
    var bookMasterRef: BMBookRef {
        BMBookRef(title: title, author: sendableAuthor(author), isbn: isbn,
                  openLibraryId: openLibraryId, userBookId: bookmasterId,
                  bookDescription: bookDescription, publishedYear: year.flatMap(Int.init),
                  totalPages: pages)
    }
}

extension Book {
    /// The title as a library files it: "The Hobbit" under H (an article alone, or the whole title, stays).
    var sortTitle: String {
        let t = title.trimmingCharacters(in: .whitespaces)
        let lower = t.lowercased()
        for article in ["the ", "an ", "a "] where lower.hasPrefix(article) && t.count > article.count + 1 {
            return String(t.dropFirst(article.count)).trimmingCharacters(in: .whitespaces)
        }
        return t
    }

    /// The author as a library files it, by last name: "Frank Herbert" as "Herbert, Frank"; "A & B" under A;
    /// "Herbert, Frank" as it is.
    var sortAuthor: String {
        var first = author
            .replacingOccurrences(of: " and ", with: "&")
            .split(whereSeparator: { $0 == "&" || $0 == ";" })
            .first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !first.isEmpty else { return first }
        if let comma = first.firstIndex(of: ",") {
            // "Herbert, Frank" is filed already; "Frank Herbert, Brian Herbert" is a list — the first author's
            let head = first[..<comma].trimmingCharacters(in: .whitespaces)
            if !head.contains(" ") { return first }
            first = head
        }
        var words = first.split(separator: " ").map(String.init)
        let suffixes: Set<String> = ["jr.", "jr", "sr.", "sr", "ii", "iii", "iv", "phd", "ph.d.", "md", "m.d."]
        while words.count > 2, suffixes.contains(words[words.count - 1].lowercased()) { words.removeLast() }
        guard words.count >= 2 else { return first }
        // the surname is the last word, with the particles that belong to it ("Le Guin", "van Gogh")
        var cut = words.count - 1
        let particles: Set<String> = ["le", "la", "de", "del", "della", "di", "da", "du", "van", "von", "der", "den", "ten", "ter", "st.", "al", "el"]
        while cut > 1, particles.contains(words[cut - 1].lowercased()) { cut -= 1 }
        return "\(words[cut...].joined(separator: " ")), \(words[..<cut].joined(separator: " "))"
    }
}

// MARK: - The library

/// The library: book files in Documents/Books (visible in the Files app),
/// covers and the catalogue in Application Support.
@MainActor
final class LibraryStore: ObservableObject {
    /// Posted when a book is marked finished: its plan is done with and the notification about it is taken back
    /// (`Reminders` listens). Posted rather than called, so nothing of UIKit is reached from a file the pure checks
    /// compile.
    nonisolated static let plansChanged = Notification.Name("io.github.possiblypengu.readileaf.plans-changed")

    @Published private(set) var books: [Book] = []
    /// Shelves (BookMaster calls them collections) in the order they were made.
    @Published private(set) var shelves: [String] = UserDefaults.standard.stringArray(forKey: "shelves") ?? []
    /// The order the reader arranged for a shelf of their own, by shelf name (`Order.yours`): the library's sort
    /// offers it for that shelf alone, and a shelf never arranged has none.
    @Published private(set) var shelfOrders: [String: [UUID]] = LibraryStore.loadShelfOrders()
    @Published var importing = false
    /// Books whose file is no longer on the device (deleted in the Files app): marked, and they do not open.
    @Published private(set) var missing: Set<UUID> = []
    /// Books from Google Drive whose files have not (all) come down: in the library, waiting to be downloaded.
    @Published private(set) var inCloud: Set<UUID> = []
    @Published var lastError: String?

    /// A removal that can still be taken back: the books as they were and where they stood, their files and covers set
    /// aside (not deleted) until the Undo note has gone (`RemovalUndoHost`). A removed book and its file used to be
    /// gone at the tap.
    struct Removal: Identifiable {
        struct Entry {
            let book: Book
            let index: Int
            let wasMissing: Bool
            let wasInCloud: Bool
        }
        let id = UUID()
        let entries: [Entry]
        /// Only the file went (`removeFile`): the book stayed.
        let fileOnly: Bool
        let held: URL

        /// "Removed “Dune”", "Removed the file of “Dune”", "Removed 3 books".
        var line: String {
            if entries.count == 1, let book = entries.first?.book {
                return fileOnly ? "Removed the file of “\(book.title)”" : "Removed “\(book.title)”"
            }
            return fileOnly ? "Removed \(entries.count) files" : "Removed \(entries.count) books"
        }
    }
    @Published private(set) var undoable: Removal?

    /// A finish that can still be put back: the book as it was before it was finished — its place, locator, audio
    /// position, plan, set-aside and the BookMaster percent and status it had. Undo (`undoFinished`) puts it back and
    /// pushes that place to BookMaster, so the shelf says reading again rather than read (`RemovalUndoHost`).
    struct FinishedRestore: Identifiable {
        let id = UUID()
        /// Each book as it was before — one for a book's Mark as Finished, every ticked one for the select bar's.
        let books: [Book]

        /// "“Dune” marked finished", or "5 books marked finished".
        var line: String {
            books.count == 1 ? "“\(books[0].title)” marked finished" : "\(books.count) books marked finished"
        }
    }
    /// The finish the Undo note at the top of the shell offers, for the few seconds it is up.
    @Published private(set) var finishedUndo: FinishedRestore?

    nonisolated static var heldFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Removed", isDirectory: true)
    }
    /// What the alert for `lastError` is called: what was being done when it went wrong (`report`). Everything used to
    /// be an "Import problem" — a folder that couldn't be watched, a PDF with no text.
    var lastErrorTitle: String?

    /// Say what went wrong, under a title naming what was being done.
    func report(_ message: String, title: String) {
        lastErrorTitle = title
        lastError = message
    }

    private let fm = FileManager.default
    private let booksDir: URL
    private let coversDir: URL
    private let catalogueURL: URL
    private let writer = CatalogueWriter()

    /// Whether this process has cleared what an earlier run left set aside for an Undo (`HeldFiles`).
    private static var sweptHeldFiles = false

    /// `launching`: the app's own store. A store built for a background task passes `false`, so it can never clear the
    /// folder an Undo on screen is still holding its files in.
    init(launching: Bool = true) {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        booksDir = docs.appendingPathComponent("Books", isDirectory: true)
        coversDir = support.appendingPathComponent("Covers", isDirectory: true)
        catalogueURL = support.appendingPathComponent("library.json")
        try? fm.createDirectory(at: booksDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: coversDir, withIntermediateDirectories: true)
        // files set aside for an Undo that was never used (the app ended while it was offered) go now — at the app's own
        // launch, and once per process, never from a second store a background task builds beside the live one
        if HeldFiles.sweep(Self.heldFolder, launching: launching, firstInProcess: !Self.sweptHeldFiles) {
            Self.sweptHeldFiles = true
        }
        if let data = try? Data(contentsOf: catalogueURL) {
            // element-wise: one bad record must not empty the library (and the
            // next save then overwrite the catalogue with nothing)
            struct Lossy: Decodable {
                let book: Book?
                init(from decoder: Decoder) throws { book = try? Book(from: decoder) }
            }
            if let list = try? JSONDecoder().decode([Lossy].self, from: data) {
                let good = list.compactMap(\.book)
                if good.count != list.count {
                    let backup = support.appendingPathComponent("library.corrupt-\(Int(Date().timeIntervalSince1970)).json")
                    try? data.write(to: backup, options: .atomic)
                    Log.error("library", "\(list.count - good.count) of \(list.count) books could not be read; original kept as \(backup.lastPathComponent)")
                }
                // a book added before an author could only be credited once read "John doe & John Doe": each person
                // once now, and written back if anything changed
                var cleaned = good
                for i in cleaned.indices {
                    cleaned[i].author = AuthorNames.cleaned(cleaned[i].author)
                }
                books = cleaned
                if cleaned != good { writer.write(cleaned, to: catalogueURL) }
            } else {
                let backup = support.appendingPathComponent("library.corrupt-\(Int(Date().timeIntervalSince1970)).json")
                try? data.write(to: backup, options: .atomic)
                Log.error("library", "library.json could not be read; original kept as \(backup.lastPathComponent)")
            }
        }
        refreshMissing()
    }

    /// Look for books whose file has gone, off the main thread — at launch and when the app returns. A book from
    /// Google Drive without its files is not missing: it is waiting to be downloaded (`inCloud`).
    func refreshMissing() {
        let snapshot = books.map { (id: $0.id, urls: fileURLs(for: $0), cloud: $0.drive != nil) }
        Task {
            let (gone, cloud) = await Task.detached(priority: .utility) { () -> (Set<UUID>, Set<UUID>) in
                let fm = FileManager.default
                var gone = Set<UUID>(), cloud = Set<UUID>()
                for entry in snapshot where entry.urls.contains(where: { !fm.fileExists(atPath: $0.path) }) {
                    if entry.cloud { cloud.insert(entry.id) } else { gone.insert(entry.id) }
                }
                return (gone, cloud)
            }.value
            // only the books that were looked at: one added while this ran (a Drive sync) is not in the answer, and
            // must keep what it was given
            let looked = Set(snapshot.map(\.id))
            let newMissing = missing.subtracting(looked).union(gone)
            let newCloud = inCloud.subtracting(looked).union(cloud)
            if missing != newMissing { missing = newMissing }
            if inCloud != newCloud { inCloud = newCloud }
        }
    }

    /// The book most recently opened that is being read — begun, not finished, and not set aside (`SetAside.isReading`):
    /// the Reading tab's hero, the book the reminder names, and what Continue opens.
    var continueBook: Book? {
        books
            .filter { SetAside.isReading($0) }
            .max { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }
    }

    /// The Books folder (in Documents, visible in the Files app) — where a Drive download is put.
    nonisolated static var booksFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Books", isDirectory: true)
    }

    /// How big the file called `name` in the Books folder is, nil when there is none.
    func localSize(of name: String) -> Int64? {
        Self.fileSize(booksDir.appendingPathComponent(name)).map(Int64.init)
    }

    func fileURL(for book: Book) -> URL { booksDir.appendingPathComponent(book.fileName) }

    /// No file to open: gone from under the app, or removed on purpose (known before the launch's look has finished).
    func hasNoFile(_ book: Book) -> Bool {
        missing.contains(book.id) || (book.fileRemoved && book.drive == nil)
    }

    /// A book whose file has gone can be given it again when it is one file (an audiobook of many parts is added again).
    func canRelink(_ book: Book) -> Bool { book.drive == nil && book.fileNames.count <= 1 }

    struct RelinkError: LocalizedError {
        let errorDescription: String?
    }

    /// A missing book's file found again (picked in Files): copied back under the book's own name, so its place,
    /// highlights and notes are as they were.
    func relink(_ id: UUID, from url: URL) throws {
        guard let book = books.first(where: { $0.id == id }), canRelink(book) else { return }
        let want = (book.fileName as NSString).pathExtension.lowercased()
        let got = url.pathExtension.lowercased()
        guard want.isEmpty || got == want else {
            throw RelinkError(errorDescription: "That is a .\(got.isEmpty ? "file" : got) file; “\(book.title)” was a .\(want).")
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let target = fileURL(for: book)
        try? fm.createDirectory(at: booksDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.copyItem(at: url, to: target)
        missing.remove(id)
        if book.fileRemoved { mutate(id) { $0.fileRemoved = false } }
        Log.event("library", "file of “\(book.title)” found again")
    }
    func fileURLs(for book: Book) -> [URL] {
        let names = book.fileNames.isEmpty ? [book.fileName] : book.fileNames
        return names.map { booksDir.appendingPathComponent($0) }
    }
    func coverURL(for book: Book) -> URL { coversDir.appendingPathComponent(book.id.uuidString + ".jpg") }

    func cover(for book: Book) -> UIImage? {
        let path = coverURL(for: book).path
        guard fm.fileExists(atPath: path) else { return nil }
        return UIImage(contentsOfFile: path)
    }

    /// Cell-sized covers, decoded once and remembered: the grid asks on every
    /// layout, and a 2400px EPUB jacket should not be decoded at full size for
    /// a 120pt cell. ImageIO makes the thumbnail from the file directly, so the
    /// big decode never happens.
    private let coverThumbs = NSCache<NSString, UIImage>()

    func coverThumbnail(for book: Book, maxPixels: Int) -> UIImage? {
        let key = "\(book.id.uuidString)-\(maxPixels)" as NSString
        if let hit = coverThumbs.object(forKey: key) { return hit }
        guard fm.fileExists(atPath: coverURL(for: book).path),
              let source = CGImageSourceCreateWithURL(coverURL(for: book) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary)
        else { return cover(for: book) }
        let image = UIImage(cgImage: cg)
        coverThumbs.setObject(image, forKey: key)
        return image
    }

    // MARK: - Covers, by kind (`CoverRule`)

    /// The cover this book wears, as the rule weighs it.
    func coverState(for book: Book) -> CoverState {
        book.coverState(hasCover: fm.fileExists(atPath: coverURL(for: book).path))
    }

    /// Put a cover on a book, saying what kind it is. `ifStill`: only while the book still wears the cover the
    /// decision was made on — a download takes seconds, and a pick or an import that landed meanwhile wins.
    @discardableResult
    func setCover(_ jpeg: Data, on id: UUID, source: CoverSource, at: Double = CoverRule.now(),
                  ifStill expected: CoverState? = nil) -> Bool {
        guard let book = books.first(where: { $0.id == id }) else { return false }
        if let expected, coverState(for: book) != expected { return false }
        keepCoverInHistory(book)
        do {
            try jpeg.write(to: coverURL(for: book), options: .atomic)
        } catch {
            Log.error("library", "cover write failed: \(error.localizedDescription)")
            return false
        }
        let square = Self.coverIsSquare(jpeg)
        mutate(id) { $0.noteCover(source, at: at, square: square) }
        coverChanged()
        return true
    }

    /// Keep the cover a book is about to lose, so the reader can undo the change (`CoverHistory`). The file is copied
    /// into the covers folder under its own name; the oldest kept covers beyond the limit are removed.
    private func keepCoverInHistory(_ book: Book) {
        let current = coverState(for: book)
        guard let source = current.source else { return }
        let key = CoverHistory.newKey(for: book.id)
        let kept = CoverHistory.Entry(key: key, source: source, at: current.at ?? 0, square: current.square)
        do {
            try fm.copyItem(at: coverURL(for: book), to: keptCoverURL(key))
        } catch {
            Log.error("library", "cover not kept for undo: \(error.localizedDescription)")
            return
        }
        let (entries, dropped) = CoverHistory.pushing(kept, onto: book.coverHistory)
        for entry in dropped { try? fm.removeItem(at: keptCoverURL(entry.key)) }
        mutate(book.id) { $0.coverHistory = entries }
    }

    /// Where a cover kept for undo lives: beside the covers, under the key `CoverHistory` made for it.
    func keptCoverURL(_ key: String) -> URL { coversDir.appendingPathComponent(key + ".jpg") }

    /// A small thumbnail of a cover kept for undo — read from the file, never decoded whole (the earlier covers are
    /// shown in a strip of thumbnails, three at most).
    func keptCoverThumbnail(_ key: String, maxPixels: Int = 200) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(keptCoverURL(key) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: cg)
    }


    /// Offer a book a cover of some kind: it lands only where it beats the one there (`CoverRule.beats`) — the art
    /// of a file that finished downloading does not replace a jacket the reader picked meanwhile.
    @discardableResult
    func offerCover(_ jpeg: Data, to id: UUID, source: CoverSource) -> Bool {
        guard let book = books.first(where: { $0.id == id }) else { return false }
        let current = coverState(for: book)
        let offer = CoverState(source: source, at: CoverRule.now(), square: Self.coverIsSquare(jpeg) ?? false)
        guard CoverRule.beats(offer, current) else { return false }
        return setCover(jpeg, on: id, source: source, at: offer.at ?? CoverRule.now(), ifStill: current)
    }

    /// A cover file an import has just put in place for a book (moved or copied there): the file's own art.
    func markFileCover(_ id: UUID) {
        guard let book = books.first(where: { $0.id == id }) else { return }
        let square = Self.coverIsSquare(at: coverURL(for: book))
        mutate(id) { $0.noteCover(.file, square: square) }
    }

    /// The book's cover taken off.
    func removeCover(_ id: UUID) {
        guard let book = books.first(where: { $0.id == id }) else { return }
        keepCoverInHistory(book)
        try? fm.removeItem(at: coverURL(for: book))
        mutate(id) { $0.noteCover(nil, square: nil) }
        coverChanged()
    }

    /// Put back a cover the book wore before its current one: the kept cover `key` (one of its Earlier Covers), or the
    /// latest kept one when none is named. The current cover is kept in turn, so the undo can be undone. False when
    /// there is nothing kept to go back to, or the kept file has gone.
    @discardableResult
    func undoCoverChange(_ id: UUID, key: String? = nil) -> Bool {
        guard let book = books.first(where: { $0.id == id }) else { return false }
        let previous: CoverHistory.Entry?
        if let key {
            previous = book.coverHistory.first { $0.key == key }
        } else {
            previous = book.coverHistory.first
        }
        guard let previous, fm.fileExists(atPath: keptCoverURL(previous.key).path) else { return false }
        // set the kept cover aside first: keeping the current one can let go of the oldest, and that could be this
        // very one — it would be removed before it was put back
        let chosen = coversDir.appendingPathComponent(CoverHistory.newKey(for: id) + ".jpg")
        do {
            try fm.copyItem(at: keptCoverURL(previous.key), to: chosen)
        } catch {
            Log.error("library", "cover undo failed: \(error.localizedDescription)")
            return false
        }
        keepCoverInHistory(book)
        do {
            try? fm.removeItem(at: coverURL(for: book))
            try fm.copyItem(at: chosen, to: coverURL(for: book))
        } catch {
            try? fm.removeItem(at: chosen)
            Log.error("library", "cover undo failed: \(error.localizedDescription)")
            return false
        }
        try? fm.removeItem(at: chosen)
        // the restored cover leaves the history: it is the current one now
        try? fm.removeItem(at: keptCoverURL(previous.key))
        mutate(id) { current in
            current.coverHistory.removeAll { $0.key == previous.key }
            current.noteCover(previous.source, at: previous.at, square: previous.square)
        }
        coverChanged()
        return true
    }

    /// The cover as it goes up to BookMaster: at most `CoverRule.uploadPixels` on its long side, as JPEG — a
    /// shelf's hero is drawn large, and the old 400px send looked soft there. Smaller again when a big, busy jacket
    /// would be more than BookMaster takes in one request.
    func coverUpload(for book: Book) -> Data? {
        let url = coverURL(for: book)
        guard fm.fileExists(atPath: url.path), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        for (pixels, quality) in [(CoverRule.uploadPixels, 0.82), (900, 0.72), (600, 0.65)] {
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceThumbnailMaxPixelSize: pixels,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ] as CFDictionary), let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: quality)
            else { return nil }
            // base64 grows it by a third; BookMaster takes up to 1.4 MB of that
            if jpeg.count * 4 / 3 < 1_350_000 { return jpeg }
        }
        return nil
    }

    /// Whether an image is square (an album's art) — read from the header, never decoded. Nil when it can't be read.
    nonisolated static func coverIsSquare(_ data: Data) -> Bool? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(squareness)
    }

    nonisolated static func coverIsSquare(at url: URL) -> Bool? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(squareness)
    }

    private nonisolated static func squareness(_ source: CGImageSource) -> Bool? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue
        else { return nil }
        return CoverRule.isSquare(width: width, height: height)
    }

    // MARK: - Import

    /// Audio files group into audiobooks by what they are, not just where they
    /// landed: a shared album tag wins, sibling "CD n" folders merge under
    /// their parent, and inside a folder a different name stem stays a
    /// different book (AudioGrouping). Tracks play in natural path order so
    /// "ch2" comes before "ch10". Ebooks import one per file.
    enum ImportError: LocalizedError {
        case notAnArchive, looksLikeBackup, nothingToImport, emptyText, duplicate(String), scannedPDF

        var errorDescription: String? {
            switch self {
            case .notAnArchive: return "That zip file couldn’t be opened."
            case .looksLikeBackup: return "That looks like a ReadiLeaf backup — restore it from Settings → Backup → Restore Backup."
            case .nothingToImport: return "There were no books, comics or audio files inside."
            case .emptyText: return "There was no text in that file."
            case let .duplicate(title): return "“\(title)” is already in your library."
            case .scannedPDF: return "This PDF has no text to lay out again — its pages are pictures of print (a scan)."
            }
        }
    }

    /// What a zip may carry: books (an `.fbz` is a zipped FB2). HTML and text are left out on purpose — a zip of
    /// a website or a folder of notes shouldn't become hundreds of "books".
    private nonisolated static let archiveExtensions = Set(["epub", "pdf", "cbz", "fb2"]).union(Book.audioExtensions)


    /// Only the wait is ever cancelled; a batch that has started always finishes,
    /// and the next one starts after it.
    private var debounce: Task<Void, Never>?
    private var running: Task<Void, Never>?
    private var activeBatches = 0
    /// Picked folders stay open for the whole batch: their children only keep
    /// access while the folder's own scope is held.
    private var scopedRoots: [URL] = []

    /// "Open in" and share-sheet deliveries arrive one URL at a time, back to back — the files held for the next batch
    /// so a multi-part book lands as one, and a ticket per call (`ImportQueue`).
    private var queue = ImportQueue()
    /// Calls waiting for the batch that took their files: one continuation a ticket, let go when that batch is done.
    private var importWaiters: [Int: CheckedContinuation<Void, Never>] = [:]

    /// The books each import call brought, by its ticket (`ImportLedger`) — a call reports only its own.
    private var ledger = ImportLedger()

    /// The books the last batches just made, by file (`ImportMemo`) — a folder and then a file inside it, a moment
    /// apart, are one import.
    private var memo = ImportMemo()

    /// `importFiles` for files the reader chose (the picker, "Open in"), answering with the books that came in — new
    /// ones, and ones kept without their file that have it again. The books are the ones this call's files brought
    /// (`ImportLedger`), so two adds at once answer with their own.
    func add(_ urls: [URL]) async -> [UUID] {
        let ticket = await importFiles(urls)
        return ledger.take(ticket).filter { id in books.contains { $0.id == id } }
    }

    @discardableResult
    func importFiles(_ urls: [URL]) async -> Int {
        let ticket = queue.enqueue(urls)
        importing = true
        debounce?.cancel()
        let sleeper = Task<Void, Never> { _ = try? await Task.sleep(for: .milliseconds(800)) }
        debounce = sleeper
        await sleeper.value
        guard !sleeper.isCancelled else {
            // a later call took over the wait, and its batch takes these files too. Callers act on the return — a
            // watched folder's access is closed and its files marked seen, a downloaded temp file is deleted — so
            // this waits for that batch instead of returning before a single file is copied.
            guard !urls.isEmpty else { return ticket }
            // Nothing held and no batch running: that batch has been taken and answered already, so this call goes
            // now. Otherwise its ticket is the batch's to answer, whether it is still held or already drained — the
            // ticket moved into the batch with the files, so waiting on it waits for the right end either way. This
            // used to match on the URL instead, which a folder-expanded or re-delivered file could miss for good.
            guard queue.isHolding || activeBatches > 0 else { return ticket }
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                importWaiters[ticket] = done
            }
            return ticket
        }

        let previous = running
        activeBatches += 1
        let work = Task {
            await previous?.value
            let batch = queue.drain()
            defer {
                activeBatches -= 1
                importing = activeBatches > 0 || queue.isHolding
                // The calls waiting on this batch are let go now, with nothing of it left to do. A call that put its
                // ticket down after the drain waits for the next batch instead: its files are still held, so it is
                // not in this one.
                for ticket in batch.tickets {
                    importWaiters.removeValue(forKey: ticket)?.resume()
                }
            }
            guard !batch.isEmpty else { return }
            var failures: [String] = []
            var duplicates: [String] = []
            let before = Set(books.map(\.id))
            // each batch says what it took and how it ended, so Settings → Diagnostics shows where an add stopped
            // (Dec 2026: adding from Files and "Open in" both came to nothing, and the log held no line of it)
            let started = Date()
            Log.event("import", "batch of \(batch.urls.count): \(batch.urls.map(\.lastPathComponent).joined(separator: ", "))")
            await importBatch(batch.urls, failures: &failures, duplicates: &duplicates, inArchive: false,
                              owners: batch.owners)
            // the books that came without a jacket get one — BookMaster's, or a catalogue's (`CoverFinder`)
            let added = books.map(\.id).filter { !before.contains($0) }
            Log.event("import", "batch done in \(Int(Date().timeIntervalSince(started).rounded())) s: \(added.count) added, "
                + "\(duplicates.count) already here, \(failures.count) failed")
            if !added.isEmpty { Task { await CoverFinder.run(added, library: self) } }
            // files delivered to Documents/Inbox (AirDrop, Mail, "Open in") are copies the app made its own of. They
            // go whether or not they imported: nothing ever tries one again (it is shared again from where it came),
            // and keeping every copy of a batch with one failure in it — a book already in the library — kept them
            // all, for good
            let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let inbox = docs.appendingPathComponent("Inbox").resolvingSymlinksInPath().path + "/"
            for url in batch.urls where url.resolvingSymlinksInPath().path.hasPrefix(inbox) {
                try? fm.removeItem(at: url)
            }
            for root in scopedRoots { root.stopAccessingSecurityScopedResource() }
            scopedRoots = []
            // a book already on the shelf is said as what it is, not as a failure (`ImportReport`)
            let summary = ImportReport(duplicates: duplicates, failures: failures)
            if !summary.isEmpty {
                report(summary.message, title: summary.title)
                for duplicate in duplicates {
                    Log.event("import", "“\(duplicate)” was already on the shelf — its copy was dropped")
                }
                for failure in failures { Log.error("import", failure) }
            }
        }
        running = work
        await work.value
        return ticket
    }

    /// A picked folder means its contents — folders and all. Files inside it
    /// keep their folders, so the audio grouping below still applies. A picked
    /// file's or folder's security scope stays open (`scopedRoots`) until the
    /// batch ends: the import starts it again for itself (counted) and stops
    /// that one, and the batch's end lets the picked one go.
    private func expanded(_ urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            if isDir, let walker = fm.enumerator(
                at: url, includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            {
                for case let file as URL in walker {
                    // the walker also yields the subfolders themselves; only files are books
                    if (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { continue }
                    out.append(file)
                }
            }
            if scoped { scopedRoots.append(url) }
            if !isDir { out.append(url) }
        }
        return out
    }

    /// `owners` says which call brought each file (`ImportQueue.Batch.owners`); a file unpacked from a zip inherits the
    /// tickets of the archive it came out of (`inherited`), as does everything inside a folder whose picking call owns it.
    private func importBatch(_ urls: [URL], failures: inout [String], duplicates: inout [String], inArchive: Bool,
                             owners: [URL: [Int]] = [:], inherited: [Int] = []) async {
        var audio: [(url: URL, tickets: [Int])] = []
        // a url at a time, so the files a folder expands to keep the ticket that picked the folder
        var deliveries: [(url: URL, tickets: [Int])] = []
        for url in urls {
            let tickets = owners[url] ?? inherited
            for file in expanded([url]) { deliveries.append((file, tickets)) }
        }
        // a folder picked together with a file inside it is one file, not two (`ImportFold`)
        let folded = ImportFold.fold(deliveries)
        let ticketsFor = Dictionary(folded.map { ($0.url, $0.tickets) }, uniquingKeysWith: { $0 + $1 })
        // and a file that came in with a folder a moment ago is a book already: imported again it lands on the duplicate
        // guard, and the reader is told a book that is on the shelf failed (`ImportMemo`)
        // and the files are claimed as the import starts, not when it lands: a file picked again while its own copy is
        // still being written belongs to the batch copying it (`ImportMemo`), so two batches at once import it once
        // a path told by what is in it too: copies land in one folder under their own names (`ImportMemo.stamp`)
        let division = memo.divide(folded.map(\.url), at: Date(), stamp: ImportMemo.stamp(of:))
        for already in division.known {
            ledger.record(already.book, for: ticketsFor[already.url] ?? [])
            Log.event("import", "\(already.url.lastPathComponent) came in a moment ago: answered with its book")
        }
        // another batch is still copying these: this one leaves them to it
        for url in division.busy {
            Log.event("import", "\(url.lastPathComponent) is still being added by an earlier batch: left to it")
        }
        for file in division.fresh {
            let tickets = ticketsFor[file] ?? []
            let ext = file.pathExtension.lowercased()
            if Book.audioExtensions.contains(ext) {
                audio.append((file, tickets))
            } else if ext == "zip" || ext == "fbz", !inArchive {
                // a zip is not a book and has no book to remember: its claim goes as soon as it is handed on
                memo.release(file)
                do {
                    try await importArchive(file, tickets: tickets, failures: &failures, duplicates: &duplicates)
                } catch ImportError.duplicate(let title) {
                    duplicates.append(title)
                } catch {
                    failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
                }
            } else if let format = TextBook.format(forExtension: ext) {
                do {
                    let made = try await importTextBook(file, format: format, tickets: tickets)
                    memo.remember(file, made: made, at: Date())
                } catch ImportError.duplicate(let title) {
                    memo.release(file)
                    duplicates.append(title)
                } catch {
                    memo.release(file)
                    failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
                }
            } else if ext == "rtf" {
                do {
                    let made = try await importRTF(file, tickets: tickets)
                    memo.remember(file, made: made, at: Date())
                } catch ImportError.duplicate(let title) {
                    memo.release(file)
                    duplicates.append(title)
                } catch {
                    memo.release(file)
                    failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
                }
            } else {
                do {
                    let made = try await importFile(file, tickets: tickets)
                    memo.remember(file, made: made, at: Date())
                } catch ImportError.duplicate(let title) {
                    memo.release(file)
                    duplicates.append(title)
                } catch {
                    memo.release(file)
                    failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
        // group by what the files are, not just where they landed: an album
        // tag wins, disc folders merge, a second book's different stem splits
        var items: [AudioGrouping.Item] = []
        for part in audio {
            items.append(.init(url: part.url, album: audio.count > 1 ? await albumTag(part.url) : ""))
        }
        let byURL = Dictionary(audio.map { ($0.url, $0.tickets) }, uniquingKeysWith: { $0 + $1 })
        for group in AudioGrouping.groups(of: items) {
            // the book is every call's whose file is part of the group — a folder picked whole is one call's
            var tickets: [Int] = []
            for item in group {
                for ticket in byURL[item.url] ?? [] where !tickets.contains(ticket) { tickets.append(ticket) }
            }
            do {
                let made = try await importAudiobook(group.map(\.url), tickets: tickets)
                // the parts of a book just made: picked again alone, they are answered with it
                for part in group { memo.remember(part.url, made: made, at: Date()) }
            } catch ImportError.duplicate(let title) {
                for part in group { memo.release(part.url) }
                duplicates.append(title)
            } catch {
                for part in group { memo.release(part.url) }
                failures.append("\(group.count) audio files: \(error.localizedDescription)")
            }
        }
    }

    /// The album tag of one audio file, "" when it has none — read for the
    /// grouping decision, so a mixed folder or an inbox of parts splits right.
    private func albumTag(_ url: URL) async -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let metadata = (try? await AVURLAsset(url: url).load(.metadata)) ?? []
        return await Self.text(metadata.first { $0.commonKey == .commonKeyAlbumName }) ?? ""
    }

    /// A tag's text, read the async way: `stringValue` is deprecated from iOS 16.
    private static func text(_ item: AVMetadataItem?) async -> String? {
        guard let item else { return nil }
        return try? await item.load(.stringValue)
    }

    /// A tag's bytes, read the async way: `dataValue` is deprecated from iOS 16.
    private static func bytes(_ item: AVMetadataItem?) async -> Data? {
        guard let item else { return nil }
        return try? await item.load(.dataValue)
    }

    /// A zip of books — a folder of audiobook parts, a pile of EPUBs — unpacked
    /// and imported. Folders inside it stay folders, so each audiobook
    /// directory becomes one book — and sibling "CD n" folders merge into one.
    private func importArchive(_ source: URL, tickets: [Int], failures: inout [String],
                               duplicates: inout [String]) async throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        guard let archive = try? await Archive(url: source, accessMode: .read) else {
            throw ImportError.notAnArchive
        }
        let tmp = fm.temporaryDirectory.appendingPathComponent("unzip-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        var extracted: [URL] = []
        let root = tmp.standardizedFileURL.path + "/"
        for entry in try await archive.entries() where entry.type == .file {
            let path = entry.path
            if path == "data.json" { throw ImportError.looksLikeBackup }
            let name = (path as NSString).lastPathComponent
            let ext = (name as NSString).pathExtension.lowercased()
            guard Self.archiveExtensions.contains(ext), !name.hasPrefix("."), !path.hasPrefix("__MACOSX/") else { continue }
            // zip-slip: a crafted "../" entry must not escape the staging folder
            let out = tmp.appendingPathComponent(path)
            guard out.standardizedFileURL.path.hasPrefix(root) else { continue }
            try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? await archive.extract(entry, to: out)) != nil { extracted.append(out) }
        }
        guard !extracted.isEmpty else { throw ImportError.nothingToImport }
        await importBatch(extracted, failures: &failures, duplicates: &duplicates, inArchive: true,
                          inherited: tickets)
    }

    /// Plain text, Markdown or HTML: rebuilt as an EPUB (chapters found, text
    /// un-wrapped) so it reads like any other book, then imported as one.
    @discardableResult
    private func importTextBook(_ source: URL, format: TextBook.Format, tickets: [Int]) async throws -> UUID {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let data = try await Task.detached(priority: .userInitiated) { try Data(contentsOf: source) }.value
        let fallback = source.deletingPathExtension().lastPathComponent
        // a long book takes a moment — keep it off the main actor
        let converted = await Task.detached(priority: .userInitiated) {
            TextBook.convert(data, format: format, fallbackTitle: fallback)
        }.value
        guard let converted else { throw ImportError.emptyText }
        return try await save(converted, tickets: tickets)
    }

    /// RTF: read by iOS into HTML, then made an EPUB like any HTML book.
    @discardableResult
    private func importRTF(_ source: URL, tickets: [Int]) async throws -> UUID {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let fallback = source.deletingPathExtension().lastPathComponent
        let converted = try await Task.detached(priority: .userInitiated) {
            let html = try RTFBook.html(from: Data(contentsOf: source))
            return TextBook.convert(Data(html.utf8), format: .html, fallbackTitle: fallback)
        }.value
        guard let converted else { throw ImportError.emptyText }
        return try await save(converted, tickets: tickets)
    }

    /// The text version made of a PDF, if there is one.
    func textVersion(of pdf: Book) -> Book? {
        books.first { $0.textVersionOf == pdf.id }
    }

    /// The PDFs that have a text version — their covers say so, and the text versions stay off the shelf.
    var pdfsWithTextVersions: Set<UUID> {
        Set(books.compactMap(\.textVersionOf))
    }

    /// How far each PDF's text version has got while it is being made, 0…1.
    @Published private(set) var textVersionProgress: [UUID: Double] = [:]

    /// The text version of a PDF — its words laid out again to flow like a book's (`PDFText`), with the PDF's
    /// details, cover and shelves — made once and kept as a book of its own; asked again, the one there is returned.
    /// A PDF and its text version are one book read two ways: in a list of what is being read, only the one opened
    /// last stands for it. True for the other one of such a pair.
    func isOlderVersion(_ book: Book) -> Bool {
        let other = book.textVersionOf.flatMap { id in books.first { $0.id == id } }
            ?? books.first { $0.textVersionOf == book.id }
        guard let other else { return false }
        return (other.lastOpenedAt ?? .distantPast) > (book.lastOpenedAt ?? .distantPast)
    }

    func makeTextVersion(of pdf: Book) async throws -> Book {
        if let made = textVersion(of: pdf) { return made }
        guard textVersionProgress[pdf.id] == nil else { throw CancellationError() }
        textVersionProgress[pdf.id] = 0
        defer { textVersionProgress[pdf.id] = nil }
        let source = fileURL(for: pdf)
        let title = pdf.title, author = pdf.author, id = pdf.id
        // the page being laid out, said to the sheet on the main actor: a closure of its own, so the work running off
        // the main thread captures nothing of this store but weakly
        let report: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in
                if self?.textVersionProgress[id] != nil { self?.textVersionProgress[id] = fraction }
            }
        }
        let converted = await Task.detached(priority: .userInitiated) { () -> TextBook.Converted? in
            let lines = PDFTextExtractor.lines(in: source, progress: report)
            guard let lines, let html = PDFText.html(lines: lines, title: title, author: author, markPages: true) else { return nil }
            return TextBook.convert(Data(html.utf8), format: .html, fallbackTitle: title)
        }.value
        guard let converted else { throw ImportError.scannedPDF }

        let newID = UUID()
        let fileName = "\(newID.uuidString).epub"
        try converted.epub.write(to: booksDir.appendingPathComponent(fileName), options: .atomic)
        try await register(id: newID, fileName: fileName, fallbackTitle: title)
        mutate(newID) { b in
            b.textVersionOf = pdf.id
            b.pageSpots = converted.pageSpots.isEmpty ? nil : converted.pageSpots
            b.title = pdf.title
            b.author = pdf.author
            b.bookDescription = pdf.bookDescription
            b.year = pdf.year
            b.isbn = pdf.isbn
            b.openLibraryId = pdf.openLibraryId
            b.series = pdf.series
            b.seriesIndex = pdf.seriesIndex
            b.collections = pdf.collections
        }
        if fm.fileExists(atPath: coverURL(for: pdf).path), let made = books.first(where: { $0.id == newID }) {
            try? fm.removeItem(at: coverURL(for: made))
            try? fm.copyItem(at: coverURL(for: pdf), to: coverURL(for: made))
            let kind = coverState(for: pdf)
            mutate(newID) { $0.noteCover(kind.source, at: kind.at, square: kind.square) }
            coverChanged()
        }
        guard let made = books.first(where: { $0.id == newID }) else { throw ImportError.scannedPDF }
        return made
    }

    /// A converted book written into the Books folder and put on the shelf. `tickets`: the import calls whose files
    /// brought it.
    @discardableResult
    private func save(_ converted: TextBook.Converted, tickets: [Int]) async throws -> UUID {
        let id = UUID()
        let fileName = "\(id.uuidString).epub"
        try converted.epub.write(to: booksDir.appendingPathComponent(fileName), options: .atomic)
        return try await register(id: id, fileName: fileName, fallbackTitle: converted.title, tickets: tickets)
    }

    @discardableResult
    private func importAudiobook(_ sources: [URL], tickets: [Int]) async throws -> UUID {
        // full paths, not basenames: sibling "CD 1"/"CD 2" parts can share a
        // name, and only their folders keep them apart and in order
        let sorted = sources.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
        // a book already on the shelf is refused here — before a part is copied, which for an audiobook is hundreds of
        // megabytes copied to be deleted again (`shelfTwin`, `FileIdentity`)
        if let twin = await shelfTwin(of: sorted) {
            ledger.record(twin.id, for: tickets)
            Log.event("library", "“\(twin.title)” is already an audiobook — nothing was copied")
            throw ImportError.duplicate(twin.title)
        }
        let id = UUID()
        var fileNames: [String] = []
        do {
            for source in sorted {
                let scoped = source.startAccessingSecurityScopedResource()
                defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                let ext = source.pathExtension.lowercased()
                let fileName = ext.isEmpty ? id.uuidString : "\(id.uuidString)-\(fileNames.count).\(ext)"
                let destination = booksDir.appendingPathComponent(fileName)
                // a long audiobook is hundreds of MB — keep the copy off the main actor
                try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.copyItem(at: source, to: destination)
                }.value
                fileNames.append(fileName)
            }
        } catch {
            // a partial copy would orphan files nobody references
            for name in fileNames {
                try? fm.removeItem(at: booksDir.appendingPathComponent(name))
            }
            throw error
        }

        var book = Book(
            id: id,
            title: sorted[0].deletingPathExtension().lastPathComponent,
            author: "",
            fileName: fileNames[0],
            fileNames: fileNames,
            addedAt: Date()
        )
        // parts from more than one folder need their folder in the chapter
        // list — "01" in "CD 1" and "01" in "CD 2" are both real tracks
        let dirs = Set(sorted.map { $0.deletingLastPathComponent().path })
        book.trackTitles = sorted.map {
            let name = $0.deletingPathExtension().lastPathComponent
            return dirs.count > 1 ? "\($0.deletingLastPathComponent().lastPathComponent) — \(name)" : name
        }
        // Title priority: album metadata → shared folder name → track title →
        // filename. Track-1 title is often a chapter name ("Chapter 1"), which
        // is worse than the folder the files came from.
        let asset = AVURLAsset(url: fileURL(for: book))
        let metadata = (try? await asset.load(.metadata)) ?? []
        func meta(_ key: AVMetadataKey) -> AVMetadataItem? {
            metadata.first { $0.commonKey == key }
        }
        // the folder the files sit in (see `AudioGrouping.folderTitle`)
        let dirTitle = AudioGrouping.folderTitle(for: sorted)
        if let album = await Self.text(meta(.commonKeyAlbumName)), !album.isEmpty {
            book.title = album
        } else if let dirTitle {
            book.title = dirTitle
        } else if let stemTitle = AudioGrouping.title(for: sorted) {
            book.title = stemTitle
        } else if let name = await Self.text(meta(.commonKeyTitle)), !name.isEmpty {
            book.title = name
        }
        if let name = await Self.text(meta(.commonKeyArtist)) {
            book.author = name
        }
        if let data = await Self.bytes(meta(.commonKeyArtwork)),
           let image = UIImage(data: data),
           let jpeg = image.jpegData(compressionQuality: 0.85),
           (try? jpeg.write(to: coverURL(for: book))) != nil
        {
            book.noteCover(.file, square: Self.coverIsSquare(jpeg))
        }
        // parts of a kept book (deleted to save space, or gone from the Files app) given back: they become that book's —
        // its place, chapters and bookmarks stay — not a second copy, as a single file's do. Sizes cannot be compared
        // (they are what went), so the key is the title, the author, how many parts, and their kind (`ImportRelink`).
        let shape = ImportRelink.Shape(
            title: book.title, author: book.author, parts: fileNames.count,
            ext: (fileNames.first.map { ($0 as NSString).pathExtension } ?? "").lowercased()
        )
        if let kept = books.first(where: { other in
            guard hasNoFile(other), other.drive == nil else { return false }
            let names = other.fileNames.isEmpty ? [other.fileName] : other.fileNames
            let keptShape = ImportRelink.Shape(
                title: other.title, author: other.author, parts: names.count,
                ext: (names.first.map { ($0 as NSString).pathExtension } ?? "").lowercased()
            )
            return ImportRelink.isSame(shape, as: keptShape)
        }) {
            // the parts copied just now are the book's, so nothing is moved: its own old names went with the parts
            mutate(kept.id) { b in
                b.fileName = fileNames[0]
                b.fileNames = fileNames
                b.trackTitles = book.trackTitles
                b.fileRemoved = false
            }
            missing.remove(kept.id)
            // the cover the book has stays; the parts' own only where it had none
            let fresh = coverURL(for: book)
            if fm.fileExists(atPath: fresh.path) {
                if fm.fileExists(atPath: coverURL(for: kept).path) {
                    try? fm.removeItem(at: fresh)
                } else {
                    try? fm.moveItem(at: fresh, to: coverURL(for: kept))
                    markFileCover(kept.id)
                    coverChanged()
                }
            }
            ledger.record(kept.id, for: tickets)
            Log.event("library", "parts of “\(kept.title)” given back by an import")
            return kept.id
        }
        // the same audiobook again (a re-add once the import memory has let go of it) is one book, as for a single
        // file: the same title, author and parts (`ImportDuplicate`). What was copied just now goes again.
        let brought = ImportDuplicate.Tracks(
            title: book.title, author: book.author,
            sizes: fileNames.map { Self.fileSize(booksDir.appendingPathComponent($0)) }
        )
        if let twin = books.first(where: { other in
            let names = other.fileNames.isEmpty ? [other.fileName] : other.fileNames
            let shelf = ImportDuplicate.Tracks(
                title: other.title, author: other.author,
                sizes: names.map { Self.fileSize(booksDir.appendingPathComponent($0)) }
            )
            return ImportDuplicate.isSame(brought, shelf)
        }) {
            for name in fileNames { try? fm.removeItem(at: booksDir.appendingPathComponent(name)) }
            try? fm.removeItem(at: coverURL(for: book))
            // the call that picked it is answered with the book on the shelf, as a quick re-pick is (`ImportMemo`)
            ledger.record(twin.id, for: tickets)
            Log.event("library", "“\(twin.title)” is already an audiobook — the copy just brought in was dropped")
            throw ImportError.duplicate(twin.title)
        }
        books.insert(book, at: 0)
        save()
        ledger.record(id, for: tickets)
        return id
    }

    @discardableResult
    private func importFile(_ source: URL, tickets: [Int]) async throws -> UUID {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let id = UUID()
        let ext = source.pathExtension.lowercased()
        // a book already on the shelf is refused before its file is copied (`shelfTwin`, `FileIdentity`)
        if let twin = await shelfTwin(of: [source]) {
            ledger.record(twin.id, for: tickets)
            Log.event("library", "“\(twin.title)” is already here — nothing was copied")
            throw ImportError.duplicate(twin.title)
        }
        let fileName = ext.isEmpty ? id.uuidString : "\(id.uuidString).\(ext)"
        let destination = booksDir.appendingPathComponent(fileName)
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.copyItem(at: source, to: destination)
        }.value
        return try await register(id: id, fileName: fileName,
                                  fallbackTitle: source.deletingPathExtension().lastPathComponent, tickets: tickets)
    }

    /// A book on the shelf whose file (or parts) are the very bytes picked — the same size, and the same first and last
    /// kilobytes of every part (`FileIdentity`) — or nil. Asked before anything is copied, so a re-add costs a few hundred
    /// kilobytes of reading instead of however large the book is.
    private func shelfTwin(of sources: [URL]) async -> Book? {
        let picked = sources.map { Self.fileSize($0) }
        guard !picked.isEmpty, picked.allSatisfy({ $0 != nil }) else { return nil }
        // only books of the same shape are worth the read: same number of parts, each of the same size
        let candidates = books.filter { other in
            let names = other.fileNames.isEmpty ? [other.fileName] : other.fileNames
            guard names.count == picked.count else { return false }
            return names.map { Self.fileSize(booksDir.appendingPathComponent($0)) } == picked
        }
        guard !candidates.isEmpty else { return nil }
        let mine = await fingerprints(of: sources, scoped: true)
        guard mine.allSatisfy({ $0 != nil }) else { return nil }
        for candidate in candidates {
            let names = candidate.fileNames.isEmpty ? [candidate.fileName] : candidate.fileNames
            let theirs = await fingerprints(of: names.map { booksDir.appendingPathComponent($0) }, scoped: false)
            let same = zip(mine, theirs).allSatisfy { pair -> Bool in
                guard let mine = pair.0, let other = pair.1 else { return false }
                return FileIdentity.isSame(mine, other)
            }
            if same { return candidate }
        }
        return nil
    }

    /// Fingerprints read off the main actor: two reads of 64 KB a side, never the whole file.
    private func fingerprints(of urls: [URL], scoped: Bool) async -> [FileIdentity.Fingerprint?] {
        await Task.detached(priority: .userInitiated) {
            urls.map { url in
                let open = scoped && url.startAccessingSecurityScopedResource()
                defer { if open { url.stopAccessingSecurityScopedResource() } }
                return FileIdentity.fingerprint(of: url)
            }
        }.value
    }

    /// Open a copied file with Readium for its title, author and cover, and put
    /// it on the shelf. A file Readium can't open is removed again.
    /// `tickets`: the calls whose files brought this book, for `add` to answer each with its own (`ImportLedger`) —
    /// none for a book the app makes for itself (a PDF's text version).
    @discardableResult
    private func register(id: UUID, fileName: String, fallbackTitle: String, tickets: [Int] = []) async throws -> UUID {
        let dest = booksDir.appendingPathComponent(fileName)
        var book = Book(
            id: id,
            title: fallbackTitle,
            author: "",
            fileName: fileName,
            fileNames: [fileName],
            addedAt: Date()
        )
        do {
            try await readDetails(of: &book, at: dest)
        } catch {
            try? fm.removeItem(at: dest)
            throw error
        }
        // the file of a book kept without it (removed to free the space, or gone from the Files app) given back the
        // ordinary way, from the + button: it goes to that book — its place, highlights and notes — not a second copy
        let ext = (fileName as NSString).pathExtension.lowercased()
        if let kept = books.first(where: {
            hasNoFile($0) && canRelink($0) && $0.title == book.title && $0.author == book.author
                && ($0.fileName as NSString).pathExtension.lowercased() == ext
        }) {
            let target = fileURL(for: kept)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: dest, to: target)
            // the cover the book has stays; the file's own only where it had none
            let fileCover = coverURL(for: book)
            if fm.fileExists(atPath: coverURL(for: kept).path) {
                try? fm.removeItem(at: fileCover)
            } else if fm.fileExists(atPath: fileCover.path) {
                try? fm.moveItem(at: fileCover, to: coverURL(for: kept))
                markFileCover(kept.id)
                coverChanged()
            }
            missing.remove(kept.id)
            if kept.fileRemoved { mutate(kept.id) { $0.fileRemoved = false } }
            ledger.record(kept.id, for: tickets)
            Log.event("library", "file of “\(kept.title)” given back by an import")
            return kept.id
        }
        // the same file twice ("Open in" twice, the watched folder plus a manual import) is one book
        if let size = Self.fileSize(dest),
           let twin = books.first(where: {
               $0.fileNames.count <= 1 && $0.title == book.title && $0.author == book.author
                   && Self.fileSize(fileURL(for: $0)) == size
           })
        {
            try? fm.removeItem(at: dest)
            try? fm.removeItem(at: coverURL(for: book))
            // the call that picked it is answered with the book on the shelf, as a quick re-pick is (`ImportMemo`)
            ledger.record(twin.id, for: tickets)
            throw ImportError.duplicate(twin.title)
        }
        books.insert(book, at: 0)
        save()
        ledger.record(book.id, for: tickets)
        return book.id
    }

    /// What Readium finds in a book file: its title, author, blurb, year, ISBN and series go onto `book`, and its cover
    /// is written to the book's cover file. Throws when the file cannot be opened.
    @discardableResult
    private func readDetails(of book: inout Book, at url: URL, writeCover: Bool = true) async throws -> Data? {
        let publication = try await Readium.shared.open(url: url)
        if let title = publication.metadata.title, !title.isEmpty { book.title = title }
        // each person once (a book's details often name one twice), joined by " & " — a comma reads as "Last, First"
        // to BookMaster
        book.author = AuthorNames.joined(publication.metadata.authors.map(\.name))
        if let blurb = publication.metadata.description, !blurb.isEmpty {
            let text = BookText.plain(fromHTML: blurb)
            if !text.isEmpty { book.bookDescription = text }
        }
        if let published = publication.metadata.published {
            // UTC: a date at midnight UTC must not read as the previous year in the Americas
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            book.year = String(calendar.component(.year, from: published))
        }
        if let identifier = publication.metadata.identifier, let isbn = ISBN.normalize(identifier) {
            book.isbn = isbn
        }
        if let series = publication.metadata.belongsToSeries.first, !series.name.isEmpty {
            book.series = series.name
            book.seriesIndex = series.position
        }
        guard let image = try? await publication.cover().get(),
              let jpeg = image.jpegData(compressionQuality: 0.85)
        else { return nil }
        if writeCover, (try? jpeg.write(to: coverURL(for: book))) != nil {
            book.noteCover(.file, square: Self.coverIsSquare(jpeg))
        }
        return jpeg
    }

    private static func fileSize(_ url: URL) -> Int? {
        // through `FileManager`, not `URL.resourceValues`: those are cached on the URL instance
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return nil }
        return size.intValue
    }

    // MARK: - Changes

    /// Save a book the reader or player changed. Those hold their own copy of
    /// the book, so the BookMaster fields — which only a push reply or a shelf
    /// pull may change — are always kept from the stored one; writing back a
    /// stale copy must not undo them. Use `updateBookMaster` to change them.
    func update(_ book: Book) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        var incoming = book
        incoming.bookmasterId = books[i].bookmasterId
        incoming.bmStatus = books[i].bmStatus
        incoming.bmRating = books[i].bmRating
        incoming.bmRemotePercent = books[i].bmRemotePercent
        incoming.bmUpNext = books[i].bmUpNext
        // the cover's kind goes with the cover file, which only `setCover` and `removeCover` change: a sheet's copy
        // of the book, opened before a cover came down from BookMaster, must not say it is the one before
        incoming.coverSource = books[i].coverSource
        incoming.coverAt = books[i].coverAt
        incoming.coverSquare = books[i].coverSquare
        books[i] = incoming
        save()
    }

    /// Edit Details saved: the fields onto the book, and the BookMaster pin as the edit left it. A lookup that named a
    /// BookMaster shelf row pins the book to it; a match for a different book unpins it — `update` keeps the stored
    /// link, so the pin is applied here, against what the sheet opened with (a pin a push reply made while the sheet
    /// was open is not undone by a sheet that never touched it).
    func saveEdit(_ updated: Book, openedWith original: Book) {
        update(updated)
        // what was changed that BookMaster's book page holds too goes on to its catalogue row — for the book it was
        // before this edit: a lookup that moved the book to another shelf row (the pin below) is that book already
        let changes = BMCatalogueEdit.changes(from: original, to: updated)
        if !changes.isEmpty, updated.bookmasterId == original.bookmasterId,
           let pin = books.first(where: { $0.id == original.id })?.bookmasterId {
            Task { await BookMaster.shared.pushCatalogueEdit(pin: pin, changes: changes) }
        }
        guard updated.bookmasterId != original.bookmasterId else { return }
        updateBookMaster(original.id) {
            $0.bookmasterId = updated.bookmasterId
            if updated.bookmasterId == nil {
                // the shelf row's status, rating and place were the other book's
                $0.bmStatus = nil
                $0.bmRating = nil
                $0.bmRemotePercent = nil
                $0.bmUpNext = nil
            }
        }
    }

    /// Save what reading changed — the place, the marks the reader made, the sitting's time — onto the book as it is
    /// stored now. The reader holds its own copy of the whole `Book` from when it opened; writing that back with
    /// `update` would undo a title, shelf or note edited meanwhile.
    /// What a reader changed in its copy of a book since `base` — the record as that reader last had it — written
    /// onto the record as it is now, and nothing else. A reader holds its copy for hours (a book left open,
    /// narration behind a locked screen); writing all of it back undid what was done elsewhere meanwhile: Mark as
    /// Finished, Start Over, a saved word deleted from the list. Bookmarks, highlights and words merge item by item.
    func saveReading(_ book: Book, since base: Book) {
        mutate(book.id) {
            let stood = $0.progression
            if book.lastOpenedAt != base.lastOpenedAt { $0.lastOpenedAt = book.lastOpenedAt }
            if book.locatorJSON != base.locatorJSON { $0.locatorJSON = book.locatorJSON }
            // a non-finite progression (a half-reloaded webview reports 0/0) thrown into the
            // catalogue makes the whole encode fail — the place, the highlights, all of it;
            // the stored place stands instead
            if book.progression != base.progression, book.progression?.isFinite != false { $0.progression = book.progression }
            // read to its end it is finished, not set aside; read on from where it stood, it is being read again
            SetAside.cleared(at: $0.progression ?? 0, &$0)
            SetAside.readOn(from: stood, to: $0.progression, &$0)
            $0.bookmarks = Self.merge(book.bookmarks, since: base.bookmarks, onto: $0.bookmarks)
            $0.highlights = Self.merge(book.highlights, since: base.highlights, onto: $0.highlights)
            $0.words = Self.merge(book.words, since: base.words, onto: $0.words)
            if book.pages != base.pages { $0.pages = book.pages }
            if book.resumeDismissedAt != base.resumeDismissedAt { $0.resumeDismissedAt = book.resumeDismissedAt }
        }
    }

    /// `theirs` with what `mine` changed since `base`: items taken out, added and edited — each by its id.
    static func merge<T: Identifiable & Equatable>(_ mine: [T], since base: [T], onto theirs: [T]) -> [T] {
        guard mine != base else { return theirs }
        let before = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(mine.map(\.id))
        var out = theirs.filter { before[$0.id] == nil || kept.contains($0.id) }
        for item in mine {
            if let i = out.firstIndex(where: { $0.id == item.id }) {
                if before[item.id] != item { out[i] = item }
            } else if before[item.id] == nil {
                out.append(item)
            }
        }
        return out
    }

    /// The answer to "BookMaster has you at N% — jump there?": take its place
    /// (`fraction`) or, with nil, stay where this device is.
    func answerResume(_ id: UUID, fraction: Double?) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        var book = books[i]
        if let fraction { ResumeOffer.accept(&book, fraction: fraction) } else { ResumeOffer.decline(&book) }
        update(book)
    }

    /// Change one book's record as it is stored right now. This is what a player or reader should
    /// save a position with: writing back its own older copy of the whole `Book` would undo an
    /// edit made meanwhile (a title, a shelf, a note).
    func mutate(_ id: UUID, _ change: (inout Book) -> Void) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        var book = books[i]
        let before = book
        change(&book)
        guard book != books[i] else { return }
        // taken to its end by a sitting — read or heard — it is finished, as Mark as Finished makes it: the record
        // before the finish is kept for Undo (`noteFinished`)
        if (book.progression ?? 0) >= BulkStatus.finishedMargin, (before.progression ?? 0) < BulkStatus.finishedMargin {
            noteFinished(before)
        }
        books[i] = book
        save()
    }

    /// Change only the BookMaster fields of one book.
    func updateBookMaster(_ id: UUID, _ change: (inout Book) -> Void) {
        mutate(id, change)
    }

    /// Apply a whole shelf pull in one write.
    func applyShelf(_ changes: [(UUID, (inout Book) -> Void)]) {
        var changed = false
        for (id, change) in changes {
            guard let i = books.firstIndex(where: { $0.id == id }) else { continue }
            var book = books[i]
            change(&book)
            if book != books[i] { books[i] = book; changed = true }
        }
        if changed { save() }
    }

    // MARK: - Books from Google Drive

    /// The Drive files the library already holds a book for, downloaded or not.
    var driveFileIDs: Set<String> {
        Set(books.flatMap { $0.drive?.parts.map(\.id) ?? [] })
    }

    /// Put books found in the Drive on the shelf without downloading anything: each is a book with its title, ready
    /// to be downloaded when the reader asks. The first of `plans` ends up on top.
    @discardableResult
    func addFromDrive(_ plans: [DriveBooks.Plan]) -> [Book] {
        let now = Date()
        var added: [Book] = []
        // what each book on the phone weighs, read off the disk once — not once per Drive book
        let sizes = Dictionary(books.filter { !inCloud.contains($0.id) }.map { book in
            (book.id, fileURLs(for: book).reduce(Int64(0)) { $0 + (Self.fileSize($1).map(Int64.init) ?? 0) })
        }, uniquingKeysWith: { first, _ in first })
        for (n, plan) in plans.enumerated() where !plan.source.parts.isEmpty {
            if let have = existing(for: plan, sizes: sizes) {
                if have.exact { link(have.book.id, to: plan.source) }
                continue
            }
            let id = UUID()
            let names = plan.source.parts.enumerated().map {
                DriveBooks.localName(book: id, index: $0.offset, part: $0.element, audio: plan.isAudio)
            }
            var book = Book(
                id: id, title: plan.title, author: "", fileName: names[0], fileNames: names,
                addedAt: now.addingTimeInterval(-Double(n) * 0.001))
            book.trackTitles = plan.trackTitles
            book.drive = plan.source
            added.append(book)
        }
        guard !added.isEmpty else { return [] }
        books.insert(contentsOf: added, at: 0)
        inCloud.formUnion(added.map(\.id))
        save()
        return added
    }

    /// Drive audiobooks that were added in pieces — each chapter file taken for a book, then every one named for the same
    /// book by the lookup — become one: the first card takes the others' files, in order, and they go. Only cards with
    /// nothing on this phone, nothing coming down and nothing the reader has made (`DriveMerge`). Returns how many
    /// cards went.
    @discardableResult
    func joinDrivePieces() -> Int {
        let plans = DriveMerge.plans(books) { [self] book in
            DriveDownloads.shared.states[book.id] == nil
                && fileURLs(for: book).allSatisfy { !fm.fileExists(atPath: $0.path) }
        }
        var gone = 0
        for plan in plans {
            let others = books.filter { plan.remove.contains($0.id) }
            guard books.contains(where: { $0.id == plan.keep }), !others.isEmpty else { continue }
            // the files take their places in the one book's own names
            let names = plan.parts.enumerated().map {
                DriveBooks.localName(book: plan.keep, index: $0.offset, part: $0.element, audio: true)
            }
            mutate(plan.keep) { book in
                book.drive?.parts = plan.parts
                book.fileNames = names
                book.fileName = names[0]
                book.trackTitles = plan.trackTitles
                book.chapterCache = nil
                for other in others {
                    for name in other.collections where !book.collections.contains(name) { book.collections.append(name) }
                    if book.bookmasterId == nil { book.bookmasterId = other.bookmasterId }
                    if book.series == nil { book.series = other.series; book.seriesIndex = other.seriesIndex }
                    if book.bookDescription == nil { book.bookDescription = other.bookDescription }
                    if book.year == nil { book.year = other.year }
                    if book.isbn == nil { book.isbn = other.isbn }
                }
            }
            for other in others { delete(other) }
            gone += others.count
            Log.event("library", "joined \(others.count + 1) Drive pieces of “\(others[0].title)” into one book")
        }
        return gone
    }

    /// The book the library already has for this one, however it got here (the Files app, an earlier Drive download): the
    /// same size of file, or the same name — a name like "David Wong - John Dies at the End" matching that title by that
    /// author. `exact`: the files are the very same size, so the copy on the phone *is* the Drive file. `sizes`: what each
    /// book on the phone weighs (`addFromDrive` reads them once).
    func existing(for plan: DriveBooks.Plan, sizes: [UUID: Int64]) -> (book: Book, exact: Bool)? {
        let size = plan.source.bytes
        let whole = Self.fold(plan.title)
        let (left, right) = MetadataLookup.splitName(plan.title)
        // the same name; or "Title - Author" either way round, with that author. A part of a name alone is not the
        // book: "Mistborn - The Well of Ascension" was taken for a "Mistborn" already there, and silently not added
        func sameName(_ book: Book) -> Bool {
            let title = Self.fold(book.title)
            guard !title.isEmpty else { return false }
            if title == whole { return true }
            guard !right.isEmpty, !book.author.isEmpty else { return false }
            return (title == Self.fold(left) && BMShelf.authorsAgree(right, book.author))
                || (title == Self.fold(right) && BMShelf.authorsAgree(left, book.author))
        }
        var byTitle: Book?
        for book in books where book.isAudio == plan.isAudio {
            if size > 0, let have = sizes[book.id], have == size { return (book, true) }
            if byTitle == nil, sameName(book) { byTitle = book }
        }
        return byTitle.map { ($0, false) }
    }

    /// A book already in the library turns out to be this Drive file: it keeps its place and notes, and learns where it
    /// came from — so "Remove Download" can free its space and the Drive can give it back.
    private func link(_ id: UUID, to source: GoogleDrive.Source) {
        mutate(id) { book in
            guard book.drive == nil, book.fileNames.count == source.parts.count else { return }
            var linked = source
            linked.finished = true
            book.drive = linked
        }
    }

    /// The files of a Drive book are all down: the book is available now, and what its files say about it (title,
    /// author, cover, blurb, tags) is read as an import reads it — onto what the reader has not already changed.
    func driveDownloadFinished(_ id: UUID) async {
        guard let book = books.first(where: { $0.id == id }), let source = book.drive else { return }
        // only a book whose every part is there is available
        guard fileURLs(for: book).allSatisfy({ fm.fileExists(atPath: $0.path) }) else { return }
        inCloud.remove(id)
        missing.remove(id)
        // downloaded again after "Remove Download": the details were read the first time, and the cover may be one
        // the reader has picked since — the file's own would be written over it
        guard !source.finished else { return }
        var fresh = book
        // the file's own art, offered by the rule (`offerCover`): it replaces a lookup's jacket from when the book
        // was only a name, never one the reader picked
        var art: Data?
        if book.isAudio {
            let tags = await audioTags(at: fileURL(for: book))
            if let album = tags.album { fresh.title = album }
            if let artist = tags.artist { fresh.author = artist }
            if let data = tags.artwork, let image = UIImage(data: data) { art = image.jpegData(compressionQuality: 0.85) }
        } else {
            // a file Readium cannot open keeps its name for a title, and says so when it is opened
            art = (try? await readDetails(of: &fresh, at: fileURL(for: book), writeCover: false)) ?? nil
        }
        mutate(id) { b in
            if b.title == source.guessedTitle, !fresh.title.isEmpty { b.title = fresh.title }
            if b.author.isEmpty { b.author = fresh.author }
            if b.bookDescription == nil { b.bookDescription = fresh.bookDescription }
            if b.year == nil { b.year = fresh.year }
            if b.isbn == nil { b.isbn = fresh.isbn }
            if b.series == nil { b.series = fresh.series; b.seriesIndex = fresh.seriesIndex }
            b.drive?.finished = true
        }
        if let art { offerCover(art, to: id, source: .file) }
        coverChanged()
    }

    /// Album, artist and artwork from an audio file's tags.
    private func audioTags(at url: URL) async -> (album: String?, artist: String?, artwork: Data?) {
        let metadata = (try? await AVURLAsset(url: url).load(.metadata)) ?? []
        func item(_ key: AVMetadataKey) -> AVMetadataItem? { metadata.first { $0.commonKey == key } }
        let album = await Self.text(item(.commonKeyAlbumName))
        let artist = await Self.text(item(.commonKeyArtist))
        let artwork = await Self.bytes(item(.commonKeyArtwork))
        return (album?.isEmpty == false ? album : nil, artist, artwork)
    }

    /// Give back the space a Drive book takes: its files go, the book stays in the library (with its place) and
    /// can be downloaded again.
    func removeDownload(_ id: UUID) {
        guard let book = books.first(where: { $0.id == id }), book.drive != nil else { return }
        DriveDownloads.shared.cancel(id)
        for url in fileURLs(for: book) { try? fm.removeItem(at: url) }
        inCloud.insert(id)
    }

    /// Free the space a book's files take and keep the book — its place, highlights, notes, rating and sittings: a
    /// Drive book can be downloaded again, any other is given its file back from Files (`relink`). What is open,
    /// playing or read aloud from those files is put away by the caller first (`AppRouter.removeFile`). A book whose
    /// file was its only copy used to leave the library with it.
    func removeFile(_ id: UUID) { removeFiles([id]) }

    /// `removeFile` for several at once, with one Undo for all (a Drive book's download is not part of it: it comes
    /// down again).
    func removeFiles(_ ids: [UUID]) {
        let chosen = ids.compactMap { id in books.first { $0.id == id } }
        for book in chosen where book.drive != nil { removeDownload(book.id) }
        let local = chosen.filter { $0.drive == nil }
        guard !local.isEmpty else { return }
        // set aside, not deleted, while Undo is offered
        finishRemoval()
        let held = Self.heldFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        var entries: [Removal.Entry] = []
        for book in local {
            entries.append(.init(book: book, index: 0, wasMissing: missing.contains(book.id), wasInCloud: false))
            setAside(book, in: held, cover: false)
            mutate(book.id) { $0.fileRemoved = true }
            missing.insert(book.id)
            Log.event("library", "file of “\(book.title)” removed, the book kept")
        }
        undoable = Removal(entries: entries, fileOnly: true, held: held)
        finishedUndo = nil   // another undo took the note: a finish it was offering stands
    }

    /// Finished books whose files are on this device, with the bytes each would free — what the
    /// settings sweep counts and clears.
    func clearableFinished() -> [(book: Book, bytes: Int64)] {
        books.compactMap { book in finishedBytes(of: book).map { (book, $0) } }
    }

    /// What clearing one finished book's files would free, or nil when it is not finished or has none on this iPhone.
    func finishedBytes(of book: Book) -> Int64? {
        guard (book.progression ?? 0) >= 0.995, !inCloud.contains(book.id) else { return nil }
        let bytes = fileURLs(for: book).reduce(Int64(0)) { $0 + (Self.fileSize($1).map(Int64.init) ?? 0) }
        return bytes > 0 ? bytes : nil
    }

    // MARK: - Shelves

    private func saveShelves() { UserDefaults.standard.set(shelves, forKey: "shelves") }

    /// Where a shelf's own order is kept between launches (one dictionary for every shelf: name → book ids).
    nonisolated static let shelfOrdersKey = "shelf-orders"

    nonisolated private static func loadShelfOrders() -> [String: [UUID]] {
        guard let data = UserDefaults.standard.data(forKey: shelfOrdersKey),
              let held = try? JSONDecoder().decode([String: [UUID]].self, from: data)
        else { return [:] }
        return held
    }

    private func saveShelfOrders() {
        guard let data = try? JSONEncoder().encode(shelfOrders) else { return }
        UserDefaults.standard.set(data, forKey: Self.shelfOrdersKey)
    }

    /// A shelf of the reader's own, put in the order they dragged its books into (`ShelfArrangeView`). Empty forgets
    /// the shelf's order, and the sort menu stops offering theirs for it.
    func setShelfOrder(_ ids: [UUID], for shelf: String) {
        guard shelves.contains(shelf) else { return }
        if ids.isEmpty {
            guard shelfOrders[shelf] != nil else { return }
            shelfOrders[shelf] = nil
        } else {
            guard shelfOrders[shelf] != ids else { return }
            shelfOrders[shelf] = ids
        }
        saveShelfOrders()
    }

    /// The order arranged for a shelf, when it has one.
    func shelfOrder(_ shelf: String) -> [UUID]? {
        guard let order = shelfOrders[shelf], !order.isEmpty else { return nil }
        return order
    }

    /// Make a shelf; returns its name as stored, or the existing one when the
    /// name is taken (case-insensitively). Blank names are refused.
    @discardableResult
    func addShelf(_ raw: String) -> String? {
        // "~" marks the built-in filters ("All", "Up next") in the library's chip row
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).drop(while: { $0 == "~" })
        let clean = String(name).trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty, clean.count <= 40 else { return nil }
        if let existing = shelves.first(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) { return existing }
        shelves.append(clean)
        saveShelves()
        return clean
    }

    func renameShelf(_ old: String, to raw: String) {
        let new = raw.trimmingCharacters(in: .whitespaces)
        guard let i = shelves.firstIndex(of: old), !new.isEmpty, new.count <= 40, !new.hasPrefix("~"),
              !shelves.contains(where: { $0 != old && $0.caseInsensitiveCompare(new) == .orderedSame })
        else { return }
        shelves[i] = new
        // keep the library on the shelf it was showing
        if UserDefaults.standard.string(forKey: "libraryShelf") == old {
            UserDefaults.standard.set(new, forKey: "libraryShelf")
        }
        for j in books.indices {
            books[j].collections = books[j].collections.map { $0 == old ? new : $0 }
        }
        // the shelf's own order goes with its name
        if let order = shelfOrders.removeValue(forKey: old) {
            shelfOrders[new] = order
            saveShelfOrders()
        }
        saveShelves()
        save()
    }

    func deleteShelf(_ name: String) {
        shelves.removeAll { $0 == name }
        for j in books.indices { books[j].collections.removeAll { $0 == name } }
        // a shelf gone takes its order with it
        if shelfOrders.removeValue(forKey: name) != nil { saveShelfOrders() }
        saveShelves()
        save()
    }

    /// Put books on a shelf, or take them off it.
    func setShelf(_ name: String, on ids: [UUID], member: Bool) {
        let wanted = Set(ids)
        for j in books.indices where wanted.contains(books[j].id) {
            let has = books[j].collections.contains(name)
            if member, !has { books[j].collections.append(name) }
            if !member, has { books[j].collections.removeAll { $0 == name } }
        }
        save()
    }

    /// A bookmark's note and colour saved from its sheet or the Bookmarks list: onto the book as it stands now, so a
    /// note written in either place is the one both read.
    func setBookmark(_ saved: Bookmark, in bookID: UUID) {
        mutate(bookID) { book in
            guard let i = book.bookmarks.firstIndex(where: { $0.id == saved.id }) else { return }
            book.bookmarks[i] = saved
        }
    }

    enum ShelfState { case none, some, all }

    func state(of name: String, among ids: [UUID]) -> ShelfState {
        let wanted = Set(ids)
        let mine = books.filter { wanted.contains($0.id) }
        let on = mine.filter { $0.collections.contains(name) }.count
        if on == 0 { return .none }
        return on == mine.count ? .all : .some
    }

    /// A cover file changed on disk — views read covers by path, so nudge them to look again.
    /// A cover was replaced — the thumbnails are stale (rare enough that
    /// dropping them all is simpler than tracking which size keys exist).
    /// `coverRevision` lets the player and other holders of a decoded cover
    /// notice the swap without watching every `books` change.
    @Published private(set) var coverRevision = 0
    func coverChanged() {
        coverThumbs.removeAllObjects()
        coverRevision += 1
        objectWillChange.send()
    }

    /// Finished: it leaves the Continue card and BookMaster shelves it as read.
    /// The position is left alone, so reopening still lands where they stopped.
    func markFinished(_ id: UUID) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        let before = books[i]
        books[i].progression = 1
        SetAside.clear(&books[i])
        noteFinished(before)
        save()
        // a finished book's plan is done with: its morning is taken back (`FinishPlan.isStale`). Posted, not called, so
        // this file needs nothing of UIKit — `Reminders` listens
        NotificationCenter.default.post(name: Self.plansChanged, object: nil)
        let book = books[i]
        let key = book.id.uuidString
        let ref = book.bookMasterRef
        let audio = book.isAudio
        Task { [weak self] in
            await BookMaster.shared.syncProgress(
                bookKey: key, ref: ref, percent: 1, isAudio: audio, force: true,
                pinned: { [weak self] pin in self?.updateBookMaster(id) { $0.bookmasterId = pin } })
        }
    }

    /// The select bar's Finished: each ticked book as Mark as Finished makes it, and one Undo for the lot — "5 books
    /// marked finished · Undo" puts every one back. A book at a time, each finish took the note from the one before,
    /// and Undo brought back only the last; the rest stayed finished here and on BookMaster.
    func markFinished(_ ids: [UUID]) {
        var before: [Book] = []
        for id in ids {
            guard let book = books.first(where: { $0.id == id }) else { continue }
            markFinished(id)
            if (book.progression ?? 0) < BulkStatus.finishedMargin { before.append(book) }
        }
        finishedUndo = before.isEmpty ? nil : FinishedRestore(books: before)
    }

    /// A rating from the book's sheet: kept on the book, and sent to BookMaster with the place the reader is
    /// at (never a place behind BookMaster's own).
    func rate(_ id: UUID, stars: Int) {
        guard (1...5).contains(stars), let i = books.firstIndex(where: { $0.id == id }) else { return }
        // The stars are the reader's whether or not there is a place to send them with: a book that has not been
        // opened yet still keeps its rating, and only the push waits for a place.
        books[i].bmRating = stars
        save()
        let place = max(books[i].progression ?? 0, (books[i].bmRemotePercent ?? 0) / 100)
        guard place > 0 else { return }   // BookMaster takes a rating with a place; none yet, keep it here
        let book = books[i]
        let key = book.id.uuidString
        let ref = book.bookMasterRef
        let audio = book.isAudio
        Task { [weak self] in
            await BookMaster.shared.syncProgress(
                bookKey: key, ref: ref, percent: place, isAudio: audio, rating: stars, force: true,
                pinned: { [weak self] pin in self?.updateBookMaster(id) { $0.bookmasterId = pin } })
        }
    }

    /// Back to the start — for a re-read, or one abandoned part way.
    func restart(_ id: UUID) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        books[i].progression = 0
        books[i].locatorJSON = nil
        books[i].audioPosition = nil
        books[i].lastOpenedAt = nil
        SetAside.clear(&books[i])        // started over, it is not one set aside (`SetAside`)
        ResumeOffer.decline(&books[i])   // starting over on purpose is not a question to ask again on the next open
        FinishedAsk.forget(id)           // finished again, it may be asked about again
        save()
    }

    /// Set a book aside: the reader has stopped reading it, without finishing it (`SetAside`). Its place is kept, so
    /// picking it up again goes back to where they stopped, and nothing is sent to BookMaster.
    func setAside(_ id: UUID) {
        mutate(id) { SetAside.set(&$0) }
        // an audiobook taken off the shelf has nothing left in the queue line
        AudioQueue.shared.drop(id)
    }

    /// Pick a book set aside up again: the mark goes and its place stays where the reader stopped (`SetAside`).
    func pickUp(_ id: UUID) {
        mutate(id) { SetAside.pickUp(&$0) }
    }

    /// A book has just been finished — Mark as Finished, a page read to its end or a voice heard to its end: the
    /// record as it was before the finish is kept for Undo (`FinishedRestore`). A book finished already keeps nothing —
    /// there is nothing to put back.
    private func noteFinished(_ before: Book) {
        guard (before.progression ?? 0) < BulkStatus.finishedMargin else { return }
        finishedUndo = FinishedRestore(books: [before])
    }

    /// Undo a finish: the book back as it was before — its place, locator and audio position, its plan, whether it
    /// was set aside, and the BookMaster percent and status it had — and that place pushed back to BookMaster, so the
    /// shelf says reading again rather than read. The plan it had is lined up again (`Reminders`).
    func undoFinished() {
        guard let finished = finishedUndo else { return }
        finishedUndo = nil
        var undone = 0
        for before in finished.books {
            guard let i = books.firstIndex(where: { $0.id == before.id }) else { continue }
            books[i].progression = before.progression
            books[i].locatorJSON = before.locatorJSON
            books[i].audioPosition = before.audioPosition
            books[i].planDue = before.planDue
            books[i].setAside = before.setAside
            books[i].bmRemotePercent = before.bmRemotePercent
            books[i].bmStatus = before.bmStatus
            undone += 1
            // the place it had goes back to BookMaster, below the finished margin so the shelf says reading again
            let book = books[i]
            let key = book.id.uuidString
            let ref = book.bookMasterRef
            let audio = book.isAudio
            let percent = min(max(before.progression ?? 0, (before.bmRemotePercent ?? 0) / 100), 0.99)
            Task { [weak self] in
                await BookMaster.shared.syncProgress(
                    bookKey: key, ref: ref, percent: percent, isAudio: audio, force: true,
                    pinned: { [weak self] pin in self?.updateBookMaster(book.id) { $0.bookmasterId = pin } })
            }
        }
        guard undone > 0 else { return }
        save()
        // the plans they had are said again: their mornings are lined up as they were before the finish
        NotificationCenter.default.post(name: Self.plansChanged, object: nil)
        Log.event("library", finished.books.count == 1
            ? "finish of “\(finished.books[0].title)” undone" : "finish of \(undone) books undone")
    }

    /// The moment for Undo has gone, or another undo took the note: the finish stands.
    func finishFinishedUndo() { finishedUndo = nil }

    /// Forget every BookMaster tie — after unlinking, or on a restored library.
    func clearBookMasterFields() {
        for i in books.indices {
            books[i].bookmasterId = nil
            books[i].bmStatus = nil
            books[i].bmRating = nil
            books[i].bmRemotePercent = nil
            books[i].bmUpNext = nil
        }
        save()
    }

    /// Remove books from the library as the reader asked, with Undo: their files and covers are set aside, and deleted
    /// when the moment for Undo has gone (`finishRemoval`). Whatever is open or playing from them is put away by the
    /// caller first (`AppRouter.putAway`).
    func remove(_ chosen: [Book]) {
        finishRemoval()
        let held = Self.heldFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? fm.createDirectory(at: held, withIntermediateDirectories: true)
        // where each stood in the list as it was, so Undo, putting them back lowest first, restores the order
        let ids = Set(chosen.map(\.id))
        var entries: [Removal.Entry] = []
        for (index, stored) in books.enumerated() where ids.contains(stored.id) {
            entries.append(.init(book: stored, index: index, wasMissing: missing.contains(stored.id),
                                 wasInCloud: inCloud.contains(stored.id)))
            DriveDownloads.shared.cancel(stored.id)
            setAside(stored, in: held, cover: true)
            inCloud.remove(stored.id)
            missing.remove(stored.id)
        }
        books.removeAll { ids.contains($0.id) }
        guard !entries.isEmpty else { try? fm.removeItem(at: held); return }
        coverThumbs.removeAllObjects()
        save()
        undoable = Removal(entries: entries, fileOnly: false, held: held)
        finishedUndo = nil   // another undo took the note: a finish it was offering stands
        Log.event("library", "removed \(entries.count) book(s), Undo offered")
    }

    /// A book's files (and its cover) moved into `folder`, under their own names.
    private func setAside(_ book: Book, in folder: URL, cover: Bool) {
        let dir = folder.appendingPathComponent(book.id.uuidString, isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for url in fileURLs(for: book) where fm.fileExists(atPath: url.path) {
            try? fm.moveItem(at: url, to: dir.appendingPathComponent(url.lastPathComponent))
        }
        let coverFile = coverURL(for: book)
        if cover, fm.fileExists(atPath: coverFile.path) {
            try? fm.moveItem(at: coverFile, to: dir.appendingPathComponent("cover.jpg"))
        }
    }

    /// Undo: the books back where they stood, with their files, covers, places and notes.
    func undoRemoval() {
        guard let removal = undoable else { return }
        undoable = nil
        for entry in removal.entries.sorted(by: { $0.index < $1.index }) {
            let book = entry.book
            let dir = removal.held.appendingPathComponent(book.id.uuidString, isDirectory: true)
            for url in fileURLs(for: book) {
                let kept = dir.appendingPathComponent(url.lastPathComponent)
                if fm.fileExists(atPath: kept.path), !fm.fileExists(atPath: url.path) { try? fm.moveItem(at: kept, to: url) }
            }
            let keptCover = dir.appendingPathComponent("cover.jpg")
            if fm.fileExists(atPath: keptCover.path) { try? fm.moveItem(at: keptCover, to: coverURL(for: book)) }
            if removal.fileOnly {
                mutate(book.id) { $0.fileRemoved = book.fileRemoved }
                if !entry.wasMissing { missing.remove(book.id) }
            } else if !books.contains(where: { $0.id == book.id }) {
                books.insert(book, at: min(entry.index, books.count))
                if entry.wasMissing { missing.insert(book.id) }
                if entry.wasInCloud { inCloud.insert(book.id) }
            }
        }
        try? fm.removeItem(at: removal.held)
        coverChanged()
        save()
        Log.event("library", "removal undone")
    }

    /// The moment for Undo has gone: what was set aside is deleted.
    func finishRemoval() {
        guard let removal = undoable else { return }
        undoable = nil
        try? fm.removeItem(at: removal.held)
    }

    func delete(_ book: Book) {
        DriveDownloads.shared.cancel(book.id)
        inCloud.remove(book.id)
        missing.remove(book.id)
        for url in fileURLs(for: book) { try? fm.removeItem(at: url) }
        try? fm.removeItem(at: coverURL(for: book))
        for entry in book.coverHistory { try? fm.removeItem(at: keptCoverURL(entry.key)) }
        coverThumbs.removeAllObjects()
        books.removeAll { $0.id == book.id }
        save()
    }

    /// Inserts a book brought back by backup restore (files already copied). Written down by `restoreFinished`, once
    /// for the whole backup: saving and re-checking every file in the library per book made a big restore slower with
    /// every book it brought back.
    func addRestored(_ book: Book) {
        for name in book.collections where !shelves.contains(name) { shelves.append(name) }
        books.insert(book, at: 0)
    }

    func restoreFinished() {
        saveShelves()
        save()
        refreshMissing()   // a Drive book restored without its files is waiting to be downloaded
    }

    /// The orders the sort menu offers — the rules live in `BookSort` so the
    /// Linux checks run the same ones.
    typealias SortOrder = BookSort.Order

    /// Filtered + sorted view of the catalogue for the library screen.
    func sortedBooks(order: SortOrder, query: String) -> [Book] {
        BookSort.sorted(BookSort.filtered(books, query: query), order: order)
    }

    /// The book after `book` in its series, when the library has it and it is not finished.
    func nextInSeries(after book: Book) -> Book? {
        guard let series = book.series, let index = book.seriesIndex else { return nil }
        return books
            .filter { $0.series == series && ($0.seriesIndex ?? 0) > index && ($0.progression ?? 0) < 0.995 }
            .min { ($0.seriesIndex ?? 0) < ($1.seriesIndex ?? 0) }
    }

    // MARK: - Duplicates

    /// Letters and digits only, no case or accents: "The Hobbit." and "the hobbit" are one title.
    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// Books that are the same title by the same author in the same kind (text or audio) — a copy imported
    /// twice. The one to keep comes first: a copy that can still be opened, then the furthest along, then the
    /// most marked up (`DuplicateRule`, checked, because merging deletes the others' files).
    func duplicateGroups() -> [[Book]] {
        var groups: [String: [Book]] = [:]
        // a PDF's text version shares its title and author on purpose: it is not a second copy (merging the two
        // deleted one, and put the PDF's highlights where the text version can't place them)
        for book in books where book.textVersionOf == nil {
            let title = Self.fold(book.title)
            guard !title.isEmpty else { continue }
            groups["\(title)|\(Self.fold(book.author))|\(book.isAudio ? "a" : "b")", default: []].append(book)
        }
        return groups.values
            .filter { $0.count > 1 }
            .map { group in
                group.sorted { DuplicateRule.keepFirst($0, $1, fileless: hasNoFile) }
            }
            .sorted { $0[0].sortTitle.localizedStandardCompare($1[0].sortTitle) == .orderedAscending }
    }

    /// Fold copies of one book into `keep`: what they hold (highlights, bookmarks, shelves, the furthest place) is
    /// kept, their files are removed.
    func merge(keep: UUID, removing ids: [UUID]) {
        let others = books.filter { ids.contains($0.id) && $0.id != keep }
        guard !others.isEmpty else { return }
        mutate(keep) { b in
            for o in others {
                let marked = Set(b.highlights.map(\.locatorJSON))
                b.highlights += o.highlights.filter { !marked.contains($0.locatorJSON) }
                let bookmarked = Set(b.bookmarks.map(\.locatorJSON))
                let heard = Set(b.bookmarks.compactMap(\.audioPosition))
                b.bookmarks += o.bookmarks.filter { bm in
                    // an audiobook's bookmarks are different moments, never one page: kept by their moment
                    if let moment = bm.audioPosition { return !heard.contains(moment) }
                    return !bookmarked.contains(bm.locatorJSON)
                }
                for name in o.collections where !b.collections.contains(name) { b.collections.append(name) }
                let saved = Set(b.words.map { $0.word.lowercased() })
                b.words += o.words.filter { !saved.contains($0.word.lowercased()) }
                if (o.progression ?? 0) > (b.progression ?? 0) {
                    b.progression = o.progression
                    b.locatorJSON = o.locatorJSON
                    b.audioPosition = o.audioPosition
                    b.lastOpenedAt = o.lastOpenedAt ?? b.lastOpenedAt
                }
                if b.bookmasterId == nil { b.bookmasterId = o.bookmasterId }
                if b.series == nil { b.series = o.series; b.seriesIndex = o.seriesIndex }
            }
        }
        for o in others { delete(o) }
    }

    // MARK: - Persistence

    /// The catalogue is written behind the main thread: the reader saves its place every few seconds, and encoding
    /// every book (highlights and all) there was a stutter on a big library. Saves close together are one write.
    private func save() {
        writer.write(books, to: catalogueURL)
        SpotlightIndexer.shared.libraryChanged(self)
    }

    /// Wait for a catalogue write in flight — the app is going to the background, where it may be suspended.
    func flushSaves() { writer.flush() }
}

/// Writes the catalogue on a queue of its own, newest copy only: a write asked for while one is waiting replaces it.
final class CatalogueWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.possiblypengu.readileaf.catalogue", qos: .utility)
    private let lock = NSLock()
    private var pending: [Book]?

    func write(_ books: [Book], to url: URL) {
        lock.lock()
        let waiting = pending != nil
        pending = books
        lock.unlock()
        guard !waiting else { return }
        queue.async { [self] in
            lock.lock()
            let latest = pending
            pending = nil
            lock.unlock()
            guard let latest else { return }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            do {
                try encoder.encode(latest).write(to: url, options: .atomic)
            } catch {
                Log.error("library", "catalogue save failed: \(error.localizedDescription)")
            }
        }
    }

    func flush() { queue.sync {} }
}
