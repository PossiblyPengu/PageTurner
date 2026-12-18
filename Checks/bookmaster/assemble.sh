#!/bin/sh
# Copy the app's real UIKit-free sources into the check's target, with the few
# changes Linux needs. Run again after changing any source it lists.
#
# Every file copied here is generated, never committed: it is written into
# `Sources/bmcheck/generated/`, which git ignores, so no copy in the repository
# can go stale behind the app source it came from. The checks written by hand
# live in `Sources/bmcheck/` beside it.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$HERE/../../ReadiLeaf"
OUT="$HERE/Sources/bmcheck/generated"
mkdir -p "$OUT"
cp "$SRC/BookMaster/BookMasterModels.swift" "$OUT/BookMasterModels.swift"
cp "$SRC/BookMaster/BookMasterShelf.swift" "$OUT/BookMasterShelf.swift"
cp "$SRC/BookMaster/BookMasterLinkURL.swift" "$OUT/BookMasterLinkURL.swift"
cp "$SRC/BookMaster/BMSuite.swift" "$OUT/BMSuite.swift"
cp "$SRC/BookMaster/BMChat.swift" "$OUT/BMChat.swift"
cp "$SRC/Drive/DriveCore.swift" "$OUT/DriveCore.swift"
cp "$SRC/Drive/DriveBooks.swift" "$OUT/DriveBooks.swift"
cp "$SRC/BookMaster/BMChatButton.swift" "$OUT/BMChatButton.swift"
cp "$SRC/BookMaster/BMWebApps.swift" "$OUT/BMWebApps.swift"
cp "$SRC/BookMaster/BMNative.swift" "$OUT/BMNative.swift"
cp "$SRC/BookMaster/BookMasterPages.swift" "$OUT/BookMasterPages.swift"
cp "$SRC/BookMaster/BMCatalogueEdit.swift" "$OUT/BMCatalogueEdit.swift"
cp "$SRC/BookMaster/BMDeepLink.swift" "$OUT/BMDeepLink.swift"
cp "$SRC/Import/TextBook.swift" "$OUT/TextBook.swift"
cp "$SRC/Import/FB2Book.swift" "$OUT/FB2Book.swift"
cp "$SRC/Import/PDFText.swift" "$OUT/PDFText.swift"
cp "$SRC/Import/ZipWriter.swift" "$OUT/ZipWriter.swift"
cp "$SRC/Library/BookText.swift" "$OUT/BookText.swift"
cp "$SRC/Library/ImportQueue.swift" "$OUT/ImportQueue.swift"
cp "$SRC/Library/BookJacket.swift" "$OUT/BookJacket.swift"
cp "$SRC/Library/DuplicateRule.swift" "$OUT/DuplicateRule.swift"
cp "$SRC/Library/DriveMerge.swift" "$OUT/DriveMerge.swift"
cp "$SRC/Library/ImportDuplicate.swift" "$OUT/ImportDuplicate.swift"
cp "$SRC/Library/ImportReport.swift" "$OUT/ImportReport.swift"
cp "$SRC/Library/FileIdentity.swift" "$OUT/FileIdentity.swift"
cp "$SRC/Library/LibrarySearch.swift" "$OUT/LibrarySearch.swift"
cp "$SRC/Library/LibrarySearchCache.swift" "$OUT/LibrarySearchCache.swift"
cp "$SRC/BookMaster/BMFake.swift" "$OUT/BMFake.swift"
cp "$SRC/Library/HeldFiles.swift" "$OUT/HeldFiles.swift"
cp "$SRC/Reader/NarrationProgress.swift" "$OUT/NarrationProgress.swift"
cp "$SRC/Library/BackupFiles.swift" "$OUT/BackupFiles.swift"
cp "$SRC/Library/ResumeOffer.swift" "$OUT/ResumeOffer.swift"
cp "$SRC/Audio/AudioChapter.swift" "$OUT/AudioChapter.swift"
cp "$SRC/Audio/AudioStartAt.swift" "$OUT/AudioStartAt.swift"
cp "$SRC/Audio/AudioStartup.swift" "$OUT/AudioStartup.swift"
cp "$SRC/Audio/AudioRecovery.swift" "$OUT/AudioRecovery.swift"
cp "$SRC/Audio/PlaybackProgress.swift" "$OUT/PlaybackProgress.swift"
cp "$SRC/Audio/AudioFocus.swift" "$OUT/AudioFocus.swift"
cp "$SRC/Audio/NowPlayingBar.swift" "$OUT/NowPlayingBar.swift"
cp "$SRC/Audio/SleepTiming.swift" "$OUT/SleepTiming.swift"
cp "$SRC/Audio/PlayerPour.swift" "$OUT/PlayerPour.swift"
cp "$SRC/Audio/AudioQueueOrder.swift" "$OUT/AudioQueueOrder.swift"
cp "$SRC/Design/CoverFit.swift" "$OUT/CoverFit.swift"
cp "$SRC/Design/ProminentColour.swift" "$OUT/ProminentColour.swift"
cp "$SRC/App/DockRules.swift" "$OUT/DockRules.swift"
cp "$SRC/App/DockLayout.swift" "$OUT/DockLayout.swift"
cp "$SRC/Reader/JumpHistory.swift" "$OUT/JumpHistory.swift"
cp "$SRC/Reader/SpeechVoices.swift" "$OUT/SpeechVoices.swift"
cp "$SRC/Reader/SpeechText.swift" "$OUT/SpeechText.swift"
cp "$SRC/Reader/Pronunciations.swift" "$OUT/Pronunciations.swift"
cp "$SRC/Reader/ReadingSpan.swift" "$OUT/ReadingSpan.swift"
cp "$SRC/Reader/PageNumbers.swift" "$OUT/PageNumbers.swift"
cp "$SRC/Reader/SpokenWords.swift" "$OUT/SpokenWords.swift"
cp "$SRC/Reader/SpokenMarkScript.swift" "$OUT/SpokenMarkScript.swift"
cp "$SRC/Reader/CSSSelectorRepair.swift" "$OUT/CSSSelectorRepair.swift"
cp "$SRC/Reader/NarrationLead.swift" "$OUT/NarrationLead.swift"
cp "$SRC/Reader/NarrationDim.swift" "$OUT/NarrationDim.swift"
cp "$SRC/Reader/NightLight.swift" "$OUT/NightLight.swift"
cp "$SRC/Neural/NeuralPace.swift" "$OUT/NeuralPace.swift"
cp "$SRC/Reader/ReadingPace.swift" "$OUT/ReadingPace.swift"
cp "$SRC/Reader/HandsFreePace.swift" "$OUT/HandsFreePace.swift"
cp "$SRC/Reader/StoryRecap.swift" "$OUT/StoryRecap.swift"
cp "$SRC/Reader/RecapFile.swift" "$OUT/RecapFile.swift"
cp "$SRC/Reader/BookEnding.swift" "$OUT/BookEnding.swift"
cp "$SRC/Reader/PageCurl.swift" "$OUT/PageCurl.swift"
cp "$SRC/Neural/PlayheadClock.swift" "$OUT/PlayheadClock.swift"
cp "$SRC/Reader/ReadAloudHighlights.swift" "$OUT/ReadAloudHighlights.swift"
cp "$SRC/Neural/NeuralVoiceCatalog.swift" "$OUT/NeuralVoiceCatalog.swift"
cp "$SRC/Neural/NeuralVoiceFormat.swift" "$OUT/NeuralVoiceFormat.swift"
cp "$SRC/Library/HighlightExport.swift" "$OUT/HighlightExport.swift"
cp "$SRC/Library/ReadingStats.swift" "$OUT/ReadingStats.swift"
cp "$SRC/Library/ReadingReminder.swift" "$OUT/ReadingReminder.swift"
cp "$SRC/Library/ReadingTimer.swift" "$OUT/ReadingTimer.swift"
cp "$SRC/Library/ReadingHistory.swift" "$OUT/ReadingHistory.swift"
cp "$SRC/Library/ReadingLogFile.swift" "$OUT/ReadingLogFile.swift"
cp "$SRC/Library/SpotlightSignature.swift" "$OUT/SpotlightSignature.swift"
cp "$SRC/Library/BulkStatus.swift" "$OUT/BulkStatus.swift"
cp "$SRC/Library/SelectBarEdge.swift" "$OUT/SelectBarEdge.swift"
cp "$SRC/Notifications/NotificationPlan.swift" "$OUT/NotificationPlan.swift"
cp "$SRC/Notifications/NoticeKind.swift" "$OUT/NoticeKind.swift"
cp "$SRC/Notifications/PushToken.swift" "$OUT/PushToken.swift"
cp "$SRC/Notifications/BMInbox.swift" "$OUT/BMInbox.swift"
cp "$SRC/Settings/AppPrefs.swift" "$OUT/AppPrefs.swift"
cp "$SRC/Settings/UpdateRule.swift" "$OUT/UpdateRule.swift"
cp "$SRC/Reader/ChapterTicks.swift" "$OUT/ChapterTicks.swift"
cp "$SRC/Library/AudioGrouping.swift" "$OUT/AudioGrouping.swift"
cp "$SRC/Library/CoverLinks.swift" "$OUT/CoverLinks.swift"
cp "$SRC/Library/CoverRule.swift" "$OUT/CoverRule.swift"
cp "$SRC/Library/PortraitCover.swift" "$OUT/PortraitCover.swift"
cp "$SRC/Library/CoverHistory.swift" "$OUT/CoverHistory.swift"
cp "$SRC/Library/BookSolid.swift" "$OUT/BookSolid.swift"
cp "$SRC/Library/BookLight.swift" "$OUT/BookLight.swift"
cp "$SRC/Library/BookOpening.swift" "$OUT/BookOpening.swift"
cp "$SRC/Library/BookMatching.swift" "$OUT/BookMatching.swift"
cp "$SRC/Library/BookRanking.swift" "$OUT/BookRanking.swift"
cp "$SRC/Library/HardcoverCore.swift" "$OUT/HardcoverCore.swift"
cp "$SRC/Library/CatalogueSearch.swift" "$OUT/CatalogueSearch.swift"
cp "$SRC/Library/AuthorNames.swift" "$OUT/AuthorNames.swift"
cp "$SRC/Library/OPDSFeed.swift" "$OUT/OPDSFeed.swift"
cp "$SRC/Library/LinkRule.swift" "$OUT/LinkRule.swift"
cp "$SRC/Library/AutoBackupPlan.swift" "$OUT/AutoBackupPlan.swift"
cp "$SRC/Library/BookSort.swift" "$OUT/BookSort.swift"
cp "$SRC/Library/SeriesShelf.swift" "$OUT/SeriesShelf.swift"
cp "$SRC/Library/WordStudy.swift" "$OUT/WordStudy.swift"
cp "$SRC/Library/Companion.swift" "$OUT/Companion.swift"
cp "$SRC/Audio/VoiceDSP.swift" "$OUT/VoiceDSP.swift"
python3 - "$SRC" "$OUT" <<'PY'
import sys
src, out = sys.argv[1], sys.argv[2]
s = open(f"{src}/BookMaster/BookMasterClient.swift").read()
# Linux keeps URLSession in FoundationNetworking; the bridge address comes from the environment
s = s.replace("import Foundation\nimport Observation", "import Foundation\n#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\nimport Observation", 1)
s = s.replace('static let bridge = URL(string: "https://readileaf.pages.dev/api/bookmaster")!',
              'static let bridge = URL(string: ProcessInfo.processInfo.environment["BM_BRIDGE"] ?? "https://readileaf.pages.dev/api/bookmaster")!', 1)
