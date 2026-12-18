import SwiftUI

/// The Reading sheet: what is changed while reading — the page's colours, the size and face of the type, the light,
/// pages or scrolling — on one short screen, and everything set once in More Options. (It used to be three tabs and
/// some twenty-five controls; read-aloud's own are on the read-aloud bar now, by the voice and the speed.)
struct ReaderSettingsView: View {
    @Binding var settings: ReaderSettings
    /// False for PDFs and comics, whose pages are fixed: font, spacing and margins are hidden.
    var adjustsType = true
    /// Whether this book keeps a look of its own, and the way to take one up or let it go.
    var usesOwnLook = false
    var onKeepLook: () -> Void = {}
    var onResetLook: () -> Void = {}

    var body: some View {
        PTForm {
            Section {
                ThemePicker(theme: $settings.theme, font: settings.font)
            }
            if adjustsType {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "textformat.size.smaller").foregroundStyle(Color.ptMuted)
                        Slider(value: $settings.fontSize, in: 0.7 ... 2, step: 0.1)
                            .accessibilityLabel("Text size")
                            .accessibilityValue("\(Int(settings.fontSize * 100)) percent")
                        Image(systemName: "textformat.size.larger").foregroundStyle(Color.ptMuted)
                    }
                    Picker("Font", selection: $settings.font) {
                        ForEach(ReaderSettings.FontChoice.allCases) {
                            Text($0.label).tag($0)
                        }
                        // a face of the reader's own keeps its name here while it is the one in use; the list below picks it
                        if let custom = settings.font.customFamily {
                            Text(custom).tag(settings.font)
                        }
                    }
                }
                CustomFontsSection(font: $settings.font)
            }
            Section {
                NightLightControls(settings: $settings)
            } footer: {
                Text("Night Light warms and lowers the page for reading in the dark, under the controls and sheets. Following the sun uses your location to light from today's sunset to sunrise.")
            }
            Section {
                Toggle("Scroll instead of pages", isOn: $settings.scroll)
                NavigationLink("More Options") {
                    ReaderMoreOptions(settings: $settings, adjustsType: adjustsType)
                }
            }
            Section {
                Toggle("Use for this book", isOn: usingOwnLook)
                if usesOwnLook {
                    Button("Reset to the Shared Look", role: .destructive) { onResetLook() }
                }
            } header: {
                PTRunningHead(title: "This Book")
            } footer: {
                Text(usesOwnLook
                     ? "Its page, type and read-aloud speed stay with it. Reset puts the book back on your shared look."
                     : "On, this book keeps its own page, type and read-aloud speed, apart from your other books.")
            }
        }
    }

    /// The switch: on keeps this book's look to itself, off puts the book back on the shared one.
    private var usingOwnLook: Binding<Bool> {
        Binding(get: { usesOwnLook }, set: { on in on ? onKeepLook() : onResetLook() })
    }
}

extension Binding where Value == ReaderSettings {
    /// Night Light's switch on the settings it changes: turning it on starts its warmth and dimmer when nothing has
    /// been set yet (`ReaderSettings.setNightLight`).
    var nightLightOn: Binding<Bool> {
        Binding<Bool>(get: { wrappedValue.nightLight }, set: { wrappedValue.setNightLight($0) })
    }
}

/// Night Light's switch, warmth slider and dimmer — the Reading sheet and the quick Light sheet both show them. The
/// slider says how warm it is as it moves (`NightLight.warmthLabel`).
struct NightLightControls: View {
    @Binding var settings: ReaderSettings

    var body: some View {
        Toggle("Night Light", isOn: $settings.nightLightOn)
        if settings.nightLight {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Warmth").font(.subheadline)
                    Spacer()
                    Text(NightLight.warmthLabel(settings.warmth))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.ptMuted)
                }
                Slider(value: $settings.warmth, in: 0 ... 1)
                    .accessibilityLabel("Warmth")
                    .accessibilityValue(NightLight.warmthLabel(settings.warmth))
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Dim").font(.subheadline)
                    Spacer()
                    Text(NightLight.dimLabel(settings.dim))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.ptMuted)
                }
                Slider(value: $settings.dim, in: 0 ... NightLight.maxDim)
                    .accessibilityLabel("Dim the page")
                    .accessibilityValue(NightLight.dimLabel(settings.dim))
            }
        }
        NightLightScheduleRows(mode: $settings.nightLightSchedule, from: $settings.nightLightFrom,
                               to: $settings.nightLightTo)
    }
}

