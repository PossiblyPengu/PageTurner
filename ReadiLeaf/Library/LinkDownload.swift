import Foundation
import Observation

/// A book coming down from a link the reader pasted (`LinkBookSheet`): one file from wherever it is, brought down
/// with its progress on the library's bar, then handed to the same import queue a file picked in Files goes through —
/// so a zip becomes its books, a re-add lands on the duplicate guard, and what came in is said on the library. The
/// transfer is the app's own foreground session (the reader is watching it), and Cancel stops it.
@MainActor
@Observable
final class LinkDownload {
    static let shared = LinkDownload()

    /// How far the file has got.
    struct State: Equatable {
        var received: Int64 = 0
        /// What the server said the file is; nil when it said nothing (a chunked answer).
        var total: Int64?
        /// 0…1 while there is a size to measure against, so the bar can show a ribbon.
        var fraction: Double? { LinkRule.fraction(received: received, total: total) }
    }

    /// The file on its way, as the link names it; nil between downloads.
    private(set) var name: String?
    /// How far it has got; nil when nothing is coming down, so the bar and the sheet's row go with it.
    private(set) var state: State?

    var busy: Bool { state != nil }

    @ObservationIgnored private var transfer: LinkTransfer?
    /// The download the bar and the sheet's row are about: from its start until its file has been imported. What a
    /// transfer says is only heard while it is still the current one — a link replaced by another reports its
    /// cancellation a moment later, and a file still being imported when a second link starts finishes later still;
    /// either used to clear the second one's bar, and its file was then thrown away when it came in.
    @ObservationIgnored private var current: UUID?

    private init() {}

    /// Bring `url` down, then hand it to the importer. One file at a time: a second link replaces the first. Only a
    /// link the rules take gets here — the sheet has said why for the rest (`LinkRule`).
    func start(_ url: URL, library: LibraryStore) {
        guard case .book = LinkRule.kind(of: url), let name = LinkRule.name(of: url) else { return }
        stop()
        let token = UUID()
        current = token
        self.name = name
        state = State()
        let transfer = LinkTransfer(
            name: name,
            onProgress: { [weak self] received, total in self?.note(received: received, total: total, token: token) },
            onFinish: { [weak self] result in self?.finished(result, token: token, library: library) })
        self.transfer = transfer
        transfer.start(url)
    }

    /// Call it off: the transfer stops, and the bar and the sheet's row go. A file already being imported is left to
    /// finish, but no longer said on the library.
    func stop() {
        transfer?.stop()
        transfer = nil
        current = nil
        name = nil
        state = nil
    }

    /// What the transfer says as it goes.
    private func note(received: Int64, total: Int64?, token: UUID) {
        guard current == token, state != nil else { return }
        let next = State(received: received, total: total)
        if state != next { state = next }
    }

    /// The file is in — it goes to the importer, and what came in is said on the library — or it stopped, and the
    /// alert names what was being done (`LibraryStore.report`). A transfer that is no longer the current one is not
    /// listened to: its file, if it brought one, is thrown away.
    private func finished(_ result: Result<URL, Error>, token: UUID, library: LibraryStore) {
        guard current == token else {
            if case let .success(file) = result { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            return
        }
        transfer = nil
        switch result {
        case let .success(file):
            Task { @MainActor in
                let added = await library.add([file])
                try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
                // cancelled, or another link started, while this one was being imported: its books are in, but the
                // bar now belongs to the other
                guard self.current == token else { return }
                self.current = nil
                self.name = nil
                self.state = nil
                if !added.isEmpty { IntentRouter.shared.request = .added(added) }
            }
        case let .failure(error):
            let stopped = error is CancellationError
            current = nil
            name = nil
            state = nil
            guard !stopped else { return }
            let why = (error as? LinkFailure)?.message ?? error.localizedDescription
            library.report(why, title: "Couldn’t Add a Book from a Link")
        }
    }
}

/// The one message a failed transfer carries, for the alert.
struct LinkFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// One link's file, brought down by a delegate so the bar can say how far it has got: the file is only at the
/// delegate's `didFinishDownloadingTo` (it is moved there or lost), so it is moved then — and an answer that is not
/// the file's status is the server's refusal, not the book.
final class LinkTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let name: String
    private let onProgress: @MainActor (Int64, Int64?) -> Void
    private let onFinish: @MainActor (Result<URL, Error>) -> Void
    private let lock = NSLock()
    private var lastReport = Date.distantPast
    private var reported = false
    private var session: URLSession?

    init(
        name: String,
        onProgress: @escaping @MainActor (Int64, Int64?) -> Void,
        onFinish: @escaping @MainActor (Result<URL, Error>) -> Void
    ) {
        self.name = name
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func start(_ url: URL) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        session.downloadTask(with: request).resume()
    }

    func stop() {
        session?.invalidateAndCancel()
        session = nil
    }

    /// The first answer wins — a transfer that moved its file and then reported an error is one answer, not two.
    private func report(_ result: Result<URL, Error>) {
        lock.lock()
        let first = !reported
        reported = true
        lock.unlock()
        guard first else { return }
        Task { @MainActor in onFinish(result) }
    }

    // MARK: The delegate

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        // a few times a second is plenty for a bar
        let now = Date()
        lock.lock()
        let due = now.timeIntervalSince(lastReport) >= 0.4
        if due { lastReport = now }
        lock.unlock()
        guard due else { return }
        let total: Int64? = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil
        Task { @MainActor in onProgress(totalBytesWritten, total) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let response = downloadTask.response as? HTTPURLResponse
        let status = response?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            try? FileManager.default.removeItem(at: location)
            report(.failure(LinkFailure(message: LinkRule.failure(for: status))))
            return
        }
        // a sign-in or quota page answers 200 with HTML: saving it makes a book that opens as nothing — unless the
        // link named a web page itself (`LinkRule.refusesWebPage`), which is the book
        if LinkRule.refusesWebPage(contentType: response?.value(forHTTPHeaderField: "Content-Type"), name: name) {
            try? FileManager.default.removeItem(at: location)
            report(.failure(LinkFailure(message: "That link answered with a web page, not a book file.")))
            return
        }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("link-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent(name)
            try FileManager.default.moveItem(at: location, to: file)
            report(.success(file))
        } catch {
            try? FileManager.default.removeItem(at: dir)
            report(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // a finished download was answered above
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled {
            report(.failure(CancellationError()))
        } else {
            report(.failure(LinkFailure(message: error.localizedDescription)))
        }
    }
}
