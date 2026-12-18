import Foundation

// The BookMaster tab's pages are drawn here, natively, from what the bridge answers (BookMaster's
// `functions/_lib/routes/readileaf.ts`). This file is the pure half: the pages and where an address leads, the
// answers' shapes and the arithmetic the pages show. Foundation only, so `Checks/bookmaster` compiles it on Linux
// and decodes `BMFake`'s answers through it.

// MARK: - The pages

/// The BookMaster tab's pages, each once, in the order the tab's one menu lists them — the chapters of the reading
/// year, as BookMaster's own five-place nav (Today, Library, Find, Progress, Together) are with Series, Wrapped and
/// Profile beside them. Every one is drawn here; only the chat is still BookMaster's own page (`BMChatScreen`), because
/// Quest Log's room in it is Quest Log's encrypted page and the app holds no keys.
enum BMPage: String, CaseIterable, Identifiable, Hashable {
    case today, shelf, together, progress, find, series, wrapped, profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .shelf: return "Shelf"
        case .together: return "Together"
        case .progress: return "Progress"
        case .find: return "Find a Book"
        case .series: return "Series"
        case .wrapped: return "Wrapped"
        case .profile: return "Profile"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .shelf: return "books.vertical"
        case .together: return "person.2"
        case .progress: return "chart.bar"
        case .find: return "magnifyingglass"
        case .series: return "square.stack"
        case .wrapped: return "gift"
        case .profile: return "person.crop.circle"
        }
    }

    /// The page's address on BookMaster — what a notice or a link names it by.
    var path: String {
        switch self {
        case .today: return "/dashboard"
        case .shelf: return "/library"
        case .together: return "/together"
        case .progress: return "/progress"
        case .find: return "/search"
        case .series: return "/series"
        case .wrapped: return "/wrapped"
        case .profile: return "/profile"
        }
    }

    /// The pages BookMaster folded into others (its `REDIRECTS`): old links still land on the page that has them.
    static let formerPaths: [String: BMPage] = [
        "/stats": .progress, "/goals": .progress, "/achievements": .progress, "/discover": .find,
    ]

    /// The page a path is, or lies under ("/library/42" is the shelf's). Nil for one the tab has no page for.
    static func at(path: String) -> BMPage? {
        let trimmed = BMWebNav.trimmed(path)
        if let former = formerPaths.first(where: { trimmed == $0.key || trimmed.hasPrefix($0.key + "/") }) {
            return former.value
        }
        return allCases.first { trimmed == $0.path || trimmed.hasPrefix($0.path + "/") }
    }
}

/// The chapters of the reading year: each page of the tab is one, numbered as a book's front matter numbers them.
enum BMChapter {
    /// 1 is "I", 4 is "IV", 14 is "XIV"; anything less than one is its number.
    static func roman(_ n: Int) -> String {
        guard n > 0 else { return String(n) }
        let table: [(Int, String)] = [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"),
                                     (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
        var left = n, out = ""
        for (value, symbol) in table {
            while left >= value {
                out += symbol
                left -= value
            }
        }
        return out
    }

    /// The chapter a page of the tab is: 1 for Today … 8 for Profile, 0 when the tab has no such page.
    static func number(of page: BMPage) -> Int { (BMPage.allCases.firstIndex(of: page) ?? -1) + 1 }
}

/// Where the BookMaster tab can go: a chapter of the reading year (the tab's own pages), and what lies below a chapter
/// — a book, a series, the notifications, the badge wall, the phone's own reading figures, the quotes kept.
enum BMDestination: Hashable {
    case chapter(BMPage)
    case book(BMBookKey)
    case series(String)
    case inbox
    case badges
    case phoneStats
    case kept
}

/// Where a BookMaster address leads inside the app: one of the tab's pages, a book on the shelf, a series, the chat —
/// or, for an address none of those is (a `/link/…` hand-off, a page BookMaster adds later), BookMaster's own page over
/// the app.
enum BMRoute: Equatable {
    case page(BMPage)
    /// `/library/<shelf row>` — the row's own page.
    case book(String)
    /// `/series/<id>`.
    case series(String)
    case chat
    case web(URL)

    static func of(_ url: URL) -> BMRoute {
        guard url.host?.lowercased() == BMLinkURL.bookMasterHost else { return .web(url) }
        let path = BMWebNav.trimmed(url.path)
        if path == "/chat" || path == "/embed/chat" { return .chat }
        let parts = path.split(separator: "/").map(String.init)
        if parts.count == 2, parts[0] == "library", !parts[1].isEmpty { return .book(parts[1]) }
        if parts.count == 2, parts[0] == "series", !parts[1].isEmpty { return .series(parts[1]) }
        // a page, or somewhere under one ("/together/suggestions"): the native page is nearer than BookMaster's own
        if let page = BMPage.at(path: path) { return .page(page) }
        if path == "/" || path.isEmpty { return .page(.today) }
        return .web(url)
    }
}

// MARK: - Reading the bridge's answers

/// Any key: the bridge answers in D1's column names (snake_case) and its own camelCase side by side, so each model
/// names its keys as they come.
struct BMKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ key: String) { stringValue = key }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

/// One element of a list, read on its own: a row this build cannot read is left out rather than taking the whole
/// answer with it.
struct BMLossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Reads that never throw. D1 hands back numbers, but a column can be missing or null, a boolean is 0 or 1, and a
/// figure can arrive as a string: each read takes what is there and says nil for what is not.
extension KeyedDecodingContainer where K == BMKey {
    func string(_ key: String) -> String? {
        let k = BMKey(key)
        if let s = try? decodeIfPresent(String.self, forKey: k) { return s }
        if let d = try? decodeIfPresent(Double.self, forKey: k), d.isFinite {
            return d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : String(d)
        }
        return nil
    }

