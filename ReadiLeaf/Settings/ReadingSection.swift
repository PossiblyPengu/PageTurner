import SwiftUI

/// Settings → Reading: how pages turn, the screen and the time left, Night Light's schedule, and the fonts the reader
/// added — stored in ReaderSettings with the rest, the same values the reader's own sheet edits. An open book keeps the
/// copy it loaded until it is opened again. (The goals are on Goals & stats; the app's light and dark are on the Settings
/// list.)
struct ReadingSection: View {
    @State private var pageTurn: PageTurnStyle
    @State private var keepAwake: Bool
    @State private var font: ReaderSettings.FontChoice
    @State private var nightLightSchedule: NightLight.Schedule
    @State private var nightLightFrom: Int
    @State private var nightLightTo: Int
    @AppStorage("readerShowsTimeLeft") private var showsTimeLeft = false

    init() {
        let s = ReaderSettings.load()
        _pageTurn = State(initialValue: s.pageTurn)
        _keepAwake = State(initialValue: s.keepAwake)
        _font = State(initialValue: s.font)
        _nightLightSchedule = State(initialValue: s.nightLightSchedule)
        _nightLightFrom = State(initialValue: s.nightLightFrom)
        _nightLightTo = State(initialValue: s.nightLightTo)
    }

    var body: some View {
        Section {
            Picker("Page turn", selection: $pageTurn) {
                ForEach(PageTurnStyle.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Keep screen awake while reading", isOn: $keepAwake)
            Toggle("Show time left to finish", isOn: $showsTimeLeft)
        } header: {
            PTRunningHead(title: "Turning pages")
        } footer: {
            Text("Page turn and keep-awake apply to books opened from now on.")
        }
        .onChange(of: pageTurn) { _, _ in save() }
        .onChange(of: keepAwake) { _, _ in save() }
        Section {
            NightLightScheduleRows(mode: $nightLightSchedule, from: $nightLightFrom, to: $nightLightTo)
        } header: {
            PTRunningHead(title: "Night Light")
        } footer: {
            Text("Inside the window the page warms and lowers while the app is open, and the light is given back outside it. Following the sun uses your location to light from today's sunset to sunrise. Turning Night Light by hand pauses the schedule for the rest of that day.")
        }
        .onChange(of: nightLightSchedule) { _, _ in save() }
        .onChange(of: nightLightFrom) { _, _ in save() }
        .onChange(of: nightLightTo) { _, _ in save() }
        CustomFontsSection(font: $font)
            .onChange(of: font) { _, _ in save() }
    }

    /// Only the defaults this section owns, written over a fresh copy — the
    /// read-aloud and type values are theirs to change.
    private func save() {
        var s = ReaderSettings.load()
        s.pageTurn = pageTurn
        s.keepAwake = keepAwake
        s.font = font
        s.nightLightSchedule = nightLightSchedule
        s.nightLightFrom = nightLightFrom
        s.nightLightTo = nightLightTo
        s.save()
    }
}

/// Settings → Goals & stats' year goal: a number of books finished or of hours read and listened to, off unless the
/// reader sets one — the same goal the Reading tab's goal card and the Year in Books recap count towards.
struct YearGoalSection: View {
    @AppStorage("annual-goal-kind") private var annualKind = ReadingYear.Goal.Kind.books.rawValue
    @AppStorage("annual-goal-amount") private var annualAmount = 0

    private var kind: ReadingYear.Goal.Kind { ReadingYear.Goal.Kind(rawValue: annualKind) ?? .books }

    /// Moving the kind puts the amount back to Off: 20 books is no 20 hours.
    private var kindBinding: Binding<String> {
        Binding(
            get: { annualKind },
            set: { next in
                guard next != annualKind else { return }
                annualKind = next
                annualAmount = 0
            })
    }

    var body: some View {
        Section {
            Picker("Count in", selection: kindBinding) {
                ForEach(ReadingYear.Goal.Kind.allCases) { Text($0.label).tag($0.rawValue) }
            }
            Picker("Goal", selection: $annualAmount) {
                Text("Off").tag(0)
                ForEach(kind.amounts, id: \.self) { amount in
                    Text(kind == .books ? "\(amount) books" : "\(amount) hours").tag(amount)
                }
            }
        } header: {
            PTRunningHead(title: "This year")
        } footer: {
            Text(annualAmount > 0
                 ? "The Year in Books recap and Reading Stats count towards it."
                 : "A number of books finished, or of hours read and listened to, for the year.")
        }
    }
}