open(f"{out}/BookMasterClient.swift", "w").write(s)
# the real Book / Bookmark / Highlight types, without the app-only imports: everything above the library's own marker
t = open(f"{src}/Library/LibraryStore.swift").read()
marker = "// MARK: - The library"
if marker not in t:
    raise SystemExit(f"assemble.sh: {src}/Library/LibraryStore.swift has no '{marker}' line — the checks read the "
                     "model from above it, so restore the marker or move the model to a file of its own")
body = "\n".join(l for l in t[:t.index(marker)].split("\n") if not l.startswith("import "))
open(f"{out}/BookModel.swift", "w").write("import Foundation\n" + body)
# the match type and the dedupe fold — everything before the UIKit-bearing enum
m = open(f"{src}/Library/MetadataLookup.swift").read()
body = m[m.index("/// One possible match"):m.index("/// Book metadata lookup:")]
open(f"{out}/MetadataSources.swift", "w").write("import Foundation\n" + body)
PY
cat > "$OUT/LibraryStub.swift" <<'SW'
import Foundation
/// Just enough of LibraryStore for the shelf pull: the same applyShelf semantics.
@MainActor final class LibraryStore {
    var books: [Book] = []
    func applyShelf(_ changes: [(UUID, (inout Book) -> Void)]) {
        for (id, change) in changes {
            guard let i = books.firstIndex(where: { $0.id == id }) else { continue }
            var b = books[i]; change(&b); if b != books[i] { books[i] = b }
        }
    }
    /// Change one book's record (see the real mutate): the shelf move uses it for the bm fields.
    func updateBookMaster(_ id: UUID, _ change: (inout Book) -> Void) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        var b = books[i]; change(&b); if b != books[i] { books[i] = b }
    }
    /// Back to the start — the shelf move to want_to_read uses it.
    func restart(_ id: UUID) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        books[i].progression = 0
        books[i].locatorJSON = nil
        books[i].audioPosition = nil
        books[i].lastOpenedAt = nil
        ResumeOffer.decline(&books[i])
    }
    /// Where a downloaded jacket would live — a path is all the pull checks.
    func coverURL(for book: Book) -> URL { URL(fileURLWithPath: "/tmp/\(book.id.uuidString).jpg") }
}
/// The real cover sync (BookMasterCovers.swift) moves images and needs UIKit; the checks weigh its plan
/// (`BMCoverPlan`) directly, and count the pulls that start it.
@MainActor var coverSyncsStarted = 0
/// The real one needs UIKit; the checks use only the match type's extension (`dedupe`).
enum MetadataLookup {}
extension BookMaster {
    func syncCoversSoon(_ library: LibraryStore) { coverSyncsStarted += 1 }
}
/// The real logger writes Documents/Logs and needs a real home dir; checks
/// only need its calls to compile.
enum Log {
    static func event(_ category: String, _ message: String) {}
    static func error(_ category: String, _ message: String) {}
}
SW
echo "assembled into $OUT"