    func double(_ key: String) -> Double? {
        let k = BMKey(key)
        if let d = try? decodeIfPresent(Double.self, forKey: k) { return d.isFinite ? d : nil }
        if let s = try? decodeIfPresent(String.self, forKey: k),
           let d = Double(s.trimmingCharacters(in: .whitespaces)), d.isFinite { return d }
        if let b = try? decodeIfPresent(Bool.self, forKey: k) { return b ? 1 : 0 }
        return nil
    }

    func int(_ key: String) -> Int? {
        guard let d = double(key), abs(d) < 1e15 else { return nil }
        return Int(d.rounded())
    }

    func bool(_ key: String) -> Bool? {
        let k = BMKey(key)
        if let b = try? decodeIfPresent(Bool.self, forKey: k) { return b }
        if let d = try? decodeIfPresent(Double.self, forKey: k) { return d != 0 }
        if let s = try? decodeIfPresent(String.self, forKey: k) { return s == "1" || s.lowercased() == "true" }
        return nil
    }

    func one<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        (try? decodeIfPresent(T.self, forKey: BMKey(key))) ?? nil
    }

    func list<T: Decodable>(_ key: String, of type: T.Type = T.self) -> [T] {
        ((try? decodeIfPresent([BMLossy<T>].self, forKey: BMKey(key))) ?? nil)?.compactMap(\.value) ?? []
    }

    /// A list of words, as the catalogue keeps genres: a JSON array, or the same array as text (`'["Fiction"]'`).
    func words(_ key: String) -> [String] {
        let k = BMKey(key)
        if let list = try? decodeIfPresent([String].self, forKey: k) { return list }
        guard let text = try? decodeIfPresent(String.self, forKey: k),
              let parsed = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Any]
        else { return [] }
        return parsed.compactMap { $0 as? String }.filter { !$0.isEmpty }
    }
}

/// How far into a book a row is, the way the bridge's `percentThrough` puts it: the real pages when the catalogue
/// knows them, else the pushed percent, else an audiobook's stored figure. 0–100, or nil when it cannot be said.
enum BMPercent {
    static func through(currentPage: Int?, totalPages: Int?, percent: Double?, audio: Bool) -> Double? {
        if let total = totalPages, total > 0, let page = currentPage {
            return min(100, max(0, (Double(page) / Double(total) * 1000).rounded() / 10))
        }
        if let percent { return min(100, max(0, percent <= 1 && percent > 0 && !audio ? percent * 100 : percent)) }
        if audio, let page = currentPage { return min(100, max(0, Double(page))) }
        return nil
    }

    /// "42%", or nil for nothing to say.
    static func label(_ value: Double?) -> String? {
        guard let value, value > 0 else { return nil }
        return "\(Int(value.rounded()))%"
    }
}

// MARK: - The headline figures

/// BookMaster's own counts for a reader (`getUserStats`): what both apps and the web agree on.
struct BMHeadline: Decodable, Hashable {
    var totalBooksAdded = 0
    var booksFinished = 0
    var totalPages = 0
    var currentStreak = 0
    var longestStreak = 0
    var genresRead = 0
    var sessionsLogged = 0
    var quotesSaved = 0
    var minutesRead = 0
    var booksReread = 0
    var nudgesSent = 0
    var commentsPosted = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        totalBooksAdded = c.int("totalBooksAdded") ?? 0
        booksFinished = c.int("booksFinished") ?? 0
        totalPages = c.int("totalPages") ?? 0
        currentStreak = c.int("currentStreak") ?? 0
        longestStreak = c.int("longestStreak") ?? 0
        genresRead = c.int("genresRead") ?? 0
        sessionsLogged = c.int("sessionsLogged") ?? 0
        quotesSaved = c.int("quotesSaved") ?? 0
        minutesRead = c.int("minutesRead") ?? 0
        booksReread = c.int("booksReread") ?? 0
        nudgesSent = c.int("nudgesSent") ?? 0
        commentsPosted = c.int("commentsPosted") ?? 0
    }
}

