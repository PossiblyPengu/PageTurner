import Foundation

/// The Story So Far and Who's This? where Apple's model won't answer: `functions/api/story.js` on
/// turnleaf-app.pages.dev, an open model on Cloudflare Workers AI. Only the request's own text is sent — the same
/// text up to the reader's place Apple's model gets — and the BookMaster username and device key are the credential,
/// which the server checks with BookMaster.
enum StoryServer {
    static let url = URL(string: "https://turnleaf-app.pages.dev/api/story")!
    /// Settings → Reading, "Summarize What Apple Won’t"; on unless turned off.
    static let allowedKey = "storyServer"

    static var allowed: Bool { UserDefaults.standard.object(forKey: allowedKey) as? Bool ?? true }

    struct Credential: Sendable {
        let user: String
        let key: String
    }

    /// The credential to ask with, or nil when the server may not be asked (turned off, BookMaster not linked).
    @MainActor static var key: Credential? {
        guard allowed, let user = BookMaster.shared.user, let key = user.deviceKey else { return nil }
        return Credential(user: user.username, key: key)
    }

    /// After a failed call (offline, a timeout, the server down) the server is not asked again for a minute, so a
    /// recap whose refused parts are split and retried doesn't wait out one timeout per part.
    private static let outage = Outage()
    private final class Outage: @unchecked Sendable {
        private let lock = NSLock()
        private var until = Date.distantPast
        var isOn: Bool { lock.lock(); defer { lock.unlock() }; return Date() < until }
        func begin() { lock.lock(); until = Date().addingTimeInterval(60); lock.unlock() }
    }

    private struct Reply: Decodable {
        let text: String?
        let error: String?
    }

    static func ask(_ prompt: String, instructions: String, length: Int, temperature: Double,
                    key: Credential) async throws -> String {
        if outage.isOn { throw StoryAI.Failure.other("The server can’t be reached. Check your connection and try again.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key.key, forHTTPHeaderField: "x-tl-key")
        request.setValue(key.user, forHTTPHeaderField: "x-tl-user")
        request.timeoutInterval = 45
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "system": instructions, "prompt": prompt, "max_tokens": length, "temperature": temperature,
        ])
        let data: Data, code: Int
        do {
            let (body, response) = try await URLSession.shared.data(for: request)
            data = body
            code = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            outage.begin()
            throw StoryAI.Failure.other("The server can’t be reached. Check your connection and try again.")
        }
        let reply = try? JSONDecoder().decode(Reply.self, from: data)
        switch code {
        case 200..<300:
            let text = reply?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { throw StoryAI.Failure.other("The server gave no answer.") }
            return text
        case 413: throw StoryAI.Failure.tooLong
        case 401, 403: throw StoryAI.Failure.other("The server didn’t know this iPhone. Link BookMaster again in Settings.")
        default:
            if code >= 500 { outage.begin() }
            throw StoryAI.Failure.other(reply?.error ?? "The server couldn’t answer (\(code)). Try again later.")
        }
    }
}
