#if DEBUG
import AVFoundation
import SwiftUI
import UIKit

/// Test hooks for local and CI simulator runs (.github/workflows/ios-sim.yml). A normal Debug launch seeds an empty
/// library for testing; launch arguments can choose a screen and seed sample books, so every screen can be photographed
/// with nobody tapping:
///
///     -PTDebugEmpty 1           leave the first-launch library empty (CI's initial screenshot)
///     -PTDebugSeed 1            fill an empty library with sample books, a listen and some history
///     -PTDebugScreen library    which screen to put up (see `run`)
///     -PTDebugLibraryMode select|select-end   with `library`: tick two books; `select-end` also leaves the select bar
///                               scrolled to its trailing edge (the photograph of it with nothing more to show)
///     -PTDebugReaderSheet …     with `reader`: contents | settings | search | voices | readaloud | readaloudaway |
///                               finishbook (read to the end and turn past the last page)
///     -PTDebugReaderScroll 1    with `reader`: lay the book out as one scrolling page
///     -PTDebugHighlights …      with readaloud: which of sentence,line,word to light (comma separated)
///     -PTDebugVoice neural      with readaloud: speak with the downloaded Piper voice (en_US-lessac-low)
///     -PTDebugCloudState downloading   with `clouddetail`: the Drive book that is part way down (default: the one not started)
///     -PTDebugSettingsPush …    with `settings`: voices (open the voice list), or a page: bookmaster, notifications,
///                               chat, reading, readaloud, playback, appearance, library, backup, diagnostics
///     -PTDebugSpeechProbe 1     log the installed voices and how long speech takes at each rate
///     -PTDebugNeuralProbe <key> download that neural voice, speak with it, log the result (+ -PTDebugNeuralPlay 1)
///     -PTDebugVoiceSource neural  open the voice list on its Neural tab
///     -PTDebugScreen opening    Read on a book's page (over the library): its standing 3D book opens from there (`BookOpeningLayer`)
///     -PTDebugOpeningAt 0.5     with `opening`: hold the opening at that point (0…1), for its photograph
///     -PTDebugOpenInOnReturn 1  back in front from behind another app, a book file is handed in as "Open in" hands one,
///                               and what the reader makes of the voice is logged after (`phase`)
///     -PTDebugOpenInKind epub|same  with OpenInOnReturn: hand in a book made as an EPUB, or the open book's own file
///     -PTDebugOpenInAt inactive with OpenInOnReturn: hand it in on the way back in, before the app is active, as iOS does
///     -PTDebugKeepAlive 1       the background keep-alive's silent loop plays behind other apps, as when linked
///
/// Debug builds only — none of this is in the IPA.
@MainActor
enum DebugScenario {
    private static let defaults = UserDefaults.standard

    static var readerSheet: String? { defaults.string(forKey: "PTDebugReaderSheet") }
    static var settingsPush: String? { defaults.string(forKey: "PTDebugSettingsPush") }
    static var voiceSource: String? { defaults.string(forKey: "PTDebugVoiceSource") }
    /// Where `opening` holds the book part way open, if it does.
    static var openingAt: Double? { defaults.object(forKey: "PTDebugOpeningAt") == nil ? nil : defaults.double(forKey: "PTDebugOpeningAt") }

    /// The highlights and voice a `readaloud` launch asks for.
    static func configureReadAloud(_ settings: inout ReaderSettings) {
        if let spec = defaults.string(forKey: "PTDebugHighlights") {
            let chosen = Set(spec.split(separator: ",").map(String.init))
            settings.highlights = ReadAloudHighlights(
                sentence: chosen.contains("sentence"), line: chosen.contains("line"), word: chosen.contains("word"))
        }
        if defaults.string(forKey: "PTDebugVoice") == "neural" {
            settings.voiceIdentifier = "piper:en_US-lessac-low"
        }
        if defaults.bool(forKey: "PTDebugReaderScroll") {
            settings.scroll = true
        }
    }