/// A reading goal and how far it has got (`/readileaf/overview`).
struct BMGoal: Decodable, Hashable, Identifiable {
    var id: String
    var type: String
    var target: Int
    var year: Int?
    var month: Int?
    var label: String?
    var current: Int
    var progress: Double

    static let kinds = ["yearly_books", "yearly_pages", "monthly_books"]

    init(id: String, type: String, target: Int, year: Int? = nil, month: Int? = nil, label: String? = nil,
         current: Int = 0, progress: Double = 0) {
        self.id = id
        self.type = type
        self.target = target
        self.year = year
        self.month = month
        self.label = label
        self.current = current
        self.progress = progress
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        guard let id = c.string("id") else {
            throw DecodingError.keyNotFound(BMKey("id"), .init(codingPath: c.codingPath, debugDescription: "a goal has no id"))
        }
        self.id = id
        type = c.string("type") ?? "yearly_books"
        target = max(1, c.int("target") ?? 1)
        year = c.int("year")
        month = c.int("month")
        label = c.string("label").flatMap { $0.isEmpty ? nil : $0 }
        current = c.int("current") ?? 0
        progress = min(1, max(0, c.double("progress") ?? Double(current) / Double(max(1, target))))
    }

    /// What it is, in words: its own label when it was given one.
    var title: String {
        if let label { return label }
        return Self.title(type: type, year: year, month: month)
    }

    static func title(type: String, year: Int?, month: Int?) -> String {
        switch type {
        case "yearly_pages": return year.map { "Pages in \($0)" } ?? "Pages this year"
        case "monthly_books":
            if let month, (1...12).contains(month) { return "Books in \(BMNumber.month(month))" }
            return "Books this month"
        default: return year.map { "Books in \($0)" } ?? "Books this year"
        }
    }

    /// "12 of 30 books", "4,210 of 10,000 pages".
    var figure: String {
        let unit = type == "yearly_pages" ? "pages" : (target == 1 ? "book" : "books")
        return "\(BMNumber.grouped(current)) of \(BMNumber.grouped(target)) \(unit)"
    }

    var met: Bool { current >= target }
}

/// A badge, earned or on its way (`/readileaf/achievements`, and the latest few in the overview).
struct BMBadge: Decodable, Hashable, Identifiable {
    var id: String
    var name: String
    var icon: String
    var description: String?
    var category: String?
    var xpReward: Int?
    var earned: Bool
    var earnedAt: String?
    var progress: Double

    init(id: String, name: String, icon: String, description: String? = nil, category: String? = nil,
         xpReward: Int? = nil, earned: Bool = false, earnedAt: String? = nil, progress: Double = 0) {
        self.id = id
        self.name = name
        self.icon = icon
        self.description = description
        self.category = category
        self.xpReward = xpReward
        self.earned = earned
        self.earnedAt = earnedAt
        self.progress = progress
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        name = c.string("name") ?? "Achievement"
        id = c.string("id") ?? name
        icon = c.string("icon") ?? "🏆"
        description = c.string("description")
        category = c.string("category")
        xpReward = c.int("xp_reward")
        earnedAt = c.string("earned_at")
        // the overview lists only earned ones and says so by their date
        earned = c.bool("earned") ?? (earnedAt != nil)
        progress = min(1, max(0, c.double("progress") ?? (earned ? 1 : 0)))
    }

    /// How far along, as a whole percent — what a locked badge's bar says beside it.
    var percent: Int { Int((progress * 100).rounded()) }
}

