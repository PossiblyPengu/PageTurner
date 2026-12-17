import CoreText
import Foundation
import Observation
import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A font the reader brought in from Files: the file kept in the app's own Fonts folder, named by the family it
/// declares.
struct CustomFont: Identifiable, Codable, Hashable {
    /// The name of the file in the Fonts folder.
    let fileName: String
    /// The family the file declares — what the page is set in, and what the list shows.
    let family: String

    var id: String { fileName }
}

/// The fonts the reader added: copied into Application Support, registered with Core Text, and declared to the
/// reader's pages so a book can be set in them. Nothing leaves the phone.
@MainActor
@Observable
final class CustomFonts {
    /// Why a font was not added — said to the reader, and the file is not kept.
    enum Problem: LocalizedError {
        case unreadable
        case copyFailed
        case alreadyThere(String)

        var errorDescription: String? {
            switch self {
            case .unreadable: return "That file isn’t a font ReadiLeaf can read."
            case .copyFailed: return "The font couldn’t be kept. Try again."
            case let .alreadyThere(family): return "\(family) is already in your fonts."
            }
        }
    }

    static let shared = CustomFonts()

    /// The fonts the reader added, in the order they were added.
    private(set) var fonts: [CustomFont] = []

    /// Where the files are kept, with an index of them beside them.
    let folder: URL

    private var indexURL: URL { folder.appendingPathComponent("fonts.json") }

