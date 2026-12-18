import Foundation
import ReadiumNavigator

/// Reading appearance and read-aloud preferences, shared by every book.
struct ReaderSettings: Codable, Equatable {
    /// A page palette: one of the five built in — the raw values of the first three are what earlier builds saved — or
    /// one the reader made, saved by its name after "theme:", so an older build's choice reads back as the same palette.
    struct ThemeChoice: RawRepresentable, Codable, Hashable, Identifiable {
        let rawValue: String

        init(rawValue: String) { self.rawValue = rawValue }

        static let paper = ThemeChoice(rawValue: "paper")
        static let sepia = ThemeChoice(rawValue: "sepia")
        static let gray = ThemeChoice(rawValue: "gray")
        static let night = ThemeChoice(rawValue: "night")
        static let black = ThemeChoice(rawValue: "black")

        /// The palettes built in, in the order the Reading sheet lists them.
        static let allCases: [ThemeChoice] = [.paper, .sepia, .gray, .night, .black]

        /// One of the reader's own, by the name they gave it.
        static func custom(_ name: String) -> ThemeChoice { ThemeChoice(rawValue: "theme:" + name) }

        /// The name of a palette of the reader's own, nil for one built in.
        var customName: String? {
            rawValue.hasPrefix("theme:") ? String(rawValue.dropFirst("theme:".count)) : nil
        }

        var id: String { rawValue }

        var label: String { customName ?? rawValue.capitalized }

        /// The palette itself. A palette of the reader's own that has gone falls back to Paper's.
        var palette: PagePalette {
            if let name = customName, let palette = PageThemes.theme(named: name) { return palette }
            switch rawValue {
            case "sepia": return PagePalette(name: "Sepia", page: 0xF4ECD9, ink: 0x3A2F1D)
            case "gray": return PagePalette(name: "Gray", page: 0x4B4B4E, ink: 0xECEBE7)
            case "night": return PagePalette(name: "Night", page: 0x131311, ink: 0xE8E4DA)
            case "black": return PagePalette(name: "Black", page: 0x000000, ink: 0xCFCBC2)
            default: return PagePalette(name: "Paper", page: 0xFBF8F2, ink: 0x1D1A14)
            }
        }

        /// Page and text colour as 0xRRGGBB.
        var background: Int { palette.page }
        var text: Int { palette.ink }

        /// Whether the page is dark — the reader's own chrome follows it. A palette of the reader's own is read from how
        /// light its page colour is, so a slate page gets dark chrome and a cream one light.
        var isDark: Bool {
            let colour = background
            let r = Double((colour >> 16) & 0xFF), g = Double((colour >> 8) & 0xFF), b = Double(colour & 0xFF)
            return 0.299 * r + 0.587 * g + 0.114 * b < 128
        }

        var readium: Theme {
            background == 0xF4ECD9 ? .sepia : isDark ? .dark : .light
        }