/// The badge wall, arranged as BookMaster's own (`AchievementsPanel`): shelves in its category order, each leading with what
/// was earned, newest first, and then what is closest — sixty-odd tiles in one grid, most of them locked, read as noise.
/// A shelf's count is always out of the whole category, whatever is being shown.
enum BMBadgeWall {
    enum Show: String, CaseIterable, Identifiable, Hashable {
        case all, earned, locked
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: return "All"
            case .earned: return "Earned"
            case .locked: return "Locked"
            }
        }
        func admits(_ badge: BMBadge) -> Bool {
            switch self {
            case .all: return true
            case .earned: return badge.earned
            case .locked: return !badge.earned
            }
        }
    }

    struct Shelf: Hashable, Identifiable {
        var category: String
        var earned: Int
        var total: Int
        var badges: [BMBadge]
        var id: String { category }
        var title: String { BMBadgeWall.title(category) }
    }

    /// BookMaster's categories, in its order (`Achievement['category']`); anything newer follows, as it first comes.
    static let order = ["books", "pages", "streak", "habit", "special"]

    static func category(_ badge: BMBadge) -> String {
        let named = (badge.category ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        return named.isEmpty ? "other" : named
    }

    static func title(_ category: String) -> String {
        switch category {
        case "books": return "Books"
        case "pages": return "Pages"
        case "streak": return "Streaks"
        case "habit": return "Habit"
        case "special": return "Special"
        default: return category.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Earned before locked; earned newest first; locked closest first; then by name, so the order never shuffles.
    static func byRelevance(_ a: BMBadge, _ b: BMBadge) -> Bool {
        if a.earned != b.earned { return a.earned }
        if a.earned {
            let left = a.earnedAt ?? "", right = b.earnedAt ?? ""
            if left != right { return left > right }
        } else if a.progress != b.progress {
            return a.progress > b.progress
        }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }

    static func categories(_ all: [BMBadge]) -> [String] {
        var seen: [String] = []
        for badge in all {
            let kind = category(badge)
            if !seen.contains(kind) { seen.append(kind) }
        }
        return order.filter(seen.contains) + seen.filter { !order.contains($0) }
    }

    static func shelves(_ all: [BMBadge], show: Show) -> [Shelf] {
        categories(all).compactMap { kind in
            let inKind = all.filter { category($0) == kind }
            let shown = inKind.filter(show.admits).sorted(by: byRelevance)
            guard !shown.isEmpty else { return nil }
            return Shelf(category: kind, earned: inKind.filter(\.earned).count, total: inKind.count, badges: shown)
        }
    }

    /// The XP the earned badges brought.
    static func xp(_ all: [BMBadge]) -> Int {
        all.filter(\.earned).reduce(0) { $0 + max(0, $1.xpReward ?? 0) }
    }

    static func count(_ all: [BMBadge], _ show: Show) -> Int { all.filter(show.admits).count }
}

/// What the Today page and the Progress page lead with (`/readileaf/overview`).
struct BMOverview: Decodable, Hashable {
    var stats = BMHeadline()
    var goals: [BMGoal] = []
    var recentAchievements: [BMBadge] = []
    var year: Int?
    var booksThisYear = 0
    var pagesThisYear = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        stats = c.one("stats") ?? BMHeadline()
        goals = c.list("goals")
        recentAchievements = c.list("recentAchievements")
        year = c.int("year")
        booksThisYear = c.int("booksThisYear") ?? 0
        pagesThisYear = c.int("pagesThisYear") ?? 0
    }

    /// This year's goals first (the monthly one for this month among them), then the rest, newest year first.
    func goals(in year: Int, month: Int) -> [BMGoal] {
        goals.filter { $0.year == nil || $0.year == year }
            .filter { $0.type != "monthly_books" || $0.month == nil || $0.month == month }
    }
}

/// One day of the last month (`recentActivity`).
struct BMActivityDay: Decodable, Hashable, Identifiable {
    var date: String
    var pages: Int
    var sessions: Int
    var id: String { date }

    init(date: String, pages: Int, sessions: Int) {
        self.date = date
        self.pages = pages
        self.sessions = sessions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        date = c.string("session_date") ?? ""
        pages = max(0, c.int("pages") ?? 0)
        sessions = c.int("sessions") ?? 0
    }
}

/// A book on the go, as the stats list them.
struct BMOnTheGo: Decodable, Hashable, Identifiable {
    var id: String
    var title: String
    var author: String?
    var coverUrl: String?
    var percent: Double?
    var format: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        id = c.string("id") ?? UUID().uuidString
        title = c.string("title") ?? "Untitled"
        author = c.string("author")
        coverUrl = c.string("cover_url")
        format = c.string("format")
        percent = BMPercent.through(currentPage: c.int("current_page"), totalPages: c.int("total_pages"),
                                    percent: c.double("percent"), audio: format == "audio")
    }
}

/// The Progress page's stat block (`/readileaf/stats`): the counts, the level and the last month.
struct BMStats: Decodable, Hashable {
    var headline = BMHeadline()
    var xp = 0
    var level = 1
    var xpForNext = 0
    var xpProgress: Double = 0
    var recentActivity: [BMActivityDay] = []
    var currentlyReading: [BMOnTheGo] = []

    init() {}

    init(from decoder: Decoder) throws {
        headline = try BMHeadline(from: decoder)
        let c = try decoder.container(keyedBy: BMKey.self)
        xp = c.int("xp") ?? 0
        level = max(1, c.int("level") ?? 1)
        xpForNext = c.int("xpForNext") ?? 0
        xpProgress = min(1, max(0, c.double("xpProgress") ?? 0))
        recentActivity = c.list("recentActivity")
        currentlyReading = c.list("currentlyReading")
    }

    /// The last `days` days, oldest first, today last — a day with nothing logged is a zero, not a gap.
    func days(_ days: Int, endingOn today: Date, calendar: Calendar = .current) -> [BMActivityDay] {
        let byDate = Dictionary(recentActivity.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        let format = DateFormatter()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return (0..<max(0, days)).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let key = format.string(from: day)
            return byDate[key] ?? BMActivityDay(date: key, pages: 0, sessions: 0)
        }
    }
}

// MARK: - A book's page