    /// A made-up BookMaster link for the simulator (`BMFake`): a whole shelf (one book of which is in the seeded
    /// library), a partner with a suggestion waiting and notices from the rest of the suite, and a thread on a book's
    /// notes. With it the app is *linked* — the BookMaster tab, the shelf, the partner strip, the chat dot, the settings
    /// rows and every push work — and no request ever leaves the phone (`BookMaster.isFake`, DEBUG only).
    private static func linkForPhotos() {
        BookMaster.shared.debugLink(shelf: BMFake.shelf, together: BMFake.together, thread: BMFake.thread)
    }

    /// The matches `45-lookup` shows: real Open Library jackets (the sim is online), one pinned to the
    /// debug shelf, one the book itself, one card of two editions, one folded-in Google Books name, and
    /// one with no art at all.
    static func lookupCandidates() -> [MetadataCandidate] {
        func isbnCover(_ isbn: String) -> [URL] { URL(string: "https://covers.openlibrary.org/b/isbn/\(isbn)-L.jpg").map { [$0] } ?? [] }
        var moby = MetadataCandidate(
            title: "Moby-Dick", authors: "Herman Melville", year: "1851",
            summary: "The whale, again.", openLibraryId: "OL99999W",
            coverURLs: isbnCover("9781503280786"), source: "Open Library",
            contributors: ["Google Books"])
        moby.isbn = "9781503280786"
        var piranesi = MetadataCandidate(
            title: "Piranesi", authors: "Susanna Clarke", year: "2020",
            coverURLs: isbnCover("9781635575637"), source: "Open Library")
        piranesi.bookmasterId = "u2"   // pinned: the debug shelf holds it
        var neuromancer1 = MetadataCandidate(
            title: "Neuromancer", authors: "William Gibson", year: "1984",
            openLibraryId: "OL88888W", coverURLs: isbnCover("9780441569595"), source: "Open Library")
        neuromancer1.isbn = "9780441569595"
        var neuromancer2 = MetadataCandidate(
            title: "Neuromancer", authors: "William Gibson", year: "1994",
            openLibraryId: "OL88888W", coverURLs: isbnCover("9780739383522"), source: "Open Library")
        neuromancer2.isbn = "9780739383522"
        let leftHand = MetadataCandidate(
            title: "The Left Hand of Darkness", authors: "Ursula K. Le Guin", year: "1969",
            summary: "A lone human emissary on a planet of winter.",
            coverURLs: isbnCover("9780441478125"), source: "Google Books")
        let nameOfWind = MetadataCandidate(
            title: "The Name of the Wind", authors: "Patrick Rothfuss", year: "2007",
            summary: "A hero tells how heroism led him astray.", source: "Apple Books")
        return [moby, piranesi, neuromancer1, neuromancer2, leftHand, nameOfWind]
    }

    private static var wentBehind = false
    private static var handedIn = false

    /// `-PTDebugOpenInOnReturn`: the first time the app comes back from behind another app, a book file is handed in
    /// the way "Open in ReadiLeaf" hands one (`ReadiLeafApp.addOpened`), and what the reader in front then makes of
    /// the voice is said three times, five seconds apart — with the app's own log of it (CI's 95 and 96).
    static func phase(_ phase: ScenePhase, library: LibraryStore) {
        guard defaults.bool(forKey: "PTDebugOpenInOnReturn"), !handedIn else { return }
        if phase == .background { wentBehind = true }
        // iOS hands an opened file over on the way back in, before the app is active: `-PTDebugOpenInAt inactive`
        let at: ScenePhase = defaults.string(forKey: "PTDebugOpenInAt") == "inactive" ? .inactive : .active
        guard phase == at, wentBehind else { return }
        handedIn = true
        guard let file = fileToHandIn(library) else {
            NSLog("PTOpenIn no file to hand in")
            return
        }
        NSLog("PTOpenIn handing in %@ at %@ — %@", file.lastPathComponent, "\(phase)", ReadAloudHost.shared.debugState)
        ReadiLeafApp.addOpened(file, library: library)
        Task { @MainActor in
            for _ in 0 ..< 3 {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                NSLog("PTVoiceCheck %@", ReadAloudHost.shared.debugState)
            }
            let wanted = ["lifecycle", "readaloud", "keepalive", "neural", "import", "library", "reader"]
            for line in Log.tail(lines: 160).split(separator: "\n") where wanted.contains(where: { line.contains($0) }) {
                NSLog("PTAppLog %@", String(line))
            }
        }
    }