/// Night Light's schedule: off, the times the reader set — 10 pm to 7 am to begin with — or following the sun,
/// from today's sunset to its sunrise at the phone's own place. The Reading sheet, the quick Light sheet and
/// Settings → Reading all show these rows. Turned by the clock while the app is open, the page takes the warmth and
/// dimming inside the window and the light is given back outside it. Following the sun asks the phone where it is
/// once, keeps the day's sun, and keeps the times set on a day without one.
struct NightLightScheduleRows: View {
    @Binding var mode: NightLight.Schedule
    @Binding var from: Int
    @Binding var to: Int
    @State private var sun = SunWatch.shared

    var body: some View {
        Picker("Schedule", selection: $mode) {
            ForEach(NightLight.Schedule.allCases) { choice in
                Text(choice.label).tag(choice)
            }
        }
        .pickerStyle(.menu)
        .onAppear { if mode == .sun { sun.look() } }
        .onChange(of: mode) { _, next in if next == .sun { sun.look() } }
        switch mode {
        case .off:
            EmptyView()
        case .times:
            DatePicker("Light from", selection: time($from), displayedComponents: .hourAndMinute)
            DatePicker("To", selection: time($to), displayedComponents: .hourAndMinute)
        case .sun:
            sunRows
        }
    }

    /// The sun's rows: today's sunset and sunrise in place of the two times, or why there is none and the times
    /// set the light keeps instead.
    @ViewBuilder
    private var sunRows: some View {
        switch sun.state {
        case .waiting, .finding:
            HStack(spacing: 10) {
                ProgressView()
                Text("Finding today's sunset and sunrise…")
                    .font(.subheadline)
                    .foregroundStyle(Color.ptMuted)
            }
        case .sun(.window(let sunset, let sunrise)):
            LabeledContent("Sunset", value: clock(sunset))
            LabeledContent("Sunrise", value: clock(sunrise))
        case .sun(.alwaysUp):
            sunNote("The sun doesn't set here today — the light keeps \(times).")
        case .sun(.alwaysDown):
            sunNote("The sun doesn't rise here today — the light keeps \(times).")
        case .refused:
            sunNote("Location is off for ReadiLeaf — the light keeps \(times).")
        case .lost:
            sunNote("Can't tell where you are — the light keeps \(times).")
        }
    }

    private func sunNote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.ptMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The times the light keeps when the sun has no window: "10:00 PM to 7:00 AM".
    private var times: String { "\(clock(from)) to \(clock(to))" }

    /// A minute after midnight as the phone's clock says it ("9:21 PM"), whatever day it is.
    private func clock(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        // a day in UTC with no change of clocks, read in UTC: the minute is the clock's own hour and minute
        let day = Date(timeIntervalSince1970: 946_684_800)
        let style = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: TimeZone(secondsFromGMT: 0)!)
        return day.addingTimeInterval(TimeInterval(m * 60)).formatted(style)
    }

    /// A time of day as the picker reads it — today at `minutes` after midnight — and back as minutes after it.
    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding<Date>(
            get: { NightLight.date(minute: minutes.wrappedValue) },
            set: { minutes.wrappedValue = NightLight.minute($0) })
    }
}

/// Reading sheet → More Options: what is set once and left — spacing, margins, how pages turn, the night theme, the
/// ruler, the screen.
struct ReaderMoreOptions: View {
    @Binding var settings: ReaderSettings
    var adjustsType = true