/// The catalogue's facts about a book (`/readileaf/book`'s `catalogue`).
struct BMCatalogue: Decodable, Hashable {
    var id: String
    var title: String
    var author: String?
    var coverUrl: String?
    var description: String?
    var totalPages: Int?
    var publishedYear: Int?
    var openLibraryId: String?
    var isbn: String?
    var genres: [String]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        id = c.string("id") ?? ""
        title = c.string("title") ?? "Untitled"
        author = c.string("author")
        coverUrl = c.string("cover_url")
        description = c.string("description")
        totalPages = c.int("total_pages")
        publishedYear = c.int("published_year")
        openLibraryId = c.string("open_library_id")
        isbn = c.string("isbn")
        genres = c.words("genres")
    }
}

/// Where the other reader has the same book.
struct BMTheirs: Decodable, Hashable {
    var name: String
    var status: String
    var rating: Int?
    var percent: Double?
    var finishDate: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        name = c.string("name") ?? "The other reader"
        status = c.string("status") ?? "want_to_read"
        rating = c.int("rating")
        percent = c.double("percent")
        finishDate = c.string("finish_date")
    }
}

/// A sitting logged against the book.
struct BMSitting: Decodable, Hashable, Identifiable {
    var id: String
    var date: String
    var pagesStart: Int?
    var pagesEnd: Int?
    var minutes: Int?
    var listenedStart: Double?
    var listenedEnd: Double?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        id = c.string("id") ?? UUID().uuidString
        date = c.string("session_date") ?? ""
        pagesStart = c.int("pages_start")
        pagesEnd = c.int("pages_end")
        minutes = c.int("duration_minutes")
        listenedStart = c.double("listened_start")
        listenedEnd = c.double("listened_end")
    }

    /// "pp. 12–48 · 35 min", "35 min", "Logged".
    var summary: String {
        var parts: [String] = []
        if let a = pagesStart, let b = pagesEnd, b > a { parts.append("pp. \(a)–\(b)") }
        if let minutes, minutes > 0 { parts.append("\(minutes) min") }
        return parts.isEmpty ? "Logged" : parts.joined(separator: " · ")
    }
}

/// A quote or note kept from a book.
struct BMKept: Decodable, Hashable, Identifiable {
    var id: String
    var content: String
    var type: String?
    var page: Int?
    var createdAt: String?
    var userBookId: String?
    var title: String?
    var author: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        id = c.string("id") ?? UUID().uuidString
        content = c.string("content") ?? ""
        type = c.string("type")
        page = c.int("page_number") ?? c.int("pageNumber")
        createdAt = c.string("created_at")
        userBookId = c.string("userBookId")
        title = c.string("title")
        author = c.string("author")
    }

    var isNote: Bool { type == "note" }
}

/// One book the way BookMaster's book page knows it (`/readileaf/book`): the catalogue, the reader's own row with
/// its sittings and quotes, the other reader's copy, and the shared thread.
struct BMBookPage: Decodable, Hashable {
    var catalogue: BMCatalogue?
    var book: BMShelfRow?
    var theirs: BMTheirs?
    var sittings: [BMSitting] = []
    var kept: [BMKept] = []
    var comments: [BMComment] = []
    var you: String?
    var atPercent: Double?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        catalogue = c.one("catalogue")
        book = c.one("book")
        theirs = c.one("theirs")
        sittings = c.list("sessions")
        kept = c.list("quotes")
        comments = c.list("comments")
        you = c.string("you")
        atPercent = c.double("at_percent")
    }

    var title: String { book?.title ?? catalogue?.title ?? "Untitled" }
    var author: String? { book?.author ?? catalogue?.author }
}

/// Which book a page is for: the reader's shelf row, or a catalogue entry (a book on the other reader's shelf, a
/// series member not on this one).
enum BMBookKey: Hashable {
    case pin(String)
    case book(String)

    var query: (String, String) {
        switch self {
        case let .pin(pin): return ("ub", pin)
        case let .book(id): return ("book", id)
        }
    }
}

// MARK: - The other reader

/// A book on the other reader's shelf (`/readileaf/partner-shelf`): what they read and how they rated it.
struct BMTheirBook: Decodable, Hashable, Identifiable {
    var id: String
    var bookId: String
    var title: String
    var author: String?
    var coverUrl: String?
    var status: String
    var rating: Int?
    var percent: Double?
    var finishDate: String?
    var isbn: String?
    var openLibraryId: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        id = c.string("id") ?? UUID().uuidString
        bookId = c.string("book_id") ?? id
        title = c.string("title") ?? "Untitled"
        author = c.string("author")
        coverUrl = c.string("cover_url")
        status = c.string("status") ?? "want_to_read"
        rating = c.int("rating")
        percent = c.double("percent")
        finishDate = c.string("finish_date")
        isbn = c.string("isbn")
        openLibraryId = c.string("open_library_id")
    }

    var coverURLs: [URL] {
        (coverUrl.flatMap { URL(string: $0) }.map { [$0] } ?? [])
            + CoverLinks.isbn(isbn) + CoverLinks.openLibraryWork(openLibraryId)
    }
}