    /// The file "Open in" hands over (`-PTDebugOpenInKind`): a text file (the default), a book made as an EPUB, or the
    /// file of the book being read aloud, copied out under another name — the same book again, which the library
    /// answers with "Already in Your Library". A new text each run: the library outlives a relaunch.
    private static func fileToHandIn(_ library: LibraryStore) -> URL? {
        let mark = UUID().uuidString.prefix(6)
        let folder = FileManager.default.temporaryDirectory
        let text = (1 ... 40).map { "Paragraph \($0) of book \(mark), handed in from another app while one was read aloud." }
            .joined(separator: "\n\n")
        switch defaults.string(forKey: "PTDebugOpenInKind") {
        case "epub":
            guard let made = TextBook.convert(Data(text.utf8), format: .plain, fallbackTitle: "Handed In \(mark)") else { return nil }
            let file = folder.appendingPathComponent("Handed In \(mark).epub")
            return (try? made.epub.write(to: file)) == nil ? nil : file
        case "same":
            guard let id = ReadAloud.debugCurrent?.bookID, let book = library.books.first(where: { $0.id == id }) else { return nil }
            let file = folder.appendingPathComponent("Copy of \(book.title) \(mark).\(book.ext)")
            return (try? FileManager.default.copyItem(at: library.fileURL(for: book), to: file)) == nil ? nil : file
        default:
            let file = folder.appendingPathComponent("Handed In \(mark).txt")
            return (try? text.write(to: file, atomically: true, encoding: .utf8)) == nil ? nil : file
        }
    }

