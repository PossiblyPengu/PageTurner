import Foundation

/// The sittings kept on this device — what the Stats tab shows without BookMaster.
/// A small JSON file in Application Support; BookMaster gets its own copy of each
/// sitting through the sync path, this one never leaves the phone.
@MainActor
final class ReadingLog: ObservableObject {
    static let shared = ReadingLog()

    @Published private(set) var sessions: [ReadingSession] = []
    /// A sitting taken out of the log, waiting for Undo: the sitting itself, at the place it was taken from.
    struct SittingRemoval: Identifiable {
        let id = UUID()
        let session: ReadingSession

        /// "Removed 25m of “Dune”" — what the undo note says, the way a book's removal does.
        var line: String { "Removed \(ReadingStats.duration(minutes: session.minutes)) of “\(session.title)”" }
    }
    /// The sitting whose Undo is offered (`RemovalUndoHost`), for the few seconds it is.
    @Published private(set) var undoable: SittingRemoval?

    /// Posted when a sitting is recorded, taken back or put back. The app's own notifications are made again from the
    /// log (`Reminders` listens), and it is posted rather than called so this file needs nothing of UIKit — the pure
    /// checks compile it.
    nonisolated static let changed = Notification.Name("io.github.possiblypengu.readileaf.reading-log-changed")
    /// In `changed`'s `userInfo`, true when it was a sitting just recorded — the only change that can take the day to
    /// its goal. A sitting taken back, put back, a backup merged or the log cleared leaves the day where it was, and
    /// must not say Goal Reached again (`Reminders.logChanged`).
    nonisolated static let recordedKey = "recorded"

    /// Sittings older than this are dropped when the log is saved.
    private nonisolated static let keepDays = 800
    /// A sitting is wall-clock time with the book open; a book left open on the
    /// nightstand shouldn't count for the night.
    private nonisolated static let longestSession = 6.0 * 60

    private let url: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        url = support.appendingPathComponent(ReadingLogFile.name)
        guard let data = try? Data(contentsOf: url) else { return }
        // A record at a time: one sitting that cannot be read is left out, not the log. Read whole, it took every sitting
        // with it, and the next sitting recorded wrote that emptiness over the file (`ReadingLogFile`).
        guard let contents = ReadingLogFile.read(data) else {
            keep(data, "the sittings could not be read")
            return
        }
        sessions = contents.sessions
        if contents.skipped > 0 {
            keep(data, "\(contents.skipped) of \(contents.sessions.count + contents.skipped) sittings could not be read")
        }
    }

    /// Keep the file as it was, before anything is written over what could not be read: the sittings are still in there.
    private func keep(_ data: Data, _ why: String) {
        guard let copy = ReadingLogFile.keepCopy(of: data, beside: url) else {
            Log.error("reading-log", "\(why), and the copy of the file could not be written")
            return
        }
        Log.error("reading-log", "\(why); the file as it was is kept as \(copy.lastPathComponent)")
    }

    var stats: ReadingStats { ReadingStats.compute(sessions) }

    /// Note a finished sitting. Anything under six seconds is a tap, not reading.
    /// The bounds are finite-checked too: one NaN in a stored session makes every
    /// later encode of the whole log fail — the sitting is lost, not the log.
    /// `voice` is what read-aloud read of it, kept apart so it is not taken for the reader's own pace.
    func record(book: Book, minutes: Double, from start: Double, to end: Double, audio: Bool,
                voice: VoiceTally = VoiceTally(), at date: Date = Date()) {
        guard AppPrefs.statsTracking, minutes.isFinite, minutes >= 0.1, start.isFinite, end.isFinite else { return }
        let minutes = min(minutes, Self.longestSession)
        let part = voice.part(of: minutes, span: abs(end - start))
        sessions.append(ReadingSession(
            bookID: book.id, title: book.title, end: date, minutes: minutes,
            progressStart: start, progressEnd: end, audio: audio,
            voiceMinutes: part?.minutes, voiceMinutesAt1x: part?.minutesAt1x, voiceSpan: part?.span))
        save()
        // the day this was on now counts as read: the reminder's nights are made again from it, and a book's plan is
        // said from where it has got to (`Reminders`, in the app's own target) — and this sitting may have just taken
        // the day to its goal
        NotificationCenter.default.post(name: Self.changed, object: nil, userInfo: [Self.recordedKey: true])
    }

    /// Take one sitting out of the log, with Undo for a few seconds (`RemovalUndoHost`, the note a book's removal
    /// gets). The day, the week, the streak, the calendar and the year are worked out again from what is left — and
    /// Book Info's history for the book says it has one fewer — and the file is written now, so it is gone either way.
    func remove(_ id: UUID) {
        finishRemoval()
        let (left, taken) = SittingEdit.remove(id, from: sessions)
        guard let taken else { return }
        sessions = left
        undoable = SittingRemoval(session: taken)
        save()
        NotificationCenter.default.post(name: Self.changed, object: nil)
        Log.event("reading-log", "removed a \(ReadingStats.duration(minutes: taken.minutes)) sitting of “\(taken.title)”")
    }

    /// Undo: the sitting goes back where it was, and the numbers with it.
    func undoRemoval() {
        guard let removal = undoable else { return }
        undoable = nil
        sessions = SittingEdit.restore(removal.session, into: sessions)
        save()
        NotificationCenter.default.post(name: Self.changed, object: nil)
        Log.event("reading-log", "the sitting of “\(removal.session.title)” is back")
    }

    /// The Undo has gone: there is nothing to take back, and the file already has the log without it.
    func finishRemoval() { undoable = nil }

    /// Sittings from a backup: the ones this phone doesn't have yet join the log (by id, so a backup restored
    /// onto the phone it came from adds nothing twice).
    func merge(_ data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let incoming = try? decoder.decode([ReadingSession].self, from: data) else { return }
        let have = Set(sessions.map(\.id))
        // a restored sitting is held to the rules a recorded one is: no NaN, nothing negative, a tap that
        // isn't reading dropped, and nothing longer than a session can be — a backup can carry anything
        let new = incoming.filter {
            !have.contains($0.id) && $0.minutes.isFinite && $0.minutes >= 0.1
                && $0.progressStart.isFinite && $0.progressEnd.isFinite
        }.map { session -> ReadingSession in
            var session = session
            session.minutes = min(session.minutes, Self.longestSession)
            session.progressStart = min(max(session.progressStart, 0), 1)
            session.progressEnd = min(max(session.progressEnd, 0), 1)
            return session
        }
        guard !new.isEmpty else { return }
        sessions.append(contentsOf: new)
        sessions.sort { $0.end < $1.end }
        save()
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    func clear() {
        sessions = []
        save()
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    private func save() {
        let cutoff = Date().addingTimeInterval(-Double(Self.keepDays) * 86_400)
        sessions.removeAll { $0.end < cutoff }
        guard let data = ReadingLogFile.encode(sessions) else {
            Log.error("reading-log", "save failed: a sitting could not be encoded")
            return
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            Log.error("reading-log", "save failed: \(error.localizedDescription)")
        }
    }
}