/// The other reader's shelf and their year.
struct BMTheirShelf: Decodable, Hashable {
    var name: String?
    var level: Int?
    var year: Int?
    var booksThisYear = 0
    var pagesThisYear = 0
    var stats = BMHeadline()
    var books: [BMTheirBook] = []

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        if let partner = try? c.nestedContainer(keyedBy: BMKey.self, forKey: BMKey("partner")) {
            name = partner.string("name")
            level = partner.int("level")
        }
        year = c.int("year")
        booksThisYear = c.int("booksThisYear") ?? 0
        pagesThisYear = c.int("pagesThisYear") ?? 0
        stats = c.one("stats") ?? BMHeadline()
        books = c.list("books")
    }

    var hasPartner: Bool { name != nil }
}

// MARK: - Year, series, picks

/// The year in books (`/readileaf/wrapped`).
struct BMWrapped: Decodable, Hashable {
    struct Mark: Hashable {
        var title: String
        var detail: String?
    }

    struct Month: Hashable, Identifiable {
        var month: Int
        var sessions: Int
        var pages: Int
        var id: Int { month }
    }

    var year: Int
    var booksRead = 0
    var pagesRead = 0
    var sessions = 0
    var topGenre: String?
    var bestDay: String?
    var longestBook: Mark?
    var fastestBook: Mark?
    var longestSitting: Mark?
    var firstStarted: Mark?
    var lastFinished: Mark?
    var months: [Month] = []

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        year = c.int("year") ?? Calendar.current.component(.year, from: Date())
        booksRead = c.int("booksRead") ?? 0
        pagesRead = c.int("pagesRead") ?? 0
        sessions = c.int("sessionsCount") ?? 0
        topGenre = c.string("topGenre")
        bestDay = c.string("bestDay")
        func mark(_ key: String, _ detail: (KeyedDecodingContainer<BMKey>) -> String?) -> Mark? {
            guard let inner = try? c.nestedContainer(keyedBy: BMKey.self, forKey: BMKey(key)),
                  let title = inner.string("title") else { return nil }
            return Mark(title: title, detail: detail(inner))
        }
        longestBook = mark("longestBook") { $0.int("total_pages").map { "\(BMNumber.grouped($0)) pages" } }
        fastestBook = mark("fastestBook") { inner in
            inner.double("days").map { d in
                let days = Int(d.rounded())
                return days <= 0 ? "in a day" : (days == 1 ? "in 1 day" : "in \(days) days")
            }
        }
        longestSitting = mark("longestSession") { $0.int("duration_minutes").map { "\($0) minutes" } }
        firstStarted = mark("firstBook") { $0.string("start_date") }
        lastFinished = mark("lastBook") { $0.string("finish_date") }
        months = ((try? c.decodeIfPresent([BMLossy<WrappedMonth>].self, forKey: BMKey("monthlyActivity"))) ?? nil)?
            .compactMap(\.value).map { Month(month: $0.month, sessions: $0.sessions, pages: $0.pages) } ?? []
    }

    /// Every month of the year, January first, with nothing logged as zero.
    var allMonths: [Month] {
        (1...12).map { m in months.first { $0.month == m } ?? Month(month: m, sessions: 0, pages: 0) }
    }

    private struct WrappedMonth: Decodable {
        var month: Int
        var sessions: Int
        var pages: Int

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: BMKey.self)
            guard let month = c.int("month"), (1...12).contains(month) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "no month"))
            }
            self.month = month
            sessions = c.int("sessions") ?? 0
            pages = max(0, c.int("pages") ?? 0)
        }
    }
}

/// A series either reader is part-way through (`/readileaf/series`).
struct BMSeries: Decodable, Hashable, Identifiable {
    var id: String
    var name: String
    var author: String?
    var totalBooks: Int?
    var inSeries: Int
    var read: Int
    var owned: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        guard let id = c.string("id") else {
            throw DecodingError.keyNotFound(BMKey("id"), .init(codingPath: c.codingPath, debugDescription: "no id"))
        }
        self.id = id
        name = c.string("name") ?? "Series"
        author = c.string("author")
        totalBooks = c.int("total_books")
        inSeries = c.int("total_in_series") ?? 0
        read = c.int("books_read") ?? 0
        owned = c.int("books_owned") ?? 0
    }

    /// How many the series runs to: what it was said to have, else the books filed under it.
    var length: Int { max(totalBooks ?? 0, inSeries) }

    /// "2 of 5 read".
    var progressLabel: String { "\(read) of \(max(length, read)) read" }
}

