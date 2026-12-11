import Foundation

/// The suite's three web apps, opened inside Pageturner — BookMaster's pages as its tabs (`BMWebTab`), Kindred
/// and Quest Log in the browser — and the rules for where they may go. Pure — no WebKit — so the rules can be
/// checked off-device.
///
/// All three are served from BookMaster's address (BookMaster at the root, Kindred under
/// `/kindred/`, Quest Log under `/quest-log/`), so one browser and one sign-in cover the set, and a
/// link from one to another stays inside it. Anything else is not ours to show: it opens in Safari.
enum BMWebApp: String, CaseIterable, Identifiable {
    case bookmaster
    case kindred
    case questLog = "quest-log"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .bookmaster: return "BookMaster"
        case .kindred: return "Kindred"
        case .questLog: return "Quest Log"
        }
    }

    /// An SF Symbol for it.
    var symbol: String {
        switch self {
        case .bookmaster: return "books.vertical"
        case .kindred: return "heart"
        case .questLog: return "target"
        }
    }

    /// What a notice's path is relative to. Kindred's notices say `/today`, which is `/kindred/today` on the shared
    /// host; Quest Log's already say `/quest-log` (BookMaster's `useAppOrigins` joins them the same way:
    /// Kindred's origin includes its folder, Quest Log's is the bare host).
    var noticePrefix: String {
        switch self {
        case .kindred: return "/kindred"
        case .bookmaster, .questLog: return ""
        }
    }

    /// Where its own pages live on the shared host.
    var prefix: String {
        switch self {
        case .bookmaster: return ""
        case .kindred: return "/kindred"
        case .questLog: return "/quest-log"
        }
    }

    /// Where opening it begins — each app's front door.
    var start: URL {
        switch self {
        case .bookmaster: return Self.url("/dashboard")
        case .kindred: return Self.url("/kindred/today")
        case .questLog: return Self.url("/quest-log/")
        }
    }

    private static func url(_ path: String) -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = BMLinkURL.bookMasterHost
        parts.path = path
        return parts.url!
    }

    /// Which app a page belongs to, by where it sits on the shared host.
    static func app(for url: URL) -> BMWebApp {
        let path = url.path.lowercased()
        for app in [BMWebApp.kindred, .questLog] {
            if path == app.prefix || path.hasPrefix(app.prefix + "/") { return app }
        }
        return .bookmaster
    }

    /// An app's own path — as the suite's notices give it — on the shared host. Nil for anything
    /// that is not a plain path inside the app (`//elsewhere`, a full address, odd characters).
    static func url(app: BMWebApp, path: String) -> URL? {
        guard path.hasPrefix("/"), !path.hasPrefix("//"),
              !path.contains("\\"), !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f })
        else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = BMLinkURL.bookMasterHost
        var rest = path
        if let q = rest.firstIndex(of: "?") {
            parts.percentEncodedQuery = String(rest[rest.index(after: q)...])
            rest = String(rest[..<q])
        }
        parts.percentEncodedPath = app.noticePrefix + rest
        guard let url = parts.url, url.host?.lowercased() == BMLinkURL.bookMasterHost else { return nil }
        return url
    }

    /// Where a notice from the feed opens: its app, its path. Nil for Pageturner's own (it is
    /// already here) and for a notice naming an app we do not know.
    static func destination(noticeApp: String, path: String?) -> (app: BMWebApp, url: URL)? {
        guard let path, let app = BMWebApp(rawValue: noticeApp), let url = url(app: app, path: path) else { return nil }
        // the page decides which app it belongs to, whatever the notice claimed
        return (BMWebApp.app(for: url), url)
    }

    /// A BookMaster page that only hands the reader on to another app — "Linking Kindred…" — and has
    /// nothing to come back to once it has.
    static func isHandoff(_ url: URL?) -> Bool {
        guard let url, url.host?.lowercased() == BMLinkURL.bookMasterHost else { return false }
        return url.path.hasPrefix("/link/")
    }
}

