import SwiftUI

/// The library's + → **From a Link…**: one address, and Add. A book file — an EPUB, a PDF, a zip of books, an
/// audiobook — comes down with its progress on the library's bar and goes through the import queue (`LinkDownload`);
/// an `.opds` address is a catalogue, so the online catalogues open instead. An address that is not a book file is
/// said under the alert that names what was being done, as every failure of the app's is.
struct LinkBookSheet: View {
    /// The catalogues' screen, once this is gone (`-PTDebugScreen link` photographs the sheet over it).
    var onCatalogue: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @EnvironmentObject private var library: LibraryStore
    @State private var link: String

    init(address: String = "", onCatalogue: @escaping () -> Void = {}) {
        self.onCatalogue = onCatalogue
        _link = State(initialValue: address)
    }

    var body: some View {
        NavigationStack {
            PTForm {
                Section {
                    TextField("https://…/Dune.epub", text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textContentType(.URL)
                } header: {
                    PTRunningHead(title: "Link")
                } footer: {
                    Text("A link to an EPUB, a PDF, a zip of books or an audiobook. An .opds address opens the online catalogues instead.")
                }
            }
            .navigationTitle("From a Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() {
        guard let url = LinkRule.url(from: link) else {
            refuse("That doesn’t look like a link.")
            return
        }
        switch LinkRule.kind(of: url) {
        case .catalogue:
            // the catalogues are asked for once this has gone: iOS refuses a sheet asked for while another is
            // still going away, without a word
            dismiss()
            Task { @MainActor in
                if await router.whenFree(settling: true) { onCatalogue() }
            }
        case .book:
            dismiss()
            LinkDownload.shared.start(url, library: library)
        case nil:
            refuse("That link isn’t a book file. Paste a link to an EPUB, a PDF, a zip of books or an audiobook.")
        }
    }

    /// Say why under the alert that names what was being done — once this has gone, for the same reason.
    private func refuse(_ why: String) {
        dismiss()
        Task { @MainActor in
            if await router.whenFree(settling: true) {
                library.report(why, title: "Couldn’t Add a Book from a Link")
            }
        }
    }
}
