import Foundation

/// The folder a removal's files wait in while its Undo is still offered (`Application Support/Removed`), and the rule for
/// clearing what an earlier run left there.
///
/// Leftovers are real: a removal whose Undo was never taken, with the app ended before the eight seconds were up, leaves
/// the files set aside, and they should go at launch. But only at launch, and only once per process — the scheduled backup
/// builds a store of its own in the background, inside the same process as the live one (`AutoBackup.runInBackground`), and
/// clearing from there threw away the files an Undo on screen was still holding: the book came back with its place,
/// highlights and marks, and no file to open. Pure, so `ios/Checks` runs it.
enum HeldFiles {
    /// Whether a store being made now may clear the folder: the app's own launch, making the process's first store.
    static func maySweep(launching: Bool, firstInProcess: Bool) -> Bool {
        launching && firstInProcess
    }

    /// Clear `folder` when `maySweep` allows it, answering whether it was cleared. A folder that is not there counts as
    /// cleared: there was nothing an Undo could want.
    @discardableResult
    static func sweep(_ folder: URL, launching: Bool, firstInProcess: Bool) -> Bool {
        guard maySweep(launching: launching, firstInProcess: firstInProcess) else { return false }
        try? FileManager.default.removeItem(at: folder)
        return true
    }
}
