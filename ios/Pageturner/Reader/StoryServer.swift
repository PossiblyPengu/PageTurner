import Foundation

/// The Story So Far and Who's This? where Apple's model won't answer: `functions/api/story.js` on
/// pageturner.pages.dev, an open model on Cloudflare Workers AI. Only the request's own text is sent — the same
/// text up to the reader's place Apple's model gets — and the device's BookMaster key is the credential.
enum StoryServer {
    static let url = URL(string: "https://pageturner.pages.dev/api/story")!
    /// Settings → Reading, "Summarize What Apple Won’t"; on unless turned off.
    static let allowedKey = "storyServer"

    static var allowed: Bool { UserDefaults.standard.object(forKey: allowedKey) as? Bool ?? true }

    /// The credential to ask with, or nil when the server may not be asked (turned off, BookMaster not linked).
    @MainActor static var key: String? { allowed ? BookMaster.shared.user?.deviceKey : nil }

    private struct Reply: Decodable {
        let text: String?
        let error: String?
    }

    static func ask(_ prompt: String, instructions: String, length: Int, temperature: Double,
                    key: String) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-pt-key")
        request.timeoutInterval = 90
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
        default: throw StoryAI.Failure.other(reply?.error ?? "The server couldn’t answer (\(code)). Try again later.")
        }
    }
}