    private init() {
        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        folder = support.appendingPathComponent("ReadiLeaf/Fonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // a font whose file has gone is no longer one of the reader's
        fonts = Self.readIndex(beside: folder)
        for font in fonts {
            // a font left registered by the last launch is fine; anything else is tried again
            try? Self.register(folder.appendingPathComponent(font.fileName))
        }
    }

    // MARK: - The fonts

    /// Where `font`'s file is.
    func url(for font: CustomFont) -> URL { folder.appendingPathComponent(font.fileName) }

    /// The reader's font of that family, when it is one they added.
    func font(family: String) -> CustomFont? {
        fonts.first { $0.family.caseInsensitiveCompare(family) == .orderedSame }
    }

    /// Keeps the font at `url` (one Files handed over), registers it and lists it. A file that cannot be read
    /// says so and changes nothing.
    @discardableResult
    func add(from url: URL) throws -> CustomFont {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        guard ext == "ttf" || ext == "otf", let data = try? Data(contentsOf: url), !data.isEmpty else {
            throw Problem.unreadable
        }
        let kept = folder.appendingPathComponent(UUID().uuidString + "." + ext)
        do { try data.write(to: kept, options: .atomic) } catch { throw Problem.copyFailed }

        // the name is read before it is listed: a file that isn't a font leaves nothing behind
        guard let family = Self.family(of: kept) else {
            try? FileManager.default.removeItem(at: kept)
            throw Problem.unreadable
        }
        guard font(family: family) == nil else {
            try? FileManager.default.removeItem(at: kept)
            throw Problem.alreadyThere(family)
        }
        do { try Self.register(kept) } catch {
            try? FileManager.default.removeItem(at: kept)
            throw error
        }

        let font = CustomFont(fileName: kept.lastPathComponent, family: family)
        fonts.append(font)
        saveIndex()
        Log.event("fonts", "added “\(family)”")
        return font
    }

    /// Takes a font back out: unregistered, its file deleted, and any book set in it put back on the built-in faces.
    func remove(_ font: CustomFont) {
        let file = url(for: font)
        CTFontManagerUnregisterFontsForURL(file as CFURL, .process, nil)
        try? FileManager.default.removeItem(at: file)
        fonts.removeAll { $0.id == font.id }
        saveIndex()
        // every look that read in it — the shared one and each book's own — goes back to the book's face
        var settings = ReaderSettings.load()
        if settings.font == .custom(font.family) {
            settings.font = .book
            settings.save()
        }
        BookLooks.dropFont(font.family)
        Log.event("fonts", "removed “\(font.family)”")
    }

    // MARK: - The reader's pages

    /// What the EPUB navigator needs to draw in these fonts: each family declared with the file it is served from.
    var declarations: [AnyHTMLFontFamilyDeclaration] {
        fonts.compactMap { font in
            guard let file = FileURL(url: url(for: font)) else { return nil }
            return CSSFontFamilyDeclaration(
                fontFamily: FontFamily(rawValue: font.family),
                fontFaces: [CSSFontFace(file: file)]
            ).eraseToAnyHTMLFontFamilyDeclaration()
        }
    }

    /// The script a page needs to draw in `font` — for a font added while a book is open, which the navigator
    /// already built cannot declare itself. It does nothing to a page that has the font already.
    func styleScript(for font: CustomFont) -> String? {
        let file = url(for: font)
        guard let data = try? Data(contentsOf: file) else { return nil }
        let otf = file.pathExtension.lowercased() == "otf"
        let css = "@font-face { font-family: \"\(Self.cssFamily(font.family))\"; "
            + "src: url(\"data:font/\(otf ? "otf" : "ttf");base64,\(data.base64EncodedString())\") "
            + "format(\"\(otf ? "opentype" : "truetype")\"); }"
        guard let literal = try? JSONEncoder().encode(css), let quoted = String(data: literal, encoding: .utf8) else {
            return nil
        }
        return """
        (function () {
          var id = "pt-font-\(font.id)";
          if (document.getElementById(id)) { return; }
          var style = document.createElement("style");
          style.id = id;
          style.textContent = \(quoted);
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    // MARK: - Files and Core Text

    private func saveIndex() {
        guard let data = try? JSONEncoder().encode(fonts) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    /// The fonts the last launch listed, with the ones whose file has gone left out.
    private static func readIndex(beside folder: URL) -> [CustomFont] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("fonts.json")),
              let kept = try? JSONDecoder().decode([CustomFont].self, from: data)
        else { return [] }
        return kept.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.fileName).path) }
    }

    /// The family a font file declares, nil when it isn't a font at all.
    private static func family(of url: URL) -> String? {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let first = descriptors.first,
              let family = CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String,
              !family.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return family
    }

    /// Hands the font to Core Text. Already registered — a font this app registered before — is not a problem.
    private static func register(_ url: URL) throws {
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return }
        let code = error.map { CFErrorGetCode($0.takeRetainedValue()) }
        guard code != CTFontManagerError.alreadyRegistered.rawValue else { return }
        throw Problem.unreadable
    }

    /// A family name as CSS can quote it.
    private static func cssFamily(_ family: String) -> String {
        family.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
    }
}

/// Settings → Reading and the reader's Reading sheet: the fonts the reader added, picked with a tap and swiped
/// away, and the way to add another from Files.
struct CustomFontsSection: View {
    /// The face in use — a font picked here becomes the chosen one.
    @Binding var font: ReaderSettings.FontChoice

    private let fonts = CustomFonts.shared
    @State private var problem: String?

    var body: some View {
        Section {
            ForEach(fonts.fonts) { one in
                row(one)
            }
            Button { FontFilePicker.shared.present { take($0) } } label: {
                Label("Add a Font…", systemImage: "plus")
            }
        } header: {
            Text("Your Fonts")
        } footer: {
            Text(fonts.fonts.isEmpty
                 ? "A .ttf or .otf from Files can be read in."
                 : "Swipe a font to remove it.")
        }
        .alert("The font wasn’t added", isPresented: showingProblem) {
            Button("OK", role: .cancel) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private func row(_ one: CustomFont) -> some View {
        Button {
            font = .custom(one.family)
        } label: {
            HStack {
                Text(one.family).foregroundStyle(.primary)
                Spacer(minLength: 8)
                if font == .custom(one.family) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.ptAccent)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { remove(one) } label: {
                Label("Remove", systemImage: "trash")
            }
        }
        .accessibilityAddTraits(font == .custom(one.family) ? .isSelected : [])
    }

    private var showingProblem: Binding<Bool> {
        Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    }

    /// The book already reading goes back to the built-in faces before the font goes.
    private func remove(_ one: CustomFont) {
        if font == .custom(one.family) { font = .book }
        fonts.remove(one)
    }

    private func take(_ url: URL) {
        do {
            font = .custom(try fonts.add(from: url).family)
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Picking a font in Files for Add a Font…: iOS's own document picker, put up over whatever is on screen, one font at
/// a time. It was SwiftUI's `.fileImporter` hung off the Your Fonts section — which SwiftUI repeats on each of the
/// section's rows, and on iOS 26 a file tapped in a picker put up that way never came back (the backup's Restore,
/// `BackupFilePicker`). The font comes back as a copy in the app's temporary folder, which needs no right to the file
/// where it sits; `CustomFonts.add` keeps its own copy, and this one goes once it is read.
@MainActor
final class FontFilePicker: NSObject, UIDocumentPickerDelegate {
    static let shared = FontFilePicker()
    private var picked: ((URL) -> Void)?

    /// Puts the picker up over the screen showing now (Settings, or the reader's Reading sheet). `picked` gets the copy
    /// of the font chosen once the picker has gone — so a font that can't be read has the screen for its alert — and
    /// is not called if the picker is cancelled.
    func present(_ picked: @escaping (URL) -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.first { $0.activationState == .foregroundActive }?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        guard let top else {
            Log.error("fonts", "no screen to put the font picker up over")
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.font], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        self.picked = picked
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let done = picked
        picked = nil
        guard let url = urls.first else { return }
        Task { @MainActor in
            // the picker takes itself down after a pick; an alert asked for before it has gone is not shown
            for _ in 0 ..< 40 where controller.presentingViewController != nil {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            done?(url)
            Self.discard(url)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        picked = nil
    }

    /// Removes the copy the picker made — only ever a file in the app's own temporary folder, never the font in Files.
    private static func discard(_ url: URL) {
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
        guard url.resolvingSymlinksInPath().path.hasPrefix(temporary) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