    var body: some View {
        PTForm {
            Section {
                Toggle("Night theme after dark", isOn: $settings.autoNight)
                Toggle("Reading ruler", isOn: $settings.ruler)
            } footer: {
                Text("The ruler shades everything but a few lines.")
            }
            if adjustsType {
                Section(head: "Type") {
                    Picker("Line spacing", selection: $settings.spacing) {
                        ForEach(ReaderSettings.Spacing.allCases) {
                            Text($0.label).tag($0)
                        }
                    }
                    Toggle("Justify text", isOn: $settings.justify)
                    Toggle("Bold the start of each word", isOn: $settings.bionic)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Letter spacing").font(.subheadline)
                        Slider(value: $settings.letterSpacing, in: 0 ... 0.3, step: 0.025)
                            .accessibilityLabel("Letter spacing")
                            .accessibilityValue(settings.letterSpacing == 0 ? "the book's own" : "\(Int(settings.letterSpacing * 100)) percent")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Word spacing").font(.subheadline)
                        Slider(value: $settings.wordSpacing, in: 0 ... 0.5, step: 0.05)
                            .accessibilityLabel("Word spacing")
                            .accessibilityValue(settings.wordSpacing == 0 ? "the book's own" : "\(Int(settings.wordSpacing * 100)) percent")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Paragraph spacing").font(.subheadline)
                        Slider(value: $settings.paragraphSpacing, in: 0 ... 2, step: 0.25)
                            .accessibilityLabel("Paragraph spacing")
                            .accessibilityValue(settings.paragraphSpacing == 0 ? "the book's own" : String(format: "%.2g", settings.paragraphSpacing))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Margins").font(.subheadline)
                        Slider(value: $settings.margins, in: 0.5 ... 2, step: 0.25)
                            .accessibilityLabel("Page margins")
                            .accessibilityValue("\(Int(settings.margins * 100)) percent")
                    }
                }
            }
            Section(head: "Turning pages") {
                if !settings.scroll, adjustsType {
                    Picker("Page layout", selection: $settings.columns) {
                        ForEach(ReaderSettings.Columns.allCases) {
                            Text($0.label).tag($0)
                        }
                    }
                    Picker("Page turn", selection: $settings.pageTurn) {
                        ForEach(PageTurnStyle.allCases) { Text($0.label).tag($0) }
                    }
                }
                Picker("Tap to turn", selection: $settings.tapZone) {
                    ForEach(ReaderSettings.TapZone.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Tap in the fingers on a turn", isOn: $settings.turnHaptic)
                Toggle("Rustle of the page on a turn", isOn: $settings.turnSound)
                Toggle("Volume buttons turn pages", isOn: $settings.volumeTurns)
                if settings.volumeTurns {
                    Toggle("Volume up is the next page", isOn: $settings.volumeSwapped)
                }
            }
            Section {
                Toggle("Keep the screen on", isOn: $settings.keepAwake)
            }
        }
        .navigationTitle("More Options")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The read-aloud bar's settings (its voice button): the speed and the voice, dimming, what is lit as it reads, and the
/// words taught — the same values as Settings → Read Aloud.
struct ReadAloudSheetContent: View {
    @Binding var settings: ReaderSettings

    var body: some View {
        PTForm {
            Section {
                ReadAloudControls(rate: $settings.speechRate, voice: $settings.voiceIdentifier)
                Toggle("Dim the screen while it reads", isOn: $settings.dimWhileNarrating)
            } footer: {
                Text("The screen dims a few seconds after the controls are put away.")
            }
            Section {
                ReadAloudHighlightRows(highlights: $settings.highlights)
            } header: {
                PTRunningHead(title: "Highlight as it reads")
            } footer: {
                Text(ReadAloudHighlightRows.footnote)
            }
            Section {
                NavigationLink("Pronunciations") {
                    PronunciationListView(voiceID: settings.voiceIdentifier, rate: settings.fittedSpeechRate)
                }
            }
        }
    }
}

/// The five page palettes as little "Aa" tiles, in the colours they will have — and, under **Your Themes**, the
/// palettes the reader made: each swiped away, and **New Theme…** for another.
private struct ThemePicker: View {
    @Binding var theme: ReaderSettings.ThemeChoice
    /// The face the editor's sample page is set in.
    var font: ReaderSettings.FontChoice = .book
    /// The palettes the reader made, read again whenever one is added or swiped away.
    @State private var yours = PageThemes.all
    /// The palette being made.
    @State private var composing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ForEach(ReaderSettings.ThemeChoice.allCases) { choice in
                    tile(choice, swiped: nil)
                }
            }
            if !yours.isEmpty {
                PTRunningHead(title: "Your Themes", folio: "\(yours.count)")
                    .padding(.top, 2)
                HStack(spacing: 10) {
                    ForEach(yours) { palette in
                        tile(.custom(palette.name), swiped: palette.name)
                    }
                }
            }
            Button { composing = true } label: {
                Label("New Theme…", systemImage: "plus")
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $composing) {
            ThemeComposer(font: font) { palette in
                PageThemes.add(palette)
                yours = PageThemes.all
                theme = .custom(palette.name)
            }
        }
    }

    /// One palette as a tile — one of the reader's own is swiped away, and the book goes back to Paper when it was in it.
    private func tile(_ choice: ReaderSettings.ThemeChoice, swiped: String?) -> some View {
        let selected = theme == choice
        return Button { theme = choice } label: {
            VStack(spacing: 6) {
                Text("Aa")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(Color(rgb: choice.text))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color(rgb: choice.background), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                selected ? Color.ptAccent : Color.ptMuted.opacity(0.35),
                                lineWidth: selected ? 3 : 1))
                Text(choice.label)
                    .font(.caption2)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(selected ? Color.primary : Color.ptMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    guard let name = swiped,
                          abs(value.translation.width) > abs(value.translation.height),
                          value.translation.width < -40 else { return }
                    remove(name)
                })
        .accessibilityAction(named: "Remove Theme") {
            if let name = swiped { remove(name) }
        }
    }

