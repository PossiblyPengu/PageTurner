import CryptoKit
import Foundation
import Observation
import UIKit

/// The file `StoryModel` runs from — an open model (Qwen3 4B Instruct with its refusals taken out, "abliterated", so it
/// summarizes whatever a novel has in it), downloaded once on the reader's say-so, checked against its SHA-256 and kept in
/// Application Support, out of backups. iOS carries on with the download while the app is away (`StoryModelDownloader`).
@MainActor @Observable
final class StoryModelStore {
    static let shared = StoryModelStore()

    static let name = "Qwen3 4B Instruct (abliterated)"
    static let file = "Huihui-Qwen3-4B-Instruct-2507-abliterated.Q4_K_M.gguf"
    // pinned to a commit of the repository, so the bytes are the ones `sha256` was taken from
    static let source = URL(string: "https://huggingface.co/mradermacher/Huihui-Qwen3-4B-Instruct-2507-abliterated-GGUF/resolve/c9e90669eeb205d5af35c28a3e9983fc9293c2ec/\(file)")!
    static let bytes: Int64 = 2_497_281_312
    static let sha256 = "b1324e2f1bd2e0610d591f54f93e38d90b187f69d1f215f4cace349eade678d7"

    enum Phase: Equatable {
        case absent
        case downloading(Double)
        case checking
        case installed
        case failed(String)
    }

    private(set) var phase: Phase