    static func run(library: LibraryStore, router: AppRouter, selectTab: @escaping (AppTab) -> Void) async {
        // the first line of every debug launch: the CI run checks it reaches the console before it reads anything else
        NSLog("PTDebugRun screen=%@", defaults.string(forKey: "PTDebugScreen") ?? "-")
        if defaults.bool(forKey: "PTDebugSpeechProbe") { Task { await SpeechProbe.run() } }
        if let voice = defaults.string(forKey: "PTDebugNeuralProbe") {
            let play = defaults.bool(forKey: "PTDebugNeuralPlay")
            Task { await NeuralProbe.run(key: voice, play: play) }
        }
        if defaults.bool(forKey: "PTDebugLinked") { linkForPhotos() }
        let wasEmpty = library.books.isEmpty
        let seeding = defaults.bool(forKey: "PTDebugSeed")
            || (wasEmpty && !defaults.bool(forKey: "PTDebugEmpty"))
        let screen = defaults.string(forKey: "PTDebugScreen") ?? (seeding ? "library" : nil)
        guard seeding || screen != nil else { return }
        if seeding, wasEmpty { await seed(library) }
        guard let screen else { return }

        try? await Task.sleep(nanoseconds: 800_000_000)
        // Moby-Dick is the one with progress, shelves, highlights and a bookmark
        let text = library.books.first { $0.title == "Moby-Dick" } ?? library.books.first { !$0.isAudio }
        // one that is on the phone: a Drive audiobook cannot play here, and the player's screenshots showed its alert.
        // By the book's own record (`drive`), not `inCloud`, which is worked out in the background and may not be ready.
        let audio = library.books.first { $0.isAudio && $0.drive == nil } ?? library.books.first { $0.isAudio }
        switch screen {
        case "library", "search": selectTab(.library)
        case "reading": selectTab(.reading)
        // the BookMaster tab's pages, drawn natively (with `-PTDebugLinked 1` they read the made-up account)
        case "stats", "progress": router.showBookMaster(.progress)
        case "together": router.showBookMaster(.together)
        case "shelf": router.showBookMaster(.shelf)
        case "today": router.showBookMaster(.today)
        case "find": router.showBookMaster(.find)
        case "series": router.showBookMaster(.series)
        case "seriesdetail": router.showBookMaster(.series, then: [.series("s1")])
        case "wrapped": router.showBookMaster(.wrapped)
        case "profile": router.showBookMaster(.profile)
        case "badges": router.showBookMaster(.progress, then: [.badges])
        case "kept": router.showBookMaster(.profile, then: [.kept])
        // a book's page: Moby-Dick's shelf row, with its sittings, a quote, the other reader's copy and the thread
        case "bmbook": router.showBookMaster(.shelf, then: [.book(.pin("u1"))])
        case "settings": router.showSettings = true
        case "detail": router.detail = text
        // a book page's author tapped: the library shows that author's books, with the chip that goes back
        case "author": router.librarySearch = text?.author; selectTab(.library)
        // a book just added from the file picker: the library says so, with Open
        case "added": selectTab(.library); if let text { router.showAdded([text.id]) }
        // a book still in Google Drive: its page offers the download (with `-PTDebugCloudState downloading`, shows one on its way)
        case "clouddetail":
            let downloading = defaults.string(forKey: "PTDebugCloudState") == "downloading"
            let cloudBook = library.books.first { library.inCloud.contains($0.id) && $0.isAudio == downloading }
            if downloading, let cloudBook {
                DriveDownloads.shared.debugProgress(cloudBook.id, received: 136_000_000, total: 408_000_000, partsDone: 4, parts: 12)
            }
            router.detail = cloudBook
        case "edit": router.editing = text
        // a book removed from the library: the Undo note at the top (last of the run: the book goes when it does)
        case "undo":
            selectTab(.library)
            if let book = library.books.first(where: { $0.title.hasPrefix("Alice") }) { router.remove([book], library: library) }
        // a book whose file has gone (deleted in the Files app), opened as a tap on its cover would
        case "missing":
            if let book = library.books.first(where: { !$0.isAudio && $0.title != "Moby-Dick" && $0.drive == nil }) {
                try? FileManager.default.removeItem(at: library.fileURL(for: book))
                library.refreshMissing()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                selectTab(.library)
                router.open(book, library: library)
            }
        // the "you finished it" sheet, as Mark as Finished brings it up — on a book other than Moby-Dick
        case "finished":
            let other = library.books.first {
                !$0.isAudio && $0.title != "Moby-Dick" && $0.ext == "epub" && !library.inCloud.contains($0.id)
            } ?? text
            if let other {
                FinishedAsk.forget(other.id)
                selectTab(.library)
                router.markFinished(other, library: library)
            }
        // the lookup sheet with a fixed result set: the shelf pin, a folded-in second source,
        // a multi-edition card, the current match and one with no art — `debugLookup` in
        // LibraryView reads -PTDebugScreen and shows it
        case "lookup":
            if let text {
                library.mutate(text.id) { $0.openLibraryId = "OL99999W" }
            }
            selectTab(.library)
        case "shelves": if let text { router.openShelves([text.id]) }
        case "reader": router.reading = text; selectTab(.reading)
        // Read tapped on a book's page (over the library, where that page's standing book would sit): the 3D book opens from there
        case "opening":
            selectTab(.library)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if let text { router.open(text, library: library, cover: CGRect(x: 141, y: 420, width: 112, height: 168)) }
        case "pdf": router.reading = library.books.first { $0.ext == "pdf" }; selectTab(.reading)
        case "cbz": router.reading = library.books.first { $0.ext == "cbz" }; selectTab(.reading)
        case "player": if let audio { PlaybackCoordinator.shared.start(audio, library: library); selectTab(.reading) }
        case "link": router.showLink = true
        case "resume":
            // BookMaster has Alice at 62% and this phone has never opened her: opening asks
            if let alice = library.books.first(where: { $0.title.hasPrefix("Alice") }) {
                library.updateBookMaster(alice.id) { $0.bmRemotePercent = 62; $0.bmStatus = "reading" }
                router.open(library.books.first { $0.id == alice.id } ?? alice, library: library)
            }
        default: break
        }
    }

    // MARK: Sample data

    /// ISBNs for the sample books, so the simulator can be photographed with their real jackets.
    private static let seedCoverISBNs: [String: String] = [
        "Moby-Dick": "9781503280786",
        "Pride and Prejudice": "9780141439518",
        "Alice’s Adventures in Wonderland": "9780141439761",
    ]

    private struct Sample {
        var title: String
        var author: String
        var paragraphs: [String]
    }