    /// Forget a palette: a book set in it goes back to Paper.
    private func remove(_ name: String) {
        if theme.customName?.caseInsensitiveCompare(name) == .orderedSame { theme = .paper }
        PageThemes.remove(named: name)
        yours = PageThemes.all
    }
}

/// The editor for a page palette, over the Reading sheet: a live sample page on top — a paragraph in the chosen face and
/// ink over the page's colour — a row of five page colours and a row of five ink colours under it, and the palette's name
/// beneath them. Save is the one button in the seal; Cancel puts it away.
private struct ThemeComposer: View {
    /// The face the sample page is set in — the reader's own type.
    var font: ReaderSettings.FontChoice = .book
    /// Called with the palette Save makes.
    let onSave: (PagePalette) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var page = PageThemes.pages.first?.colour ?? 0xFBF8F2
    @State private var ink = PageThemes.inks.first?.colour ?? 0x1D1A14

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Why the name can't be used, nil when it can.
    private var problem: String? {
        if trimmed.isEmpty { return "Give the theme a name." }
        if trimmed.count > 40 { return "Names can be up to 40 characters." }
        if PageThemes.taken(trimmed) { return "That name is already used." }
        return nil
    }

    /// The face the sample is set in: the reader's own when it names one this phone has, else a book's.
    private var face: Font {
        if let family = font.customFamily { return .custom(family, size: 16) }
        switch font.rawValue {
        case "georgia": return .custom("Georgia", size: 16)
        case "charter": return .custom("Charter", size: 16)
        case "palatino": return .custom("Palatino", size: 16)
        case "iowan": return .custom("Iowan Old Style", size: 16)
        case "sans": return .system(size: 16)
        default: return .system(size: 16, design: .serif)
        }
    }

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    sample
                }
                Section(head: "Page") {
                    wells(PageThemes.pages, chosen: page) { page = $0 }
                        .accessibilityLabel("Page colour")
                }
                Section(head: "Ink") {
                    wells(PageThemes.inks, chosen: ink) { ink = $0 }
                        .accessibilityLabel("Ink colour")
                }
                Section {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                } footer: {
                    Text(problem ?? "It joins your themes, ready to be picked in the Reading sheet.")
                }
            }
            .navigationTitle("New Theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.ptMuted)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(problem != nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// The live sample: a paragraph in the chosen face and ink, over the page's colour, as a card.
    private var sample: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The sea was calm, and the ship held its course.")
                .font(face)
                .foregroundStyle(Color(rgb: ink))
                .fixedSize(horizontal: false, vertical: true)
            Text("ReadiLeaf")
                .font(.system(size: 10, weight: .medium))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(rgb: ink).opacity(0.45))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(rgb: page), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.ptHairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sample page, \(PageThemes.pages.first { $0.colour == page }?.name ?? "your page") with \(PageThemes.inks.first { $0.colour == ink }?.name ?? "your ink")")
    }

    /// A row of colour wells, the chosen one ringed in the page's ink — leaf green is left for Save.
    private func wells(
        _ colours: [(colour: Int, name: String)], chosen: Int, pick: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 10) {
            ForEach(colours, id: \.colour) { well in
                let selected = well.colour == chosen
                Button { pick(well.colour) } label: {
                    Circle()
                        .fill(Color(rgb: well.colour))
                        .frame(width: 34, height: 34)
                        .overlay { Circle().strokeBorder(Color.ptHairline, lineWidth: 1) }
                        .overlay {
                            if selected { Circle().strokeBorder(Color.primary, lineWidth: 3) }
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(well.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private func save() {
        guard problem == nil else { return }
        onSave(PagePalette(name: trimmed, page: page, ink: ink))
        dismiss()
    }
}
