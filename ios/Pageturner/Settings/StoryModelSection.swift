import SwiftUI

/// Settings → Reading: the model that writes "The Story So Far" and "Who's This?" (`StoryModelStore`) — download it,
/// see it come, delete it. Not shown where the model can't run.
struct StoryModelSection: View {
    @State private var confirmingDelete = false

    /// Whether the sheets can ask the model now; the Simulator's photographs use made-up answers instead.
    @MainActor static var isReady: Bool {
        #if DEBUG
        if DebugScenario.readerSheet != nil { return true }
        #endif
        return StoryModelStore.shared.phase == .installed
    }

    static let about = "“The Story So Far” and “Who’s This?” are written on this iPhone by \(StoryModelStore.name), an open model that summarizes all of a book, adult scenes too. Nothing leaves the phone. It’s a one-time download of \(StoryModelStore.size)."

    var body: some View {
        if StoryAI.isAvailable {
            Section {
                StoryModelRow()
                if StoryModelStore.shared.phase == .installed {
                    Button("Delete the Model", role: .destructive) { confirmingDelete = true }
                        .confirmationDialog("Delete the model?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { StoryModelStore.shared.remove() }
                        } message: {
                            Text("Recaps already made are kept. New ones need the model downloaded again.")
                        }
                }
            } header: {
                Text("The Story So Far")
            } footer: {
                Text(Self.about)
            }
        }
    }
}

/// Where the model is and what can be done next: in Settings, and at the top of the two sheets until it is there.
struct StoryModelRow: View {
    var body: some View {
        let store = StoryModelStore.shared
        switch store.phase {
        case .absent:
            Button { store.install() } label: {
                Label("Download the Model (\(StoryModelStore.size))", systemImage: "arrow.down.circle")
            }
        case let .downloading(fraction):
            HStack {
                ProgressView(value: fraction)
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Cancel") { store.cancel() }
                    .buttonStyle(.borderless)
            }
        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                Text("Checking the download…").foregroundStyle(.secondary)
            }
        case .installed:
            LabeledContent(StoryModelStore.name, value: "Downloaded")
        case let .failed(message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message).foregroundStyle(.secondary)
                Button("Try Again") { store.install() }
            }
        }
    }
}
