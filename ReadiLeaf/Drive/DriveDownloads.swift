import Foundation
import Observation
import UIKit

/// Bringing the files of a Drive book down, when the reader asks for that book — never all of a Drive at once.
///
/// The transfer is a *background* `URLSession`: iOS runs it, so it goes on with the app closed or the phone locked,
/// waits out a lost connection instead of failing, and is picked up again when the app next starts. A book's parts
/// (an audiobook is a dozen files) are separate tasks that iOS runs a few at a time. Each finished part is moved into
/// the Books folder at once — inside the delegate call, the only time the file is there — and checked against the size
/// Drive gave; when the last one is in, the book is read for its title, author and cover (`LibraryStore`) and is
/// available. A part that fails is asked for again a few times (with a fresh sign-in token when Drive said 401, with
/// what had already come when iOS kept it), and only then does the book report why.
///
/// A few books come down at a time, in the order they were asked for; the rest wait their turn, and the cover says
/// so. A folder added with "Download Too" is a queue of fifty books, not fifty downloads asked for at the same moment
/// — and the book tapped first is the one that is in first.
@MainActor
@Observable
final class DriveDownloads {
    static let shared = DriveDownloads()

    /// How one book's download stands.
    struct State: Equatable {
        var received: Int64 = 0
        var total: Int64 = 0
        var partsDone = 0
        var parts = 0
        /// Waiting for one of the books coming down to finish, before its own parts are asked for.
        var waiting = false
        /// Why it stopped, when it has.
        var failure: String?

        var fraction: Double? { DriveBooks.fraction(received: received, total: total) }
    }

    /// A book in the library, as its cover shows it.
    enum Badge: Equatable {
        case available
        /// Waiting its turn in the queue.
        case waiting
        case downloading(Double?)
        case failed
    }

    private(set) var states: [UUID: State] = [:]

    @ObservationIgnored private let delegate = DriveDownloadDelegate()
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private weak var library: LibraryStore?
    /// Bytes of the parts that have come, and of those on their way, per book and part.
    @ObservationIgnored private var done: [UUID: [Int: Int64]] = [:]
    @ObservationIgnored private var flying: [UUID: [Int: Int64]] = [:]
    @ObservationIgnored private var attempts: [String: Int] = [:]
    /// Books whose download was called off: late reports from the tasks that were cancelled are ignored.
    @ObservationIgnored private var cancelled: Set<UUID> = []
    /// What arrived before the library was there to answer to it (a background launch).
    @ObservationIgnored private var waiting: [() -> Void] = []
    @ObservationIgnored private var backgroundDone: (() -> Void)?
    /// Books whose download was asked for on their own page: they open when they arrive (`openKey`).
    @ObservationIgnored private var opening: Set<UUID> = []
    /// Books waiting their turn, first asked for first.
    @ObservationIgnored private var queue: [UUID] = []

    nonisolated static let cellularKey = "drive-cellular"
    /// Whether a book downloaded from its own page opens when the last part is in (on unless turned off).
    nonisolated static let openKey = "drive-open-when-downloaded"
    nonisolated static let identifier = "io.github.possiblypengu.readileaf.drive-downloads"
    private nonisolated static let maxAttempts = 3
    /// How many books come down at once — a couple, not the whole of a folder.
    private nonisolated static let maxRunning = 2