/// BookMaster's own pages as Pageturner's tabs, and its chat: the very pages the web shows, drawn alone
/// (`?in=pageturner` — BookMaster leaves out its own bars, bell, banners and chat button, which Pageturner
/// draws around them). Each is a web view of its own (`BMWebPages.tab`), so a tab is where it was left.
enum BMWebTab: String, CaseIterable, Identifiable {
    case shelf, together, stats, chat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelf: return "Shelf"
        case .together: return "Together"
        case .stats: return "Stats"
        case .chat: return "Chat"
        }
    }

    /// The page on BookMaster: its library, Together, its progress, and the chat with nothing around it.
    var path: String {
        switch self {
        case .shelf: return "/library"
        case .together: return "/together"
        case .stats: return "/progress"
        case .chat: return "/embed/chat"
        }
    }

    /// Where the tab opens.
    var url: URL {
        // the chat page is drawn alone already, and its own close button is asked to leave for the address the app
        // catches (`BMWebPolicy.isChatClose`); the others are asked to be drawn alone
        if self == .chat { return BMWebPlace.address(path, query: [URLQueryItem(name: "close", value: "pageturner")]) }
        return BMWebPlace.address(path, alone: true)
    }
}

/// BookMaster's other pages, reached from the tabs' menu: the web draws its own navigation, which is left out inside
/// Pageturner, so each is a way to send the tab's page there (it stays that tab, with a way back).
enum BMWebPlace: String, CaseIterable, Identifiable {
    case today, find, series, wrapped, profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .find: return "Find a Book"
        case .series: return "Series"
        case .wrapped: return "Wrapped"
        case .profile: return "Profile"
        }
    }

    var path: String {
        switch self {
        case .today: return "/dashboard"
        case .find: return "/search"
        case .series: return "/series"
        case .wrapped: return "/wrapped"
        case .profile: return "/profile"
        }
    }

    var url: URL { Self.address(path, alone: true) }

    /// A page on BookMaster's host, asked to be drawn alone (`?in=pageturner`) when it is not already.
    static func address(_ path: String, alone: Bool) -> URL {
        address(path, query: alone ? [URLQueryItem(name: "in", value: "pageturner")] : [])
    }

    /// A page on BookMaster's host, with what it is asked.
    static func address(_ path: String, query: [URLQueryItem]) -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = BMLinkURL.bookMasterHost
        parts.path = path
        if !query.isEmpty { parts.queryItems = query }
        return parts.url!
    }
}

/// The BookMaster tab's pages, each once, in the order its one menu lists them (the title at the top of the tab):
/// Shelf, Together and Stats have web views of their own (`BMWebTab`); the rest open in the page on screen. There
/// used to be a switch for three of them, a "BookMaster pages" menu that listed the one on screen again, and
/// BookMaster in the "Open an app" menu as well — three ways to the same pages.
enum BMWebNav: Hashable, Identifiable {
    case tab(BMWebTab)
    case place(BMWebPlace)

    static let all: [BMWebNav] = [
        .place(.today), .tab(.shelf), .tab(.together), .tab(.stats),
        .place(.find), .place(.series), .place(.wrapped), .place(.profile),
    ]

    var id: String { path }

    var title: String {
        switch self {
        case let .tab(tab): return tab.title
        case let .place(place): return place.title
        }
    }

    var path: String {
        switch self {
        case let .tab(tab): return tab.path
        case let .place(place): return place.path
        }
    }

    /// The page a path is on: the one whose path it is or lies under ("/library/42" is the Shelf). Nil for a page
    /// the menu does not list.
    static func at(path: String) -> BMWebNav? {
        let trimmed = trimmed(path)
        return all.first { trimmed == $0.path || trimmed.hasPrefix($0.path + "/") }
    }