/// A series' books, in order, with the reader's mark on each (`/readileaf/series-detail`).
struct BMSeriesDetail: Decodable, Hashable {
    struct Entry: Decodable, Hashable, Identifiable {
        var bookId: String
        var title: String
        var author: String?
        var coverUrl: String?
        var position: Int?
        var status: String?
        var userBookId: String?
        var rating: Int?
        var isbn: String?
        var openLibraryId: String?
        var id: String { bookId }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: BMKey.self)
            bookId = c.string("id") ?? UUID().uuidString
            title = c.string("title") ?? "Untitled"
            author = c.string("author")
            coverUrl = c.string("cover_url")
            position = c.int("position")
            status = c.string("status")
            userBookId = c.string("user_book_id")
            rating = c.int("rating")
            isbn = c.string("isbn")
            openLibraryId = c.string("open_library_id")
        }

        var coverURLs: [URL] {
            (coverUrl.flatMap { URL(string: $0) }.map { [$0] } ?? [])
                + CoverLinks.isbn(isbn) + CoverLinks.openLibraryWork(openLibraryId)
        }

        var key: BMBookKey { userBookId.map(BMBookKey.pin) ?? .book(bookId) }
    }

    var series: BMSeries
    var books: [Entry]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        guard let series: BMSeries = c.one("series") else {
            throw DecodingError.keyNotFound(BMKey("series"), .init(codingPath: c.codingPath, debugDescription: "no series"))
        }
        self.series = series
        books = c.list("books")
    }

    /// The first in order the reader has not finished — "next up" in the series.
    var next: Entry? { books.first { $0.status != "read" } }

    /// How many of its books are read, counted here: this answer's series is the bare table row, with none of the series
    /// list's tallies, so its own `read` is always 0 ("0 of 4 read" over a series half finished).
    var read: Int { books.filter { $0.status == "read" }.count }
    /// What it runs to: what it was said to have, else the books filed under it.
    var length: Int { max(series.length, books.count) }
    var progressLabel: String { "\(read) of \(max(length, read)) read" }
    var fraction: Double { length > 0 ? min(1, Double(read) / Double(length)) : 0 }
}

/// What to read next, from the shelves (`/readileaf/recommendations`): authors and subjects to search, and the other
/// reader's liked finishes not on this shelf.
struct BMPicks: Decodable, Hashable {
    struct Pick: Decodable, Hashable, Identifiable {
        var title: String
        var author: String?
        var coverUrl: String?
        var totalPages: Int?
        var publishedYear: Int?
        var isbn: String?
        var openLibraryId: String?
        var rating: Int?
        var id: String { "\(title)|\(author ?? "")" }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: BMKey.self)
            title = c.string("title") ?? "Untitled"
            author = c.string("author")
            coverUrl = c.string("cover_url")
            totalPages = c.int("total_pages")
            publishedYear = c.int("published_year")
            isbn = c.string("isbn")
            openLibraryId = c.string("open_library_id").flatMap { $0.isEmpty ? nil : $0 }
            rating = c.int("rating")
        }

        var coverURLs: [URL] {
            (coverUrl.flatMap { URL(string: $0) }.map { [$0] } ?? [])
                + CoverLinks.isbn(isbn) + CoverLinks.openLibraryWork(openLibraryId)
        }
    }

    var authors: [String] = []
    var subjects: [String] = []
    var partnerName: String?
    var partnerPicks: [Pick] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BMKey.self)
        authors = c.list("authors")
        subjects = c.list("subjects")
        if let partner = try? c.nestedContainer(keyedBy: BMKey.self, forKey: BMKey("partner")) {
            partnerName = partner.string("name")
        }
        partnerPicks = c.list("partnerPicks")
    }
}

// MARK: - The shelf, filtered