    private init() {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 7 * 24 * 3600
        config.httpMaximumConnectionsPerHost = 3
        session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    /// Open the session at launch, so what iOS finished while the app was not running is delivered.
    func reconnect() { _ = session }

    /// iOS woke the app to deliver a background session's events: say so when they have all been handled.
    func holdBackgroundCompletion(_ handler: @escaping () -> Void) { backgroundDone = handler }

    func backgroundEventsDone() {
        backgroundDone?()
        backgroundDone = nil
    }

    /// The library, once it exists: what had arrived meanwhile is dealt with, and books whose files came down while
    /// the app was closed are finished (read for their details).
    func attach(_ library: LibraryStore) {
        guard self.library == nil else { return }
        self.library = library
        let queued = waiting
        waiting = []
        for work in queued { work() }
        Task {
            for task in await session.allTasks {
                guard let ticket = DriveDownloadDelegate.Ticket(task.taskDescription) else { continue }
                ensureState(ticket.book)
                flying[ticket.book, default: [:]][ticket.index] = task.countOfBytesReceived
                refresh(ticket.book)
            }
            for book in library.books {
                guard let source = book.drive, !source.finished, states[book.id] == nil,
                      library.fileURLs(for: book).allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
                else { continue }
                await library.driveDownloadFinished(book.id)
            }
        }
    }

    /// Run `work` now, or once the library is there.
    private func whenReady(_ work: @escaping () -> Void) {
        if library != nil { work() } else { waiting.append(work) }
    }

    #if DEBUG
    /// The simulator run's photograph of a book part way down: no task is behind it.
    func debugProgress(_ id: UUID, received: Int64, total: Int64, partsDone: Int, parts: Int) {
        states[id] = State(received: received, total: total, partsDone: partsDone, parts: parts)
    }
    #endif

    // MARK: Asking

    /// What the cover of a book shows about it: waiting to be downloaded, waiting its turn in the queue, on its
    /// way, or stuck.
    func badge(for id: UUID, inCloud: Bool) -> Badge? {
        guard let state = states[id] else { return inCloud ? .available : nil }
        if state.failure != nil { return .failed }
        return state.waiting ? .waiting : .downloading(state.fraction)
    }

    func isRunning(_ id: UUID) -> Bool { states[id].map { $0.failure == nil && !$0.waiting } ?? false }

    func isWaiting(_ id: UUID) -> Bool { states[id]?.waiting == true }

    /// The books coming down now, the ones waiting their turn, and the ones that stopped.
    var runningCount: Int { states.values.filter { $0.failure == nil && !$0.waiting }.count }
    var waitingCount: Int { states.values.filter { $0.failure == nil && $0.waiting }.count }
    var failedCount: Int { states.values.filter { $0.failure != nil }.count }
    /// Books on their way or in the queue — what the library's bar is for.
    var busyCount: Int { runningCount + waitingCount }

    /// How much of everything coming down has come: 0…1, nil while no size is known.
    var fraction: Double? {
        let live = states.values.filter { $0.failure == nil }
        let total = live.reduce(Int64(0)) { $0 + $1.total }
        let received = live.reduce(Int64(0)) { $0 + $1.received }
        return DriveBooks.fraction(received: received, total: total)
    }

    // MARK: Starting and stopping

    /// Bring down every part of `book` that is not on the device yet. `open`: the reader asked for this one book,
    /// and it opens when it is in (an ebook, with the app in front and no other book in the reader). A book asked for
    /// while a couple are already coming down waits its turn.
    func start(_ book: Book, library: LibraryStore, open: Bool = false) {
        attach(library)
        guard let source = book.drive else { return }
        if open, !book.isAudio { opening.insert(book.id) }
        if isRunning(book.id) || isWaiting(book.id) { return }
        cancelled.remove(book.id)
        let names = library.fileURLs(for: book).map(\.lastPathComponent)
        let need = DriveBooks.pending(source, names: names, size: { library.localSize(of: $0) })
        guard !need.isEmpty else {
            states[book.id] = nil
            Task { await library.driveDownloadFinished(book.id) }
            return
        }
        guard GoogleAuth.shared.signedIn else {
            states[book.id] = State(failure: DriveError.notSignedIn.message)
            return
        }
        for key in attempts.keys where key.hasPrefix(book.id.uuidString) { attempts[key] = nil }
        var came: [Int: Int64] = [:]
        for index in source.parts.indices where !need.contains(index) {
            came[index] = source.parts[index].size ?? library.localSize(of: names[index]) ?? 0
        }
        done[book.id] = came
        flying[book.id] = [:]
        // its turn now, or behind the books already coming down — the cover says which
        let itsTurn = runningCount < Self.maxRunning
        states[book.id] = State(
            received: came.values.reduce(0, +), total: source.bytes, partsDone: came.count,
            parts: source.parts.count, waiting: !itsTurn)
        Log.event("drive", itsTurn
            ? "download started: \(book.title) — \(need.count) of \(source.parts.count) parts"
            : "download waiting: \(book.title)")
        guard itsTurn else {
            queue.append(book.id)
            return
        }
        Task { await ask(book.id, library) }
    }

    /// Ask Drive for the parts of a book that are still to come: its state has already said it has its turn.
    private func ask(_ id: UUID, _ library: LibraryStore) async {
        guard let book = library.books.first(where: { $0.id == id }), let source = book.drive else {
            // the book went before its turn came: nothing is asked for it
            cancel(id)
            return
        }
        let names = library.fileURLs(for: book).map(\.lastPathComponent)
        let need = DriveBooks.pending(source, names: names, size: { library.localSize(of: $0) })
        guard !need.isEmpty else {
            // what was still to come came down meanwhile: nothing is asked for
            await complete(id)
            return
        }
        let tickets = need.map { index in
            DriveDownloadDelegate.Ticket(
                book: id, index: index, name: names[index], size: source.parts[index].size ?? 0,
                file: source.parts[index].id)
        }
        let running = Set(await session.allTasks.compactMap(\.taskDescription))
        for ticket in tickets where !running.contains(ticket.description) { await enqueue(ticket) }
    }

    /// The next book waiting its turn starts, now that one has finished, failed or been called off.
    private func advance() {
        while runningCount < Self.maxRunning, !queue.isEmpty {
            let id = queue.removeFirst()
            guard var state = states[id], state.waiting, state.failure == nil else { continue }
            state.waiting = false
            states[id] = state
            guard let library, library.books.contains(where: { $0.id == id }) else {
                // the book went meanwhile: nothing waits for it
                states[id] = nil
                done[id] = nil
                flying[id] = nil
                continue
            }
            Task { await ask(id, library) }
        }
    }

    /// Stop bringing a book down — coming down, or waiting its turn. What has come stays (and is not asked for
    /// again).
    func cancel(_ id: UUID) {
        cancelled.insert(id)
        opening.remove(id)
        states[id] = nil
        done[id] = nil
        flying[id] = nil
        queue.removeAll { $0 == id }
        let prefix = id.uuidString
        Task {
            for task in await session.allTasks where task.taskDescription?.hasPrefix(prefix) == true { task.cancel() }
        }
        // its turn is free for the next book waiting
        advance()
    }

    /// Call every download off — the ones coming down, and the ones waiting their turn.
    func cancelAll() {
        for id in Array(states.keys) { cancel(id) }
    }

    /// Ask Drive for one part: a task in the background session, with a fresh token (or, after a failure that kept
    /// part of the file, from where it stopped).
    private func enqueue(_ ticket: DriveDownloadDelegate.Ticket, resume: Data? = nil) async {
        // a book that has failed or been cancelled asks for nothing more (a retry that was waiting comes too late)
        guard let state = states[ticket.book], state.failure == nil else { return }
        do {
            let task: URLSessionDownloadTask
            if let resume {
                task = session.downloadTask(withResumeData: resume)
            } else {
                guard let url = GoogleDrive.downloadURL(id: ticket.file) else { throw DriveError(message: "That Drive address can’t be used.") }
                var request = URLRequest(url: url)
                request.setValue("Bearer \(try await GoogleAuth.shared.accessToken())", forHTTPHeaderField: "Authorization")
                request.allowsCellularAccess = UserDefaults.standard.object(forKey: Self.cellularKey) as? Bool ?? true
                task = session.downloadTask(with: request)
            }
            task.taskDescription = ticket.description
            task.resume()
        } catch {
            fail(ticket.book, (error as? DriveError)?.message ?? error.localizedDescription)
        }
    }

    // MARK: What the session reports

    func progress(_ ticket: DriveDownloadDelegate.Ticket, received: Int64) {
        whenReady { [self] in
            guard !cancelled.contains(ticket.book) else { return }
            ensureState(ticket.book)
            flying[ticket.book, default: [:]][ticket.index] = received
            refresh(ticket.book)
        }
    }

    /// A part is in the Books folder.
    func finished(_ ticket: DriveDownloadDelegate.Ticket, bytes: Int64) {
        whenReady { [self] in
            guard !cancelled.contains(ticket.book) else { return }
            ensureState(ticket.book)
            flying[ticket.book]?[ticket.index] = nil
            done[ticket.book, default: [:]][ticket.index] = bytes
            attempts[ticket.description] = nil
            refresh(ticket.book)
            guard let state = states[ticket.book], state.partsDone >= state.parts else { return }
            Task { await complete(ticket.book) }
        }
    }

    /// A part did not come: asked for again a few times, then the book says why.
    func failed(
        _ ticket: DriveDownloadDelegate.Ticket, status: Int, body: Data?, message: String? = nil, resume: Data? = nil,
        refused: String? = nil
    ) {
        whenReady { [self] in
            guard !cancelled.contains(ticket.book) else { return }
            flying[ticket.book]?[ticket.index] = nil
            ensureState(ticket.book)
            guard states[ticket.book] != nil else { return }
            let tried = attempts[ticket.description] ?? 0
            // 0 is a connection that did not hold; Drive's own "busy" and "token expired" answers are worth another go
            let again = status == 0 || status == 401 || GoogleDrive.shouldRetry(status: status)
            if again, tried < Self.maxAttempts {
                attempts[ticket.description] = tried + 1
                if status == 401 { GoogleAuth.shared.discardAccessToken(refused) }
                let keep = status == 401 ? nil : resume
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(GoogleDrive.retryDelay(attempt: tried + 1) * 1_000_000_000))
                    await enqueue(ticket, resume: keep)
                }
                return
            }
            let why = message ?? GoogleDrive.explain(status: status, body: body)
            Log.error("drive", "download failed: \(ticket.name) — \(why)")
            fail(ticket.book, why)
        }
    }

    private func fail(_ id: UUID, _ message: String) {
        var state = states[id] ?? State()
        state.failure = message
        state.waiting = false
        states[id] = state
        queue.removeAll { $0 == id }
        // the rest of this book's parts would only use the data: they wait for "Try again"
        let prefix = id.uuidString
        Task {
            for task in await session.allTasks where task.taskDescription?.hasPrefix(prefix) == true { task.cancel() }
        }
        // a queue of fifty books is exactly where nobody is watching: the one that stopped says so, with why, and a
        // tap opens its page, where Try Again is
        if let title = library?.books.first(where: { $0.id == id })?.title {
            Task {
                await NoticePost.now(.downloadFailed, body: "“\(title)” · \(message)", book: id,
                                     id: NoticeKind.downloadFailed.prefix + id.uuidString)
            }
        }
        // a book that stopped does not hold up the queue
        advance()
    }

    private func complete(_ id: UUID) async {
        guard let library else { return }
        let title = library.books.first { $0.id == id }?.title
        await library.driveDownloadFinished(id)
        states[id] = nil
        done[id] = nil
        flying[id] = nil
        Log.event("drive", "download finished: \(title ?? id.uuidString)")
        // the book waiting its turn starts now, before the notification is put up
        advance()
        let wanted = opening.remove(id) != nil && (UserDefaults.standard.object(forKey: Self.openKey) as? Bool ?? true)
        if wanted, UIApplication.shared.applicationState == .active {
            IntentRouter.shared.request = .openDownloaded(id)
        }
        if let title {
            // a book is said either way: with the app in front the shelf only shows it quietly, and a tap opens it
            await NoticePost.now(.download, body: title, book: id, id: NoticeKind.download.prefix + id.uuidString)
        }
    }

    // MARK: Bookkeeping

    /// A state for a book the session is working on, made from the library when this run of the app has none (the app
    /// was started by iOS to deliver a download, or restarted with one running).
    private func ensureState(_ id: UUID) {
        guard states[id] == nil, let library, let book = library.books.first(where: { $0.id == id }),
              let source = book.drive
        else { return }
        let names = library.fileURLs(for: book).map(\.lastPathComponent)
        let need = Set(DriveBooks.pending(source, names: names, size: { library.localSize(of: $0) }))
        var came: [Int: Int64] = [:]
        for index in source.parts.indices where !need.contains(index) {
            came[index] = source.parts[index].size ?? library.localSize(of: names[index]) ?? 0
        }
        done[id] = came
        states[id] = State(received: came.values.reduce(0, +), total: source.bytes, partsDone: came.count, parts: source.parts.count)
    }

    /// The totals of a book's state from what has come and what is on its way.
    private func refresh(_ id: UUID) {
        guard var state = states[id] else { return }
        let came = done[id] ?? [:]
        state.partsDone = came.count
        state.received = came.values.reduce(0, +) + (flying[id]?.values.reduce(0, +) ?? 0)
        if state != states[id] { states[id] = state }
    }
}