    /// A path without the trailing slash: "/library/" is "/library", and "/" stays itself.
    static func trimmed(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    /// The tab's web view a BookMaster address belongs in: its own page's, else the one given.
    static func tab(for url: URL, otherwise current: BMWebTab) -> BMWebTab {
        if case let .tab(tab)? = at(path: url.path) { return tab }
        return current
    }

    /// `url` asked to be drawn alone, as the tab shows BookMaster (`?in=pageturner`), keeping what else it asks.
    static func embedded(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = parts.queryItems ?? []
        guard !items.contains(where: { $0.name == "in" }) else { return url }
        items.append(URLQueryItem(name: "in", value: "pageturner"))
        parts.queryItems = items
        return parts.url ?? url
    }
}

/// What the browser does with an address it is asked to go to.
enum BMWebPolicy {
    enum Decision: Equatable {
        /// Show it here.
        case allow
        /// Hand it to iOS: Safari, Mail, the phone.
        case external
        /// Do nothing.
        case block
    }

    /// `mainFrame` is false for a frame inside a page, which is let through: it is the page's own
    /// content, not somewhere the reader was taken.
    static func decide(_ url: URL, mainFrame: Bool) -> Decision {
        switch url.scheme?.lowercased() {
        case "https":
            if url.host?.lowercased() == BMLinkURL.bookMasterHost { return .allow }
            return mainFrame ? .external : .allow
        case "http":
            // never shown here, even for our own host — iOS would refuse the load anyway
            return mainFrame ? .external : .block
        case "about":
            return .allow
        case "blob":
            return .allow
        case "data":
            // a page can build one, and a reader cannot tell what it is: fine inside a page, not as the page
            return mainFrame ? .block : .allow
        case "mailto", "tel", "sms", "facetime":
            return .external
        default:
            // includes javascript:, file: and pageturner:// — a page may not steer the app
            return .block
        }
    }

    /// The name the pages post to the app under: `window.webkit.messageHandlers.pageturner`.
    static let messageHandler = "pageturner"

    /// A page's post says it draws its own header with a close button (BookMaster's chat: `{type: "chat-header"}`).
    static func announcesOwnClose(_ body: Any) -> Bool {
        (body as? [String: Any])?["type"] as? String == "chat-header"
    }

    /// The chat page itself, on BookMaster's host: while it is on screen, and has said so, its own header is the only one.
    static func isChat(_ url: URL) -> Bool {
        onBookMaster(url) && trimmed(url.path) == "/embed/chat"
    }

    /// Where the chat's close button goes, inside Pageturner (BookMaster's `CLOSE_PATH`): caught, never loaded —
    /// the chat screen closes instead.
    static func isChatClose(_ url: URL) -> Bool {
        onBookMaster(url) && trimmed(url.path) == "/embed/chat/close"
    }

    private static func onBookMaster(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == BMLinkURL.bookMasterHost
    }

    private static func trimmed(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    /// A name safe to save a download under: the file's own name, no folders, no oddities.
    static func safeFileName(_ suggested: String) -> String {
        let last = suggested.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let cleaned = String(last.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7f && $0 != ":" })
            .trimmingCharacters(in: .whitespaces)
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if trimmed.isEmpty { return "download" }
        guard trimmed.count > 100 else { return trimmed }
        // too long: shorten the name, never the extension
        let ext = NSString(string: trimmed).pathExtension
        guard !ext.isEmpty, ext.count <= 10 else { return String(trimmed.prefix(100)) }
        let stem = String(NSString(string: trimmed).deletingPathExtension.prefix(100 - ext.count - 1))
        return "\(stem).\(ext)"
    }

    /// What a page that asks for a new window (`window.open`, `target=_blank`) gets. Only a secure address
    /// is ever acted on: `about:blank` and `blob:` windows are how a page builds its own document, and
    /// loading them over the page the reader is on would blank it. Refused, the page sees `window.open`
    /// fail and falls back to a plain link.
    static func newWindow(_ url: URL) -> Decision {
        guard url.scheme?.lowercased() == "https" else { return .block }
        return decide(url, mainFrame: true)
    }

    /// An address worth offering to open in Safari: the page itself, never plumbing.
    static func shareable(_ url: URL?) -> URL? {
        guard let url, url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}
