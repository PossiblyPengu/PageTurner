import SwiftUI

/// Settings → Reading: whether what Apple's model won't summarize goes to the server (`StoryServer`).
struct StoryServerSection: View {
    @AppStorage(StoryServer.allowedKey) private var allowed = true

    var body: some View {
        Section {
            Toggle("Summarize What Apple Won’t", isOn: $allowed)
        } header: {
            Text("The Story So Far")
        } footer: {
            Text(Self.about)
        }
    }

    static let about = "Apple’s model writes “The Story So Far” and “Who’s This?” on this iPhone where it can. What it won’t summarize (adult scenes), or everything when Apple Intelligence is off, is sent to PageTurner’s server and summarized there by an open model. That needs BookMaster linked and a connection. Only text you’ve already read is sent, and the server keeps none of it."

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
            ? "Apple’s model wouldn’t summarize some of this. Link BookMaster in Settings to have those parts summarized on PageTurner’s server."
            : "Apple’s model wouldn’t summarize some of this. Turn on Summarize What Apple Won’t in Settings → Reading to have those parts summarized on PageTurner’s server."
    }
}