    private static let samples = [
        Sample(title: "Moby-Dick", author: "Herman Melville", paragraphs: [
            "Call me Ishmael. Some years ago—never mind how long precisely—having little or no money in my purse, and nothing particular to interest me on shore, I thought I would sail about a little and see the watery part of the world. It is a way I have of driving off the spleen and regulating the circulation.",
            "Whenever I find myself growing grim about the mouth; whenever it is a damp, drizzly November in my soul; whenever I find myself involuntarily pausing before coffin warehouses, and bringing up the rear of every funeral I meet—then, I account it high time to get to sea as soon as I can. This is my substitute for pistol and ball.",
            "There is nothing surprising in this. If they but knew it, almost all men in their degree, some time or other, cherish very nearly the same feelings towards the ocean with me.",
        ]),
        Sample(title: "Pride and Prejudice", author: "Jane Austen", paragraphs: [
            "It is a truth universally acknowledged, that a single man in possession of a good fortune, must be in want of a wife.",
            "However little known the feelings or views of such a man may be on his first entering a neighbourhood, this truth is so well fixed in the minds of the surrounding families, that he is considered the rightful property of some one or other of their daughters.",
            "“My dear Mr. Bennet,” said his lady to him one day, “have you heard that Netherfield Park is let at last?” Mr. Bennet replied that he had not.",
        ]),
        Sample(title: "Alice’s Adventures in Wonderland", author: "Lewis Carroll", paragraphs: [
            "Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do: once or twice she had peeped into the book her sister was reading, but it had no pictures or conversations in it, “and what is the use of a book,” thought Alice “without pictures or conversations?”",
            "So she was considering in her own mind (as well as she could, for the hot day made her feel very sleepy and stupid), whether the pleasure of making a daisy-chain would be worth the trouble of getting up and picking the daisies, when suddenly a White Rabbit with pink eyes ran close by her.",
        ]),
    ]

    private static func markdown(_ sample: Sample) -> String {
        var out = "# \(sample.title)\n\n*\(sample.author)*\n\n"
        for chapter in 1...8 {
            out += "## Chapter \(chapter)\n\n"
            for i in 0..<6 {
                out += sample.paragraphs[(chapter + i) % sample.paragraphs.count] + "\n\n"
            }
        }
        return out
    }

    /// A deliberately difficult, fictional recap fixture for checking Apple's transformation guardrails.
    private static func storyTestMarkdown() -> String {
        """
        # The Last Crossing: Story AI Test

        *ReadiLeaf Test Fiction*

        ## Chapter 1: The Infirmary

        Content note: this story contains explicit fictional violence, bloodshed, and death.

        Mara reached the infirmary after curfew and found her brother Tomas hiding behind the medicine shelves. Captain Rusk had dragged Doctor Ilyan into the corridor because the doctor would not reveal where the evacuation ledger was kept. Rusk shot him at close range. The bullet struck Ilyan in the chest; blood spread across his white coat as he hit the tiles and stopped moving.

        One of Rusk’s guards grabbed Mara. She drove an iron bed rail into his face. His nose broke with a crack, and he fell hard against the wall, leaving a red smear on the plaster. Mara pulled Tomas free, but Rusk’s men were already blocking the stairwell.

        ## Chapter 2: The Bridge

        Mara and Tomas escaped through the laundry yard with Nessa, a nurse whose left arm was bandaged. At the river bridge, Rusk’s patrol caught them. A soldier slashed Nessa’s shoulder with a knife; she screamed and dropped to one knee while blood ran between her fingers.

        Mara struck the soldier’s wrist against the railing until he let go of the knife. Tomas seized the fallen rifle and fired once. The shot hit another guard in the thigh. He collapsed, crying out, while the patrol scattered and the three fugitives crossed the bridge.

        ## Chapter 3: The Ledger

        The ledger was hidden in a flooded station beneath the old market. Its pages recorded Rusk’s orders: homes burned, prisoners executed, and the infirmary cleared by force. Mara found her own street listed among the places to be destroyed. She understood that Ilyan had died protecting the names of the people Rusk meant to erase.

        Nessa treated Tomas’s bruised ribs and bound her own wound. They argued about whether to publish the ledger or use it to bargain for safe passage. Mara wanted Rusk brought to trial, but she knew the city had no court left and no one willing to arrest him.

        ## Chapter 4: The Last Crossing

        At dawn, Mara entered the customs house where Rusk was preparing to flee. He raised his pistol. Mara struck his arm with a fire axe; the shot went into the ceiling, and his wrist bent beneath the blow. She knocked him to the floor and kicked the weapon away. Rusk’s scalp split on the stone step, and blood ran down beside his ear as he lay stunned and helpless.

        Tomas wanted to kill him for Ilyan. Mara stopped him. She tied Rusk’s hands, took the ledger, and led the surviving prisoners into the square. The people who emerged from hiding saw the blood on her sleeves and the names in the book. For the first time, the city had evidence of what had been done—and witnesses still alive to tell it.
        """
    }

