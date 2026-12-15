import SwiftUI
import UIKit

/// A footnote or endnote, shown where the reader is instead of jumping to the
/// end of the chapter and losing the place.
struct FootnoteSheet: View {
    let note: Footnote
    let onGo: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(note.text)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .textSelection(.enabled)
            }
            .ptSoftScrollEdges()
            .navigationTitle(note.label.map { "Note \($0)" } ?? "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Go to Note", action: onGo)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { UIPasteboard.general.string = note.text } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(280), .large])
        .presentationDragIndicator(.visible)
    }
}

/// The two light controls touched most — dim and warmth — without the whole
/// settings sheet. Press and hold the footer's settings button for it.
struct QuickLightSheet: View {
    @Binding var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dim").font(.subheadline)
                        Slider(value: $settings.dim, in: 0 ... 0.6)
                            .accessibilityLabel("Dim the page")
                            .accessibilityValue("\(Int(settings.dim / 0.6 * 100)) percent")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Warmth").font(.subheadline)
                        Slider(value: $settings.warmth, in: 0 ... 1)
                            .accessibilityLabel("Warm the page")
                            .accessibilityValue("\(Int(settings.warmth * 100)) percent")
                    }
                    Toggle("Reading ruler", isOn: $settings.ruler)
                } footer: {
                    Text("Dimming and warmth are for this app only.")
                }
            }
            .navigationTitle("Light")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(320)])
        .presentationDragIndicator(.visible)
    }
}

/// "Go to 63%" — for jumps too exact for the scrubber's thumb. Opened by
/// pressing and holding the footer's percent.
struct GoToSheet: View {
    /// Where the book is now, 0…1 — the slider starts here.
    let at: Double
    let onGo: (Double) -> Void
    @State private var percent: Double
    @Environment(\.dismiss) private var dismiss

    init(at: Double, onGo: @escaping (Double) -> Void) {
        self.at = at
        self.onGo = onGo
        _percent = State(initialValue: min(max(at, 0), 1) * 100)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 56, weight: .bold).monospacedDigit())
                    .ptNumberRoll(on: Int(percent.rounded()))
                Slider(value: $percent, in: 0...100, step: 1)
                    .accessibilityLabel("Percent through the book")
                    .accessibilityValue("\(Int(percent.rounded())) percent")
                Button {
                    onGo(percent / 100)
                    dismiss()
                } label: {
                    Label("Go to \(Int(percent.rounded()))%", systemImage: "arrow.right.to.line")
                        .frame(maxWidth: .infinity)
                }
                .ptButtonStyle(prominent: true)
            }
            .padding(24)
            .navigationTitle("Go to")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
    }
}

/// "Go to page 214" — for a book that gives its print pages (`PageNumbers`), opened by tapping the reader's footer
/// or Book Info's page. A number the book does not have says so rather than turning to the nearest page.
struct GoToPageSheet: View {
    /// The page the book is on, and how many pages it has.
    let page: Int
    let count: Int
    /// Where a page begins, 0…1: nil for a number that is not a page of this book.
    let spot: (Int) -> Double?
    /// A page the book has.
    let onGo: (Int) -> Void

    @State private var number: String
    @State private var refusal: String?
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    init(page: Int, count: Int, spot: @escaping (Int) -> Double?, onGo: @escaping (Int) -> Void) {
        self.page = page
        self.count = count
        self.spot = spot
        self.onGo = onGo
        _number = State(initialValue: "\(page)")
    }

    /// The number typed, when it is one at all.
    private var typed: Int? {
        let digits = number.trimmingCharacters(in: .whitespaces)
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let value = Int(digits) else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                TextField("Page", text: $number)
                    .font(.system(size: 56, weight: .bold).monospacedDigit())
                    .multilineTextAlignment(.center)
                    .keyboardType(.numberPad)
                    .focused($typing)
                    .accessibilityLabel("Page")
                Text("of \(count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                // the room for why a number was not taken, kept so the field above does not move as it is said
                Text(refusal ?? " ")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .accessibilityHidden(refusal == nil)
                Button {
                    go()
                } label: {
                    Label(typed.map { "Go to Page \($0)" } ?? "Go", systemImage: "arrow.right.to.line")
                        .frame(maxWidth: .infinity)
                }
                .ptButtonStyle(prominent: true)
            }
            .padding(24)
            .padding(.top, 8)
            .navigationTitle("Go to Page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .onAppear { typing = true }
            .onChange(of: number) { _, _ in refusal = nil }
        }
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }

    private func go() {
        guard let typed else {
            refusal = "Type a page number."
            return
        }
        guard spot(typed) != nil else {
            // a number the book does not have: said plainly rather than turned to the nearest page
            refusal = typed < 1 ? "This book begins on page 1." : "This book has \(count) pages."
            return
        }
        onGo(typed)
        dismiss()
    }
}

/// A highlight's colour and note — opened by tapping the highlight in the page.
struct HighlightEditorSheet: View {
    let highlight: Highlight
    /// Whether the account is linked, so "send to BookMaster" makes sense.
    let canQuote: Bool
    let onSave: (HighlightColor, String) -> Void
    let onDelete: () -> Void
    let onQuote: () async -> BookMaster.QuoteDelivery?
    /// For the quote card: the book, and the page colours it is drawn in.
    var bookTitle = ""
    var bookAuthor = ""
    var cardTheme: ReaderSettings.ThemeChoice = .night

    @State private var sharing: SharedImage?
    @State private var color: HighlightColor
    @State private var note: String
    @State private var delivery: BookMaster.QuoteDelivery?
    @State private var sending = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(
        highlight: Highlight, canQuote: Bool,
        onSave: @escaping (HighlightColor, String) -> Void,
        onDelete: @escaping () -> Void,
        onQuote: @escaping () async -> BookMaster.QuoteDelivery?,
        bookTitle: String = "", bookAuthor: String = "",
        cardTheme: ReaderSettings.ThemeChoice = .night
    ) {
        self.bookTitle = bookTitle
        self.bookAuthor = bookAuthor
        self.cardTheme = cardTheme
        self.highlight = highlight
        self.canQuote = canQuote
        self.onSave = onSave
        self.onDelete = onDelete
        self.onQuote = onQuote
        _color = State(initialValue: HighlightColor(saved: highlight.color))
        _note = State(initialValue: highlight.note ?? "")
    }

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    Text(highlight.text.isEmpty ? "Highlight" : highlight.text)
                        .font(.callout)
                        .lineLimit(8)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            Capsule().fill(color.color).frame(width: 4)
                        }
                }
                Section("Colour") {
                    HStack(spacing: 14) {
                        ForEach(HighlightColor.allCases) { choice in
                            Button { color = choice } label: {
                                Circle()
                                    .fill(choice.color)
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if color == choice {
                                            Image(systemName: "checkmark")
                                                .font(.footnote.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.label)
                            .accessibilityAddTraits(color == choice ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 2)
                }
                Section("Note") {
                    TextField("Add a note", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section {
                    if !highlight.text.isEmpty {
                        Button {
                            if let image = QuoteCard.image(
                                text: highlight.text, title: bookTitle, author: bookAuthor, theme: cardTheme)
                            {
                                sharing = SharedImage(image: image)
                            }
                        } label: {
                            Label("Share as Image", systemImage: "square.and.arrow.up")
                        }
                    }
                    if canQuote {
                        Button {
                            sending = true
                            Task {
                                delivery = await onQuote()
                                sending = false
                            }
                        } label: {
                            HStack {
                                Text(highlight.quoted == true ? "Sent to BookMaster as a Quote" : "Send to BookMaster as a Quote")
                                if sending { Spacer(); ProgressView() }
                            }
                        }
                        // once it is sent or parked for later, a second tap would post it again
                        .disabled(sending || highlight.quoted == true || delivery == .sent || delivery == .queued)
                    }
                    Button("Delete Highlight", role: .destructive) {
                        if note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            onDelete()
                            dismiss()
                        } else {
                            confirmDelete = true
                        }
                    }
                } footer: {
                    if let delivery {
                        Text(delivery.message)
                            .foregroundStyle(delivery == .failed ? Color.red : Color.secondary)
                    }
                }
            }
            .navigationTitle("Highlight")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $sharing) { shared in
                ShareSheet(items: [shared.image])
            }
            .confirmationDialog("Delete this highlight and its note?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Highlight", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // Done, or a swipe away: either way what was chosen is kept (a deleted
        // highlight is gone by now, so this finds nothing to save)
        .onDisappear { onSave(color, note) }
    }
}