/// The session's side: callbacks arrive on a queue of the session's own, and everything is handed to the main actor —
/// except moving a finished file into place, which has to happen before the callback returns.
final class DriveDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    /// Which part of which book a task is bringing, written into the task's description so it outlives the app.
    struct Ticket: Sendable, CustomStringConvertible {
        var book: UUID
        var index: Int
        /// The file's name in the Books folder.
        var name: String
        /// Bytes Drive says it has, 0 when it did not say.
        var size: Int64
        var file: String

        init(book: UUID, index: Int, name: String, size: Int64, file: String) {
            self.book = book
            self.index = index
            self.name = name
            self.size = size
            self.file = file
        }

        init?(_ text: String?) {
            guard let parts = text?.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false), parts.count == 5,
                  let book = UUID(uuidString: String(parts[0])), let index = Int(parts[1]), let size = Int64(parts[3])
            else { return nil }
            self.init(book: book, index: index, name: Self.unescaped(String(parts[2])), size: size, file: String(parts[4]))
        }

        /// `|` separates the ticket's parts, so a file name that holds one is
        /// escaped — "%" first, or its own escapes would be read back.
        private static func escaped(_ name: String) -> String {
            name.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "|", with: "%7C")
        }

        private static func unescaped(_ name: String) -> String {
            name.replacingOccurrences(of: "%7C", with: "|").replacingOccurrences(of: "%25", with: "%")
        }

        var description: String { "\(book.uuidString)|\(index)|\(Self.escaped(name))|\(size)|\(file)" }
    }

    private let lock = NSLock()
    private var lastReport: [Int: Date] = [:]

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard let ticket = Ticket(downloadTask.taskDescription) else { return }
        // a few times a second is plenty for a progress ring
        let now = Date()
        lock.lock()
        let due = lastReport[downloadTask.taskIdentifier].map { now.timeIntervalSince($0) >= 0.4 } ?? true
        if due { lastReport[downloadTask.taskIdentifier] = now }
        lock.unlock()
        guard due else { return }
        Task { @MainActor in DriveDownloads.shared.progress(ticket, received: totalBytesWritten) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let ticket = Ticket(downloadTask.taskDescription) else { return }
        let fm = FileManager.default
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            // what came is Drive's error message, not the file
            let body = try? Data(contentsOf: location)
            try? fm.removeItem(at: location)
            let refused = GoogleAuth.bearer(in: downloadTask.originalRequest)
            Task { @MainActor in DriveDownloads.shared.failed(ticket, status: status, body: body, refused: refused) }
            return
        }
        // a virus-scan or quota page answers 200 with HTML: saving it makes the book "Cannot Open"
        if (downloadTask.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")?.contains("text/html") == true {
            let body = try? Data(contentsOf: location)
            try? fm.removeItem(at: location)
            Task { @MainActor in
                DriveDownloads.shared.failed(ticket, status: status, body: body, message: "Drive answered with a page, not the file — the file may need the owner to allow downloads.")
            }
            return
        }
        let got = (try? location.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
        if ticket.size > 0, let got, got != ticket.size {
            try? fm.removeItem(at: location)
            Task { @MainActor in
                DriveDownloads.shared.failed(ticket, status: 0, body: nil, message: "\(ticket.name) did not come down whole.")
            }
            return
        }
        let destination = LibraryStore.booksFolder.appendingPathComponent(ticket.name)
        do {
            try fm.createDirectory(at: LibraryStore.booksFolder, withIntermediateDirectories: true)
            try? fm.removeItem(at: destination)
            try fm.moveItem(at: location, to: destination)
        } catch {
            let why = error.localizedDescription
            Task { @MainActor in
                DriveDownloads.shared.failed(ticket, status: 0, body: nil, message: "Couldn’t save the download: \(why)")
            }
            return
        }
        let bytes = got ?? ticket.size
        Task { @MainActor in DriveDownloads.shared.finished(ticket, bytes: bytes) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        lastReport[task.taskIdentifier] = nil
        lock.unlock()
        // a finished download was handled above
        guard let error, let ticket = Ticket(task.taskDescription) else { return }
        let failure = error as NSError
        let resume = failure.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        // cancelled on purpose (the book was removed, or another part failed): nothing to report
        if failure.code == NSURLErrorCancelled, resume == nil { return }
        let why = error.localizedDescription
        Task { @MainActor in
            DriveDownloads.shared.failed(ticket, status: 0, body: nil, message: why, resume: resume)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in DriveDownloads.shared.backgroundEventsDone() }
    }
}
