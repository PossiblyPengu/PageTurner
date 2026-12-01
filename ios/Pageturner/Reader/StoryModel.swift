import Foundation
#if canImport(llama)
import llama
#endif

/// The open model that writes "The Story So Far" and "Who's This?" on the phone, run by llama.cpp from the file
/// `StoryModelStore` downloads. Nothing leaves the phone. Apple's model refused whole chapters of a novel with sex
/// or violence in it, however it was asked; this one summarizes what the book says. One request at a time, on a
/// queue of its own; the model stays loaded between requests and is let go after `idleRelease` without one.
final class StoryModel: @unchecked Sendable {
    static let shared = StoryModel()

    enum Failure: Error, Equatable {
        /// The file is missing, damaged, or more than this iPhone can load.
        case unloadable
        /// More text than the window holds, with room for the answer.
        case tooLong
        case failed(String)
    }

    /// Tokens for everything at once — what it is told, the text and the answer. The pieces `StoryRecap` cuts
    /// were sized for Apple's window of 4,096, so the same works here, and the memory it takes stays small.
    static let window: Int32 = 4_096
    static let idleRelease: TimeInterval = 90

    private let queue = DispatchQueue(label: "pageturner.story-model", qos: .userInitiated)
    // below here: touched on `queue` only
    private var loadedPath: String?
    private var lastUse = Date()
    #if canImport(llama)
    private var model: OpaquePointer?
    private var context: OpaquePointer?
    #endif

    /// Whether this build can run the model at all (a device build: the Simulator's has no llama.cpp).
    static var isBuiltIn: Bool {
        #if canImport(llama)
        return true
        #else
        return false
        #endif
    }