    nonisolated static var folder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("StoryModel", isDirectory: true)
    }
    nonisolated static var path: URL { folder.appendingPathComponent(file) }
    nonisolated static var partial: URL { folder.appendingPathComponent("download.part") }
    nonisolated static var isInstalled: Bool { FileManager.default.fileExists(atPath: path.path) }

    /// The model takes about 3 GB while it writes: an iPhone with 8 GB (15 Pro and later) has room,
    /// one with 6 GB would be closed by iOS for it.
    nonisolated static var phoneCanRun: Bool { ProcessInfo.processInfo.physicalMemory >= 7_000_000_000 }

    private let downloader = StoryModelDownloader()
    private var task: Task<Void, Never>?
    private var backgroundCompletion: (() -> Void)?
    /// A check under way: a relaunch can land the file (`landed`) and find it on disk (`adoptRunning`) at once.
    private var finishing = false

    private init() {
        phase = Self.isInstalled ? .installed : .absent
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil, queue: .main) { _ in
            StoryModel.shared.release()
        }
        downloader.reconnect()
        Task { await self.adoptRunning() }
    }

    var isBusy: Bool {
        switch phase {
        case .downloading, .checking: return true
        default: return false
        }
    }

    func install() {
        guard task == nil, !isBusy, phase != .installed else { return }
        let free = (try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? .max
        guard free > Self.bytes + 500_000_000 else {
            phase = .failed("There isn’t room: the model needs \(Self.size) free, and a little more.")
            return
        }
        phase = .downloading(0)
        Log.event("story", "model download started")
        task = Task { [weak self] in
            do {
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try await self?.downloader.download(Self.source, to: Self.partial)
                await self?.finish()
            } catch is CancellationError {
                self?.phase = .absent
            } catch {
                Log.error("story", "model download failed: \(error.localizedDescription)")
                self?.phase = .failed("The download stopped: \(error.localizedDescription)")
            }
            self?.task = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        Task { await downloader.cancelAll() }
        try? FileManager.default.removeItem(at: Self.partial)
        phase = .absent
    }

    func remove() {
        cancel()
        StoryModel.shared.release()
        try? FileManager.default.removeItem(at: Self.folder)
        phase = .absent
        Log.event("story", "model removed")
    }

    static var size: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    // MARK: From the downloader

    func noteProgress(_ fraction: Double) {
        if case .downloading = phase { phase = .downloading(fraction) }
        else if phase == .absent { phase = .downloading(fraction) }
    }

    /// The file arrived with nobody waiting for it — the app was relaunched by iOS for this.
    func landed(failure: Error?) {
        if let failure {
            phase = .failed("The download stopped: \(failure.localizedDescription)")
            return
        }
        // checking at once, so iOS's background allowance is held until the file is checked and in place
        phase = .checking
        Task { await finish() }
    }

    func holdBackgroundCompletion(_ completion: @escaping () -> Void) {
        backgroundCompletion = completion
        downloader.reconnect()
    }

    func backgroundEventsDone() {
        guard phase != .checking else { return }
        backgroundCompletion?()
        backgroundCompletion = nil
    }

    // MARK: -

    /// A download iOS kept going while the app was closed shows as one; one that landed but was not checked and put in
    /// place (the app was ended first) is finished now.
    private func adoptRunning() async {
        guard phase == .absent else { return }
        if !(await downloader.allTasks).isEmpty {
            phase = .downloading(0)
        } else if FileManager.default.fileExists(atPath: Self.partial.path) {
            await finish()
        }
    }

    private func finish() async {
        guard !finishing else { return }
        finishing = true
        defer {
            finishing = false
            backgroundEventsDone()
        }
        phase = .checking
        let part = Self.partial
        let digest = await Task.detached(priority: .userInitiated) { Self.digest(of: part) }.value
        guard digest == Self.sha256 else {
            try? FileManager.default.removeItem(at: part)
            Log.error("story", "model download damaged (sha256 \(digest ?? "unreadable"))")
            phase = .failed("The download was damaged. Try again.")
            return
        }
        do {
            try? FileManager.default.removeItem(at: Self.path)
            try FileManager.default.moveItem(at: part, to: Self.path)
            var folder = Self.folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            phase = .installed
            Log.event("story", "model installed")
        } catch {
            phase = .failed("The model couldn’t be saved: \(error.localizedDescription)")
        }
    }

    nonisolated private static func digest(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        while true {
            let chunk = autoreleasepool { try? handle.read(upToCount: 8 << 20) }
            guard let chunk, !chunk.isEmpty else { break }
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// The model's download, in a background session of its own so it carries on while the app is away (2.5 GB is
/// minutes even on Wi-Fi). An interrupted one is picked up from where it broke off.
final class StoryModelDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let identifier = "io.github.possiblypengu.pageturner.storymodel"

    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<Void, Error>] = [:]
    private var failures: [Int: Error] = [:]
    private var lastReport = Date.distantPast

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        config.waitsForConnectivity = true
        config.isDiscretionary = false
        config.timeoutIntervalForResource = 7 * 24 * 3600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private static var resumeURL: URL { StoryModelStore.folder.appendingPathComponent("download.resume") }

    func reconnect() { _ = session }

    var allTasks: [URLSessionTask] {
        get async { await session.allTasks }
    }

    func cancelAll() async {
        for task in await session.allTasks { task.cancel() }
        try? FileManager.default.removeItem(at: Self.resumeURL)
    }

    func download(_ url: URL, to destination: URL) async throws {
        for task in await session.allTasks { task.cancel() }
        let resume = try? Data(contentsOf: Self.resumeURL)
        try? FileManager.default.removeItem(at: Self.resumeURL)
        let task = resume.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: url)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                waiting[task.taskIdentifier] = continuation
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : StoryModelStore.bytes
        let now = Date()
        lock.lock()
        let due = now.timeIntervalSince(lastReport) >= 0.5
        if due { lastReport = now }
        lock.unlock()
        guard due else { return }
        let fraction = min(1, Double(totalBytesWritten) / Double(total))
        Task { @MainActor in StoryModelStore.shared.noteProgress(fraction) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        var failure: Error?
        if let code = (downloadTask.response as? HTTPURLResponse)?.statusCode, code != 200, code != 206 {
            failure = URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "the server said \(code)"])
        } else {
            // the system deletes the file when this returns
            do {
                try FileManager.default.createDirectory(at: StoryModelStore.folder, withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: StoryModelStore.partial)
                try FileManager.default.moveItem(at: location, to: StoryModelStore.partial)
            } catch {
                failure = error
            }
        }
        lock.lock()
        let someoneWaits = waiting[downloadTask.taskIdentifier] != nil
        if someoneWaits, let failure { failures[downloadTask.taskIdentifier] = failure }
        lock.unlock()
        if !someoneWaits {
            Task { @MainActor in StoryModelStore.shared.landed(failure: failure) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let resume = (error as NSError?)?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            try? FileManager.default.createDirectory(at: StoryModelStore.folder, withIntermediateDirectories: true)
            try? resume.write(to: Self.resumeURL)
        }
        lock.lock()
        let continuation = waiting.removeValue(forKey: task.taskIdentifier)
        let failure = failures.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let continuation else {
            if let error, (error as? URLError)?.code != .cancelled {
                Task { @MainActor in StoryModelStore.shared.landed(failure: error) }
            }
            return
        }
        if let error {
            continuation.resume(throwing: (error as? URLError)?.code == .cancelled ? CancellationError() : error)
        } else if let failure {
            continuation.resume(throwing: failure)
        } else {
            continuation.resume()
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in StoryModelStore.shared.backgroundEventsDone() }
    }
}