/// The native shelf's filters and order, worked out away from the view.
enum BMShelfView {
    enum Filter: String, CaseIterable, Identifiable {
        case all, upNext, reading, wantToRead, read, abandoned
        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "All"
            case .upNext: return "Up next"
            case .reading: return "Reading"
            case .wantToRead: return "Want to read"
            case .read: return "Read"
            case .abandoned: return "Set aside"
            }
        }

        func admits(_ row: BMShelfRow) -> Bool {
            switch self {
            case .all: return true
            case .upNext: return row.upNext != nil
            case .reading: return row.status == "reading"
            case .wantToRead: return row.status == "want_to_read"
            case .read: return row.status == "read"
            case .abandoned: return row.status == "abandoned" || row.status == "dnf"
            }
        }
    }

    enum Order: String, CaseIterable, Identifiable {
        case recent, title, author, rating
        var id: String { rawValue }

        var title: String {
            switch self {
            case .recent: return "Recently changed"
            case .title: return "Title"
            case .author: return "Author"
            case .rating: return "Rating"
            }
        }
    }

    /// The rows a filter and a search leave, in the order asked. The search is word by word, as BookMaster's: every
    /// word typed must be in the title or the author.
    static func rows(_ rows: [BMShelfRow], filter: Filter, query: String, order: Order) -> [BMShelfRow] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let kept = rows.filter { row in
            guard filter.admits(row) else { return false }
            guard !words.isEmpty else { return true }
            let hay = "\(row.title) \(row.author ?? "")".lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        switch order {
        case .recent:
            if filter == .upNext { return kept.sorted { ($0.upNext ?? 0) < ($1.upNext ?? 0) } }
            // BookMaster's own timestamps sort as text ("2026-12-01 09:30:00"); a row without one goes last
            return kept.enumerated().sorted { a, b in
                let x = a.element.updatedAt ?? "", y = b.element.updatedAt ?? ""
                return x != y ? x > y : a.offset < b.offset
            }.map(\.element)
        case .title:
            return kept.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .author:
            return kept.sorted {
                let a = surname($0.author), b = surname($1.author)
                return a != b ? a < b : $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .rating:
            return kept.sorted { ($0.rating ?? 0) > ($1.rating ?? 0) }
        }
    }

    /// How many rows each filter holds, for the chips.
    static func counts(_ rows: [BMShelfRow]) -> [Filter: Int] {
        var out: [Filter: Int] = [:]
        for filter in Filter.allCases { out[filter] = rows.filter(filter.admits).count }
        return out
    }

    private static func surname(_ author: String?) -> String {
        let name = sendableAuthor(author ?? "").lowercased()
        return name.split(separator: " ").last.map(String.init) ?? ""
    }

    /// The library book behind each shelf row: a row's book is pinned to it, or is the book whose title and author
    /// agree with it. Worked out once per change of shelf or library, not on every redraw.
    static func books(for rows: [BMShelfRow], in books: [Book]) -> [String: Book] {
        var pinned: [String: Book] = [:]
        var loose: [Book] = []
        for book in books {
            if let pin = book.bookmasterId { pinned[pin] = book } else { loose.append(book) }
        }
        var out: [String: Book] = [:]
        var taken = Set<UUID>()
        for row in rows {
            if let book = pinned[row.userBookId] {
                out[row.userBookId] = book
                taken.insert(book.id)
            }
        }
        guard !loose.isEmpty else { return out }
        for row in rows where out[row.userBookId] == nil {
            if let book = loose.first(where: { !taken.contains($0.id) && BMShelf.match($0, in: [row]) != nil }) {
                out[row.userBookId] = book
                taken.insert(book.id)
            }
        }
        return out
    }
}

/// Today's page: what is being read, most recently moved first.
enum BMToday {
    static func onTheGo(_ rows: [BMShelfRow]) -> [BMShelfRow] {
        rows.filter { $0.status == "reading" }
            .enumerated()
            .sorted { a, b in
                let x = a.element.updatedAt ?? "", y = b.element.updatedAt ?? ""
                return x != y ? x > y : a.offset < b.offset
            }
            .map(\.element)
    }

    static func upNext(_ rows: [BMShelfRow]) -> [BMShelfRow] {
        rows.filter { $0.upNext != nil }.sorted { ($0.upNext ?? 0) < ($1.upNext ?? 0) }
    }

    /// "Good morning", "Good afternoon", "Good evening".
    static func greeting(hour: Int) -> String {
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }
}

/// Up next, moved: the whole queue in its new order is what the bridge takes (`/readileaf/up-next`).
enum BMUpNext {
    static let most = 20

    static func moved(_ ids: [String], from source: Int, to destination: Int) -> [String] {
        guard ids.indices.contains(source), destination >= 0, destination <= ids.count else { return ids }
        var out = ids
        let id = out.remove(at: source)
        out.insert(id, at: min(destination > source ? destination - 1 : destination, out.count))
        return out
    }

    static func adding(_ id: String, to ids: [String]) -> [String] {
        ids.contains(id) ? ids : Array((ids + [id]).prefix(most))
    }
}

/// Numbers as the pages print them.
enum BMNumber {
    // made once: a formatter is slow to make, and the BookMaster pages print dozens of numbers and dates each time they
    // draw (formatting with one is safe from any thread)
    private static let decimal: NumberFormatter = {
        let format = NumberFormatter()
        format.numberStyle = .decimal
        format.locale = Locale(identifier: "en_US")
        return format
    }()
    private static let parseDay: DateFormatter = {
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.timeZone = TimeZone(identifier: "UTC")
        parse.dateFormat = "yyyy-MM-dd"
        return parse
    }()
    private static let showDay: DateFormatter = {
        let show = DateFormatter()
        show.locale = Locale(identifier: "en_GB")
        show.timeZone = TimeZone(identifier: "UTC")
        show.dateFormat = "d MMM yyyy"
        return show
    }()

    static func grouped(_ n: Int) -> String {
        decimal.string(from: NSNumber(value: n)) ?? String(n)
    }

    /// A month by its number: 3 is "March"; one out of range is its number.
    static func month(_ month: Int) -> String {
        guard (1...12).contains(month) else { return String(month) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        return calendar.standaloneMonthSymbols[month - 1]
    }

    /// A BookMaster date ("2026-03-14" or "2026-03-14 09:30:00") as "14 Mar 2026"; anything else as it came.
    static func day(_ text: String?) -> String? {
        guard let text, text.count >= 10 else { return text }
        guard let date = parseDay.date(from: String(text.prefix(10))) else { return text }
        return showDay.string(from: date)
    }
}
