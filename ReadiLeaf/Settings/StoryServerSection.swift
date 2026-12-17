import SwiftUI

/// Settings → Reading: whether what Apple's model won't summarize goes to the server (`StoryServer`).
struct StoryServerSection: View {
    @AppStorage(StoryServer.allowedKey) private var allowed = true

    var body: some View {
        Section {
            Toggle("Summarize What Apple Won’t", isOn: $allowed)
        } header: {
            PTRunningHead(title: "The Story So Far")
        } footer: {
            Text(Self.about)
        }
    }

    static let about = "Apple summarizes on this iPhone where it can; what it won’t is sent to ReadiLeaf’s server, which keeps none of it."

    /// Whether the sheets can ask a model now; the Simulator's photographs use made-up answers instead.
    @MainActor static var isReady: Bool {
        #if DEBUG
        if DebugScenario.readerSheet != nil { return true }
        #endif
        return StoryAI.isAvailable
    }

    /// What a sheet says when Apple's model left something out and the server couldn't be asked for it.
    @MainActor static func note(afterRefusal refused: Bool) -> String? {
        #if DEBUG
        if DebugScenario.readerSheet != nil { return nil }
        #endif
        guard refused, StoryServer.key == nil else { return nil }
        return StoryServer.allowed
            ? "Link BookMaster in Settings to summarize those parts."
            : "Turn on Summarize What Apple Won’t in Settings → Reading."
    }
}