        init(from decoder: Decoder) throws {
            self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    /// The face a book is set in: one of the built-in ones, or one the reader added from Files — saved by the
    /// family the file declares, after "custom:", so an older build's choice reads back as the same face.
    struct FontChoice: RawRepresentable, Codable, Hashable, Identifiable {
        let rawValue: String

        init(rawValue: String) { self.rawValue = rawValue }

        static let book = FontChoice(rawValue: "book")
        static let iowan = FontChoice(rawValue: "iowan")
        static let georgia = FontChoice(rawValue: "georgia")
        static let charter = FontChoice(rawValue: "charter")
        static let palatino = FontChoice(rawValue: "palatino")
        static let sans = FontChoice(rawValue: "sans")
        static let dyslexic = FontChoice(rawValue: "dyslexic")

        /// The faces built in, in the order the Reading sheet lists them.
        static let allCases: [FontChoice] = [.book, .iowan, .georgia, .charter, .palatino, .sans, .dyslexic]

        /// One of the reader's own, as its file declares the family.
        static func custom(_ family: String) -> FontChoice { FontChoice(rawValue: "custom:" + family) }

        /// The family a choice of the reader's own names, nil for a built-in face.
        var customFamily: String? {
            rawValue.hasPrefix("custom:") ? String(rawValue.dropFirst("custom:".count)) : nil
        }

        var id: String { rawValue }

        var label: String {
            if let custom = customFamily { return custom }
            switch rawValue {
            case "iowan": return "Iowan"
            case "georgia": return "Georgia"
            case "charter": return "Charter"
            case "palatino": return "Palatino"
            case "sans": return "Sans"
            case "dyslexic": return "OpenDyslexic"
            default: return "Book"
            }
        }

        /// nil → the publisher's typeface
        var family: FontFamily? {
            if let custom = customFamily { return FontFamily(rawValue: custom) }
            switch rawValue {
            case "iowan": return .iowanOldStyle
            case "georgia": return .georgia
            case "charter": return FontFamily(rawValue: "Charter")
            case "palatino": return FontFamily(rawValue: "Palatino")
            case "sans": return .sansSerif
            case "dyslexic": return .openDyslexic
            default: return nil
            }
        }

        init(from decoder: Decoder) throws {
            self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    /// The width of the tap-to-turn edges.
    enum TapZone: String, Codable, CaseIterable, Identifiable {
        case narrow, normal, wide
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        /// Share of the page width, per side.
        var percent: Double {
            switch self {
            case .narrow: return 0.18
            case .normal: return 0.3
            case .wide: return 0.4
            }
        }
        var minimumEdge: Double { self == .narrow ? 48 : 80 }
    }

    enum Spacing: String, Codable, CaseIterable, Identifiable {
        case book, tight, normal, loose
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var lineHeight: Double? {
            switch self {
            case .book: return nil
            case .tight: return 1.3
            case .normal: return 1.5
            case .loose: return 1.8
            }
        }
    }

    /// How a page is laid out on screens wide enough for two. Meaningless in scroll mode.
    enum Columns: String, Codable, CaseIterable, Identifiable {
        case auto, one, two
        var id: String { rawValue }
        var label: String {
            switch self {
            case .auto: return "Two pages when wide"
            case .one: return "One page"
            case .two: return "Two pages"
            }
        }
        var readium: ColumnCount {
            switch self {
            case .auto: return .auto
            case .one: return .one
            case .two: return .two
            }
        }
    }

    var theme: ThemeChoice = .night
    var font: FontChoice = .book
    var fontSize: Double = 1.0
    var spacing: Spacing = .book
    var justify: Bool = true
    var scroll: Bool = false
    /// One page or a two-page spread when the screen is wide enough.
    var columns: Columns = .auto
    /// How a tap on the page edge turns the page.
    var pageTurn: PageTurnStyle = .slide
    /// Keep the screen on while a book is open.
    var keepAwake = true
    var margins: Double = 1.0
    /// Finer type controls (0 = the book's own).
    var letterSpacing: Double = 0
    var wordSpacing: Double = 0
    var paragraphSpacing: Double = 0
    /// Night Light's dimmer and warmth: a black veil over the page, 0…`NightLight.maxDim`, and a warm tint of the
    /// theme's leaf green, 0…1, for evening reading. They show only while Night Light is on.
    var dim: Double = 0
    var warmth: Double = 0
    /// Night Light: the warm tint and the lowering over the page, on only when the reader turned the switch on
    /// (`NightLight`, the Reading sheet). Never turned on by itself, unless its schedule is on (`nightLightSchedule`);
    /// remembered with the rest (`save`).
    var nightLight = false
    /// Night Light's schedule: off, the two times the reader set (`nightLightFrom` to `nightLightTo`, minutes after
    /// midnight; 10 pm to 7 am to begin with), or following the sun — today's sunset to sunrise at the phone's own
    /// place (`SunWatch`), while the app is open, with the light given back outside the window. Following the sun
    /// keeps the times set on a day without a window, and a look saved with the old switch on decodes as Times.
    var nightLightSchedule: NightLight.Schedule = .off
    var nightLightFrom: Int = NightLight.scheduleFrom
    var nightLightTo: Int = NightLight.scheduleTo
    /// The day ("yyyy-MM-dd") the reader turned Night Light on or off by hand: the schedule stands aside for the
    /// rest of that day.
    var nightLightPausedDay: String?
    /// Switch to the Night theme after dark (about 7 pm to 6 am), whatever theme is chosen by day.
    var autoNight = false
    /// A reading ruler: the page dimmed except for a band the finger can move.
    var ruler = false
    var rulerY: Double = 0.45
    /// How wide the page edges are that turn the page when tapped.
    var tapZone: TapZone = .normal
    /// A small tap in the fingers when the page turns.
    var turnHaptic = false
    /// The rustle of a page when it turns.
    var turnSound = false
    /// The volume buttons turn the page while nothing is playing (`VolumeButtonPager`): down is the next page…
    var volumeTurns = false
    /// …or up is.
    var volumeSwapped = false
    /// The first part of each word in bold.
    var bionic = false

    /// Read-aloud speed multiplier (1 = the voice's normal pace).
    var speechRate: Double = 1.0
    var voiceIdentifier: String?
    /// What is lit while a book is read aloud.
    var highlights = ReadAloudHighlights()
    /// Dim the screen while a book is read aloud — a tap brings it back.
    var dimWhileNarrating = true

    init() {}

    /// Every key is optional: settings saved by an earlier build lack the newer ones, and a missing
    /// key must not lose the reader's theme and fonts. Add new settings here as well.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(ThemeChoice.self, forKey: .theme) ?? theme
        font = try c.decodeIfPresent(FontChoice.self, forKey: .font) ?? font
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? fontSize
        spacing = try c.decodeIfPresent(Spacing.self, forKey: .spacing) ?? spacing
        justify = try c.decodeIfPresent(Bool.self, forKey: .justify) ?? justify
        scroll = try c.decodeIfPresent(Bool.self, forKey: .scroll) ?? scroll
        columns = try c.decodeIfPresent(Columns.self, forKey: .columns) ?? columns
        pageTurn = try c.decodeIfPresent(PageTurnStyle.self, forKey: .pageTurn) ?? pageTurn
        keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? keepAwake
        margins = try c.decodeIfPresent(Double.self, forKey: .margins) ?? margins
        speechRate = try c.decodeIfPresent(Double.self, forKey: .speechRate) ?? speechRate
        voiceIdentifier = try c.decodeIfPresent(String.self, forKey: .voiceIdentifier)
        highlights = try c.decodeIfPresent(ReadAloudHighlights.self, forKey: .highlights) ?? highlights
        dimWhileNarrating = try c.decodeIfPresent(Bool.self, forKey: .dimWhileNarrating) ?? dimWhileNarrating
        letterSpacing = try c.decodeIfPresent(Double.self, forKey: .letterSpacing) ?? letterSpacing
        wordSpacing = try c.decodeIfPresent(Double.self, forKey: .wordSpacing) ?? wordSpacing
        paragraphSpacing = try c.decodeIfPresent(Double.self, forKey: .paragraphSpacing) ?? paragraphSpacing
        dim = try c.decodeIfPresent(Double.self, forKey: .dim) ?? dim
        warmth = try c.decodeIfPresent(Double.self, forKey: .warmth) ?? warmth
        // a look saved before the switch existed with a warmth or dimmer already set was lit: it keeps its light
        nightLight = try c.decodeIfPresent(Bool.self, forKey: .nightLight) ?? (warmth > 0 || dim > 0)
        // the schedule was a switch before following the sun existed: a look saved with it on keeps its times
        if let on = try? c.decodeIfPresent(Bool.self, forKey: .nightLightSchedule) {
            nightLightSchedule = on ? .times : .off
        } else {
            nightLightSchedule = try c.decodeIfPresent(NightLight.Schedule.self, forKey: .nightLightSchedule)
                ?? nightLightSchedule
        }
        let from = try c.decodeIfPresent(Int.self, forKey: .nightLightFrom) ?? nightLightFrom
        let to = try c.decodeIfPresent(Int.self, forKey: .nightLightTo) ?? nightLightTo
        nightLightFrom = min(max(from, 0), 1439)
        nightLightTo = min(max(to, 0), 1439)
        nightLightPausedDay = try c.decodeIfPresent(String.self, forKey: .nightLightPausedDay)
        autoNight = try c.decodeIfPresent(Bool.self, forKey: .autoNight) ?? autoNight
        ruler = try c.decodeIfPresent(Bool.self, forKey: .ruler) ?? ruler
        rulerY = try c.decodeIfPresent(Double.self, forKey: .rulerY) ?? rulerY
        tapZone = try c.decodeIfPresent(TapZone.self, forKey: .tapZone) ?? tapZone
        turnHaptic = try c.decodeIfPresent(Bool.self, forKey: .turnHaptic) ?? turnHaptic
        turnSound = try c.decodeIfPresent(Bool.self, forKey: .turnSound) ?? turnSound
        volumeTurns = try c.decodeIfPresent(Bool.self, forKey: .volumeTurns) ?? volumeTurns
        volumeSwapped = try c.decodeIfPresent(Bool.self, forKey: .volumeSwapped) ?? volumeSwapped
        bionic = try c.decodeIfPresent(Bool.self, forKey: .bionic) ?? bionic
    }

    var epubPreferences: EPUBPreferences {
        var p = EPUBPreferences()
        p.theme = theme.readium
        p.backgroundColor = Color(rawValue: theme.background)
        p.textColor = Color(rawValue: theme.text)
        p.fontSize = fontSize
        p.scroll = scroll
        p.columnCount = scroll ? nil : columns.readium
        p.pageMargins = margins
        p.fontFamily = font.family
        p.lineHeight = spacing.lineHeight
        // 0 leaves the book's own spacing alone
        if letterSpacing > 0 { p.letterSpacing = letterSpacing }
        if wordSpacing > 0 { p.wordSpacing = wordSpacing }
        if paragraphSpacing > 0 { p.paragraphSpacing = paragraphSpacing }
        p.textAlign = justify ? .justify : .start
        p.hyphens = justify
        // Readium only applies typography overrides with publisher styles off.
        p.publisherStyles = false
        return p
    }

    /// After dark the Night theme stands in for a light one, when the reader asked for that.
    func resolved(night: Bool) -> ReaderSettings {
        guard autoNight, night, !theme.isDark else { return self }
        var s = self
        s.theme = .night
        return s
    }

    /// Night Light's switch, turned by hand: turning it on starts the warmth and the dimmer at `NightLight`'s own when
    /// neither has been set yet, so the page warms and lowers at once; off leaves them as they are for next time. Turned
    /// by hand, a schedule stands aside for the rest of that day.
    mutating func setNightLight(_ on: Bool) {
        nightLight = on
        if nightLightSchedule != .off { nightLightPausedDay = NightLight.day(Date()) }
        guard on else { return }
        warmth = NightLight.startingWarmth(warmth)
        dim = NightLight.startingDim(dim)
    }

    /// The schedule's own turn: the switch moved by the clock, not by hand — the schedule stays on for the morrow.
    /// Turning it on starts the warmth and the dimmer when neither has been set yet, as the switch does.
    mutating func setScheduledNightLight(_ on: Bool) {
        nightLight = on
        guard on else { return }
        warmth = NightLight.startingWarmth(warmth)
        dim = NightLight.startingDim(dim)
    }

    /// Whether `date` is after dark for this purpose: 7 pm to 6 am.
    static func isNight(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 19 || hour < 6
    }

    /// What a PDF can take from the Reading sheet: the page colour and scrolling.
    var pdfPreferences: PDFPreferences {
        PDFPreferences(backgroundColor: Color(rawValue: theme.background), scroll: scroll)
    }

    // MARK: - Persistence

    /// Where the defaults are kept — Settings watches it, so a row can say what a page holds.
    static let key = "reader-settings"

    /// The speed the chosen voice can do: a bad value is no speed, and a device voice can't go as slow
    /// as a neural one (so a speed set for a neural voice is brought into range when the voice changes).
    var fittedSpeechRate: Double {
        let neural = voiceIdentifier.flatMap(NeuralVoice.key(fromID:)) != nil
        let range = SpeechRateMap.range(neural: neural)
        return speechRate.isFinite ? min(max(speechRate, range.lowerBound), range.upperBound) : 1
    }

    static func load() -> ReaderSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              var settings = try? JSONDecoder().decode(ReaderSettings.self, from: data)
        else { return ReaderSettings() }
        settings.speechRate = settings.fittedSpeechRate
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}


/// The books that keep a look of their own, by book id — the Reading sheet's "Use for this book". A book with an entry
/// opens in it and saves what is changed while it is open to it; a book without one follows the shared `ReaderSettings`.
enum BookLooks {
    private static let key = "reader-looks"

    /// The look this book keeps, nil when it follows the shared one (or keeps one this build can't read: a newer
    /// build's, with a setting this one doesn't know — left as it is in `stored`, not lost). Only its own entry is
    /// decoded, not every book's.
    static func look(for id: UUID) -> ReaderSettings? {
        stored(only: id.uuidString)[id.uuidString].flatMap { try? JSONDecoder().decode(ReaderSettings.self, from: $0) }
    }

    /// What the book is read with: its own look, or the shared one — what the reader opens it in, so what is said of
    /// it outside the reader (the read-aloud time left, the opening's page) is the same.
    static func settings(for id: UUID) -> ReaderSettings { look(for: id) ?? ReaderSettings.load() }

    /// Keep `look` with the book.
    static func set(_ look: ReaderSettings, for id: UUID) {
        guard let entry = try? JSONEncoder().encode(look) else { return }
        var entries = stored()
        entries[id.uuidString] = entry
        save(entries)
    }

    /// Forget the book's own look: it goes back to the shared one.
    static func clear(for id: UUID) {
        var entries = stored()
        guard entries.removeValue(forKey: id.uuidString) != nil else { return }
        save(entries)
    }

    /// Every look that reads in `family` goes back to the book's own face: the font is gone from this phone.
    static func dropFont(_ family: String) {
        var entries = stored()
        var changed = false
        for (id, entry) in entries {
            guard var look = try? JSONDecoder().decode(ReaderSettings.self, from: entry), look.font == .custom(family)
            else { continue }
            look.font = .book
            guard let fresh = try? JSONEncoder().encode(look) else { continue }
            entries[id] = fresh
            changed = true
        }
        if changed { save(entries) }
    }

    /// Every look set in the palette `name` goes back to Paper: the palette is gone from this phone (a new one of
    /// that name must not take a book over, and its Reading sheet shows Paper chosen).
    static func dropTheme(_ name: String) {
        var entries = stored()
        var changed = false
        for (id, entry) in entries {
            guard var look = try? JSONDecoder().decode(ReaderSettings.self, from: entry),
                  look.theme.customName?.caseInsensitiveCompare(name) == .orderedSame
            else { continue }
            look.theme = .paper
            guard let fresh = try? JSONEncoder().encode(look) else { continue }
            entries[id] = fresh
            changed = true
        }
        if changed { save(entries) }
    }

    /// Each book's entry as it is kept, read or not — or, with `only`, that book's entry alone.
    private static func stored(only id: String? = nil) -> [String: Data] {
        guard let data = UserDefaults.standard.data(forKey: key),
              var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        if let id { object = object[id].map { [id: $0] } ?? [:] }
        return object.compactMapValues { try? JSONSerialization.data(withJSONObject: $0) }
    }

    private static func save(_ entries: [String: Data]) {
        let object = entries.compactMapValues { try? JSONSerialization.jsonObject(with: $0) }
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}


/// A page palette of the reader's own: the page's colour, the ink's, and the name they gave it.
struct PagePalette: Identifiable, Codable, Hashable {
    var name: String
    /// Page and ink colour as 0xRRGGBB.
    var page: Int
    var ink: Int
    var id: String { name }
}

/// The palettes the reader made — the Reading sheet's **New Theme…** — kept in UserDefaults by name. A palette is
/// chosen and saved like the five built in, with the book or for every book (`ReaderSettings.theme`).
enum PageThemes {
    private static let key = "reader-themes"

    /// The five page colours and the five ink colours the editor offers, each with a name to read out — the same warm
    /// family the five built-ins come from.
    static let pages: [(colour: Int, name: String)] = [
        (0xFBF8F2, "Cream"), (0xF4ECD9, "Parchment"), (0xE7E2DA, "Stone"), (0x3C3F45, "Slate"), (0x0E0D0B, "Black"),
    ]
    static let inks: [(colour: Int, name: String)] = [
        (0x1D1A14, "Ink"), (0x3A2F1D, "Sepia ink"), (0xE8E4DA, "Cream ink"), (0x9BB6CE, "Denim"), (0xA0B69C, "Sage"),
    ]

    /// The palettes the reader made, in the order they were made.
    static var all: [PagePalette] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let themes = try? JSONDecoder().decode([PagePalette].self, from: data)
        else { return [] }
        return themes
    }

    /// The reader's palette of that name, when it is one of theirs.
    static func theme(named name: String) -> PagePalette? {
        all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Whether a palette of that name is already the reader's — names are kept apart, ignoring case.
    static func taken(_ name: String) -> Bool { theme(named: name) != nil }

    /// Keep `palette`, or change the one of its name.
    static func add(_ palette: PagePalette) {
        var themes = all
        if let i = themes.firstIndex(where: { $0.name.caseInsensitiveCompare(palette.name) == .orderedSame }) {
            themes[i] = palette
        } else {
            themes.append(palette)
        }
        save(themes)
    }

    /// Forget the palette of that name; a book set in it — the shared look and each book's own — goes back to Paper.
    static func remove(named name: String) {
        var themes = all
        let before = themes.count
        themes.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        guard themes.count != before else { return }
        save(themes)
        var settings = ReaderSettings.load()
        if settings.theme.customName?.caseInsensitiveCompare(name) == .orderedSame {
            settings.theme = .paper
            settings.save()
        }
        BookLooks.dropTheme(name)
    }

    private static func save(_ themes: [PagePalette]) {
        guard let data = try? JSONEncoder().encode(themes) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