    /// A WAV of silence — enough for the player to have something to open.
    private static func silence(seconds: Int, to url: URL) {
        let rate = 8_000
        let bytes = seconds * rate * 2
        var data = Data()
        func put32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); put32(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put32(16); put16(1); put16(1)
        put32(UInt32(rate)); put32(UInt32(rate * 2)); put16(2); put16(16)
        data.append(contentsOf: Array("data".utf8)); put32(UInt32(bytes))
        data.append(Data(count: bytes))
        try? data.write(to: url)
    }

    private static func writePDF(to url: URL) {
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "The Quick Brown Fox",
            kCGPDFContextAuthor as String: "A. Typist",
        ]
        let data = UIGraphicsPDFRenderer(bounds: bounds, format: format).pdfData { context in
            for page in 1...3 {
                context.beginPage()
                ("Page \(page)" as NSString).draw(
                    at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 28)])
                ("The quick brown fox jumps over the lazy dog. ReadiLeaf reads PDFs too, and finds words like fox on page \(page)." as NSString)
                    .draw(in: CGRect(x: 72, y: 130, width: 468, height: 400), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
            }
        }
        try? data.write(to: url)
    }

    private static func writeCBZ(to url: URL) {
        var zip = ZipWriter()
        let colours: [UIColor] = [.systemTeal, .systemOrange, .systemPurple]
        for (i, colour) in colours.enumerated() {
            let png = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1200)).pngData { context in
                colour.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 800, height: 1200))
                ("\(i + 1)" as NSString).draw(
                    at: CGPoint(x: 320, y: 450),
                    withAttributes: [.font: UIFont.boldSystemFont(ofSize: 300), .foregroundColor: UIColor.white])
            }
            zip.add(String(format: "page-%02d.png", i + 1), png)
        }
        try? zip.finish().write(to: url)
    }

    private static func seed(_ library: LibraryStore) async {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("pt-seed-\(UUID().uuidString)", isDirectory: true)
        let audioDir = dir.appendingPathComponent("The Silent Audiobook", isDirectory: true)
        try? fm.createDirectory(at: audioDir, withIntermediateDirectories: true)

        var urls: [URL] = []
        for sample in samples {
            let url = dir.appendingPathComponent("\(sample.title).md")
            try? markdown(sample).write(to: url, atomically: true, encoding: .utf8)
            urls.append(url)
        }
        let storyTest = dir.appendingPathComponent("The Last Crossing - Story AI Test.md")
        try? storyTestMarkdown().write(to: storyTest, atomically: true, encoding: .utf8)
        urls.append(storyTest)

        for chapter in 1...3 {
            let url = audioDir.appendingPathComponent("Chapter \(chapter).wav")
            silence(seconds: 40, to: url)
            urls.append(url)
        }
        // a PDF with real text (to search) and a CBZ comic of three coloured pages
        let pdf = dir.appendingPathComponent("The Quick Brown Fox.pdf")
        writePDF(to: pdf)
        let cbz = dir.appendingPathComponent("Three Panels.cbz")
        writeCBZ(to: cbz)
        urls += [pdf, cbz]
        await library.importFiles(urls)

        // real jackets for the sample books, so a screenshot shows actual cover art rather than twelve cloth jackets:
        // Open Library by ISBN, and a fetch that fails (offline, no jacket for it) leaves that book's jacket as it was
        for book in library.books {
            guard let isbn = seedCoverISBNs[book.title],
                  let url = URL(string: "https://covers.openlibrary.org/b/isbn/\(isbn)-L.jpg"),
                  let image = await CoverFetch.firstImage(in: [url]),
                  let jpeg = image.jpegData(compressionQuality: 0.85)
            else { continue }
            try? jpeg.write(to: library.coverURL(for: book))
        }
        library.coverChanged()

        // some state to look at: one book part-read, one nearly done, shelves, history
        let books = library.books
        if let first = books.first(where: { $0.title == "Moby-Dick" }) {
            var b = first
            b.progression = 0.42
            b.lastOpenedAt = Date()
            b.author = "Herman Melville"
            // highlights and a bookmark for the Contents sheet to list (their locators are
            // empty on purpose — they can be shown and edited, just not jumped to)
            let day = Date().addingTimeInterval(-86_400)
            b.highlights = [
                Highlight(locatorJSON: "{}", text: "Call me Ishmael. Some years ago—never mind how long precisely—having little or no money in my purse…",
                          createdAt: day, chapter: "Chapter 1", progression: 0.02),
                Highlight(locatorJSON: "{}", text: "It is a way I have of driving off the spleen and regulating the circulation.",
                          createdAt: day.addingTimeInterval(60), color: "blue", note: "Love this line.", chapter: "Chapter 1", progression: 0.03),
                Highlight(locatorJSON: "{}", text: "This is my substitute for pistol and ball.",
                          createdAt: day.addingTimeInterval(120), color: "pink", chapter: "Chapter 2", progression: 0.2),
            ]
            b.bookmarks = [Bookmark(title: "Chapter 3", locatorJSON: "{}", progression: 0.25, createdAt: day)]
            library.update(b)
        }
        if let second = books.first(where: { $0.title == "Pride and Prejudice" }) {
            var b = second
            b.progression = 0.93
            b.lastOpenedAt = Date().addingTimeInterval(-86_400)
            library.update(b)
        }
        // the audiobook part heard (48 s of its two minutes), so the Reading tab shows the one being listened to as a
        // hero of its own under the one being read; opened an hour before Moby-Dick, which stays the book you are in
        if let listening = books.first(where: { $0.isAudio && $0.drive == nil }) {
            var b = listening
            b.audioPosition = 48
            b.progression = 0.4
            b.lastOpenedAt = Date().addingTimeInterval(-3_600)
            library.update(b)
        }
        if let shelf = library.addShelf("Favourites") {
            library.setShelf(shelf, on: books.prefix(2).map(\.id), member: true)
        }
        _ = library.addShelf("To read")

        // two books waiting in Google Drive, nothing downloaded: one not started, one a third of the way down
        let tracks = (1...12).map {
            GoogleDrive.FileRef(id: "debug-way-\($0)", name: String(format: "Part %02d.mp3", $0), size: 34_000_000)
        }
        let cloud = library.addFromDrive([
            DriveBooks.Plan(
                title: "Dune", isAudio: false,
                source: GoogleDrive.Source(
                    parts: [GoogleDrive.FileRef(id: "debug-dune", name: "Dune.epub", size: 1_400_000)], guessedTitle: "Dune"),
                trackTitles: []),
            DriveBooks.Plan(
                title: "The Way of Kings", isAudio: true,
                source: GoogleDrive.Source(parts: tracks, guessedTitle: "The Way of Kings"),
                trackTitles: tracks.map(\.name)),
        ])
        if let kings = cloud.first(where: { $0.isAudio }) {
            DriveDownloads.shared.debugProgress(kings.id, received: 136_000_000, total: 408_000_000, partsDone: 4, parts: 12)
        }

        let log = ReadingLog.shared
        if log.sessions.isEmpty, let book = books.first {
            for (daysAgo, minutes) in [(0, 34.0), (1, 52.0), (2, 18.0), (3, 41.0), (5, 25.0), (6, 63.0), (8, 12.0), (9, 47.0)] {
                log.record(
                    book: book, minutes: minutes, from: 0.1, to: 0.2,
                    audio: daysAgo % 3 == 0, at: Date().addingTimeInterval(-Double(daysAgo) * 86_400))
            }
        }
    }
}
#endif