    /// The answer to `prompt` from the model at `path`, told `system` first. `onText` is called with the text so
    /// far after each token, on the model's queue.
    func answer(model path: String, system: String, prompt: String, length: Int, temperature: Double,
                onText: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let stop = StopFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<String, Error>) in
                queue.async {
                    done.resume(with: Result {
                        try self.run(path: path, system: system, prompt: prompt, length: length,
                                     temperature: temperature, stop: stop, onText: onText)
                    })
                }
            }
        } onCancel: {
            stop.set()
        }
    }

    /// The model let go now (memory is short, or its file is being deleted).
    func release() {
        queue.async { self.unload() }
    }

    // MARK: -

    private final class StopFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        func set() { lock.lock(); stopped = true; lock.unlock() }
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    }

    private func scheduleRelease() {
        lastUse = Date()
        queue.asyncAfter(deadline: .now() + Self.idleRelease + 1) {
            if Date().timeIntervalSince(self.lastUse) >= Self.idleRelease { self.unload() }
        }
    }

    #if canImport(llama)
    private static let backend: Void = {
        llama_backend_init()
        // its loading chatter (every tensor) would drown the app's log
        llama_log_set({ _, _, _ in }, nil)
    }()

    private func unload() {
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        context = nil
        model = nil
        loadedPath = nil
    }

    private func open(_ path: String) throws {
        if loadedPath == path, model != nil, context != nil { return }
        unload()
        _ = Self.backend
        var params = llama_model_default_params()
        params.n_gpu_layers = 99
        guard let model = llama_model_load_from_file(path, params) else { throw Failure.unloadable }
        var settings = llama_context_default_params()
        settings.n_ctx = UInt32(Self.window)
        settings.n_batch = 512
        settings.n_ubatch = 512
        let threads = Int32(max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2)))
        settings.n_threads = threads
        settings.n_threads_batch = threads
        guard let context = llama_init_from_model(model, settings) else {
            llama_model_free(model)
            throw Failure.unloadable
        }
        self.model = model
        self.context = context
        loadedPath = path
    }

    private func run(path: String, system: String, prompt: String, length: Int, temperature: Double,
                     stop: StopFlag, onText: (@Sendable (String) -> Void)?) throws -> String {
        try open(path)
        defer { scheduleRelease() }
        guard let model, let context else { throw Failure.unloadable }
        let vocab = llama_model_get_vocab(model)
        var tokens = Self.tokens(of: Self.chat(model: model, system: system, prompt: prompt), vocab: vocab)
        guard !tokens.isEmpty else { throw Failure.failed("The request could not be read.") }
        guard tokens.count + length <= Int(llama_n_ctx(context)) else { throw Failure.tooLong }
        llama_memory_clear(llama_get_memory(context), true)

        let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())
        defer { llama_sampler_free(sampler) }
        if temperature <= 0 {
            llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        } else {
            llama_sampler_chain_add(sampler, llama_sampler_init_min_p(0.05, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(Float(temperature)))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 1 ... UInt32.max)))
        }

        let batch = Int(llama_n_batch(context))
        var at = 0
        while at < tokens.count {
            if stop.isSet { throw CancellationError() }
            let count = min(batch, tokens.count - at)
            let code = tokens.withUnsafeMutableBufferPointer {
                llama_decode(context, llama_batch_get_one($0.baseAddress! + at, Int32(count)))
            }
            guard code == 0 else { throw Failure.failed("The model stopped reading (\(code)).") }
            at += count
        }

        var bytes: [UInt8] = []
        var text = ""
        for _ in 0 ..< length {
            if stop.isSet { throw CancellationError() }
            var token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            bytes += Self.piece(token, vocab: vocab)
            if let whole = Self.decoded(bytes), whole != text {
                text = whole
                onText?(text)
            }
            let code = withUnsafeMutablePointer(to: &token) { llama_decode(context, llama_batch_get_one($0, 1)) }
            guard code == 0 else { throw Failure.failed("The model stopped writing (\(code)).") }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The request in the model's own chat format (the template in its file); ChatML when it has none it knows.
    private static func chat(model: OpaquePointer, system: String, prompt: String) -> String {
        let template = llama_model_chat_template(model, nil)
        let roles = [strdup("system"), strdup("user")]
        let contents = [strdup(system), strdup(prompt)]
        defer { (roles + contents).forEach { free($0) } }
        let messages = [llama_chat_message(role: roles[0], content: contents[0]),
                        llama_chat_message(role: roles[1], content: contents[1])]
        var buffer = [CChar](repeating: 0, count: 2 * (system.utf8.count + prompt.utf8.count) + 512)
        var size = llama_chat_apply_template(template, messages, 2, true, &buffer, Int32(buffer.count))
        if size > buffer.count {
            buffer = [CChar](repeating: 0, count: Int(size) + 1)
            size = llama_chat_apply_template(template, messages, 2, true, &buffer, Int32(buffer.count))
        }
        guard size > 0 else {
            return "<|im_start|>system\n\(system)<|im_end|>\n<|im_start|>user\n\(prompt)<|im_end|>\n<|im_start|>assistant\n"
        }
        return String(decoding: buffer[..<Int(size)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func tokens(of text: String, vocab: OpaquePointer?) -> [llama_token] {
        let length = Int32(text.utf8.count)
        var out = [llama_token](repeating: 0, count: Int(length) + 8)
        var count = llama_tokenize(vocab, text, length, &out, Int32(out.count), true, true)
        if count < 0, count != Int32.min {
            out = [llama_token](repeating: 0, count: Int(-count))
            count = llama_tokenize(vocab, text, length, &out, Int32(out.count), true, true)
        }
        return count > 0 ? Array(out[..<Int(count)]) : []
    }

    private static func piece(_ token: llama_token, vocab: OpaquePointer?) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if count < 0 {
            buffer = [CChar](repeating: 0, count: Int(-count))
            count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        }
        return count > 0 ? buffer[..<Int(count)].map { UInt8(bitPattern: $0) } : []
    }

    /// The text so far, short of a letter whose bytes have not all come yet (a token can end mid-letter).
    private static func decoded(_ bytes: [UInt8]) -> String? {
        for cut in 0 ... min(3, bytes.count) {
            if let text = String(bytes: bytes.dropLast(cut), encoding: .utf8) { return text }
        }
        return nil
    }
    #else
    private func unload() {}

    private func run(path: String, system: String, prompt: String, length: Int, temperature: Double,
                     stop: StopFlag, onText: (@Sendable (String) -> Void)?) throws -> String {
        throw Failure.unloadable
    }
    #endif
}
