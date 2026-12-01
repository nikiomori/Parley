import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum EngineError: LocalizedError, Equatable {
    case noKey(Provider), badKey(Provider), noCredits(Provider)
    case http(Int, String)
    case api(String)
    case refused
    case noModel(Provider)
    case notInstalled(Provider)
    case cli(String)
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .noKey(let p): "Add your \(p.name) key to translate."
        case .badKey(let p): "\(p.name) rejected the key."
        case .noCredits(let p): "Your \(p.name) balance is empty."
        case .http(let code, let message): message.isEmpty ? "The provider answered with error \(code)." : "Error \(code): \(message)"
        case .api(let message): message
        case .refused: "The model declined to translate this text."
        case .noModel(let p): "Choose a \(p.name) model in Settings."
        case .notInstalled(let p): p.setup ?? "\(p.name) isn't installed."
        case .cli(let message): message
        case .unavailable(let message): message
        }
    }

    /// The provider whose key the user should enter, if that's the fix.
    var keyProvider: Provider? {
        switch self {
        case .noKey(let p), .badKey(let p): p
        default: nil
        }
    }
}

/// One translation, from any provider, as a stream of text pieces.
enum Engine {
    static func prompt(from: String, to: String) -> String {
        """
        Translate the user's text from \(from) into \(to). It may contain words or sentences in other \
        languages: translate all of it into \(to). Keep the Markdown exactly: headings, lists, emphasis, \
        links, tables, line breaks. Do not translate code spans, code blocks, URLs, @mentions or emoji. \
        Output only the translation, with no preamble, quotes or notes.
        """
    }

    static func stream(_ route: Route, text: String, from: String, to: String) -> AsyncThrowingStream<String, Error> {
        let provider = route.provider
        let system = prompt(from: from, to: to)
        let key = Keychain.read(provider)
        let model = route.model.isEmpty ? (provider.suggestedModels.first ?? "") : route.model
        if provider.needsKey, key == nil { return failed(.noKey(provider)) }

        switch provider.wire {
        case .openAI(let base):
            guard !model.isEmpty else { return failed(.noModel(provider)) }
            var request = URLRequest(url: base.appendingPathComponent("chat/completions"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            if provider == .openRouter { request.setValue("Parley", forHTTPHeaderField: "X-Title") }
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "model": model, "stream": true,
                "messages": [["role": "system", "content": system], ["role": "user", "content": text]],
            ])
            return events(request, provider: provider, parse: SSE.openAI)

        case .anthropic:
            return events(Anthropic.request(key: key ?? "", model: model, system: system, text: text), provider: provider, parse: SSE.anthropic)

        case .cli(let tool):
            return CLI.stream(provider, tool: tool, model: route.model, system: system, text: text)

        case .apple:
            return AppleModel.stream(system: system, text: text)
        }
    }

    static func failed(_ error: EngineError) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: error) }
    }

    /// Server-sent events over HTTP, decoded line by line.
    static func events(_ request: URLRequest, provider: Provider, parse: @escaping (String) throws -> SSE.Event) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else {
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        throw error(status: status, body: body, provider: provider)
                    }
                    for try await line in bytes.lines {
                        switch try parse(line) {
                        case .text(let piece): continuation.yield(piece)
                        case .done: continuation.finish(); return
                        case .none: continue
                        }
                    }
                    continuation.finish()
                } catch let error as URLError where error.code == .cannotConnectToHost && provider.group == .local {
                    continuation.finish(throwing: EngineError.unavailable("\(provider.name) isn't running. \(provider.setup ?? "")"))
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func error(status: Int, body: String, provider: Provider) -> EngineError {
        switch status {
        case 401, 403: return .badKey(provider)
        case 402: return .noCredits(provider)
        default: return .http(status, SSE.errorMessage(body))
        }
    }

    /// The provider's current model list, for the picker in Settings.
    static func models(_ provider: Provider) async throws -> [String] {
        let key = Keychain.read(provider)
        var request: URLRequest
        switch provider.wire {
        case .openAI(let base):
            request = URLRequest(url: base.appendingPathComponent("models"))
            if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        case .anthropic:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
            Anthropic.headers(&request, key: key ?? "")
        default:
            return provider.suggestedModels
        }
        if provider.needsKey, key == nil { throw EngineError.noKey(provider) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw error(status: status, body: String(decoding: data, as: UTF8.self), provider: provider) }
        struct List: Decodable { struct Model: Decodable { var id: String }; var data: [Model] }
        // Gemini's OpenAI-compatible list names models "models/gemini-…"; chat takes the bare id.
        return try JSONDecoder().decode(List.self, from: data).data.map { $0.id.replacingOccurrences(of: "models/", with: "") }.sorted()
    }
}

/// Anthropic's Messages API over raw HTTP (Swift has no official SDK).
enum Anthropic {
    /// Models that take `output_config.effort` and server-side refusal fallbacks.
    static func isCurrent(_ model: String) -> Bool {
        ["claude-opus-5", "claude-sonnet-5", "claude-haiku-5", "claude-fable-5", "claude-mythos-5"].contains { model.hasPrefix($0) }
    }

    static func headers(_ request: inout URLRequest, key: String) {
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
    }

    static func request(key: String, model: String, system: String, text: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        headers(&request, key: key)
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        var body: [String: Any] = [
            "model": model, "max_tokens": 16000, "stream": true, "system": system,
            "messages": [["role": "user", "content": text]],
        ]
        if isCurrent(model) {
            body["output_config"] = ["effort": "low"] // translation is a simple task; low effort keeps it fast
            // If a safety classifier declines, retry on the right fallback model server-side.
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }
}

/// Server-sent event lines from Chat Completions and from Anthropic's Messages API.
enum SSE {
    enum Event: Equatable { case text(String), done, none }

    private struct Chunk: Decodable {
        struct Choice: Decodable { struct Delta: Decodable { var content: String? }; var delta: Delta? }
        struct Delta: Decodable { var type: String?; var text: String?; var stop_reason: String? }
        struct APIError: Decodable { var message: String }
        var type: String?
        var choices: [Choice]?
        var delta: Delta?
        var error: APIError?
    }

    private static func payload(_ line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil } // ": keep-alive" comments and "event:" lines
        return line.dropFirst(5).trimmingCharacters(in: .whitespaces)
    }

    static func openAI(_ line: String) throws -> Event {
        guard let payload = payload(line) else { return .none }
        if payload == "[DONE]" { return .done }
        let chunk = try JSONDecoder().decode(Chunk.self, from: Data(payload.utf8))
        if let error = chunk.error { throw EngineError.api(error.message) }
        if let text = chunk.choices?.first?.delta?.content, !text.isEmpty { return .text(text) }
        return .none
    }

    static func anthropic(_ line: String) throws -> Event {
        guard let payload = payload(line) else { return .none }
        let chunk = try JSONDecoder().decode(Chunk.self, from: Data(payload.utf8))
        switch chunk.type {
        case "content_block_delta" where chunk.delta?.type == "text_delta":
            return .text(chunk.delta?.text ?? "")
        case "message_delta" where chunk.delta?.stop_reason == "refusal":
            throw EngineError.refused
        case "message_stop":
            return .done
        case "error":
            throw EngineError.api(chunk.error?.message ?? "Anthropic returned an error.")
        default:
            return .none
        }
    }

    /// `{"error":{"message":…}}`, the shape both APIs use for failed requests.
    static func errorMessage(_ body: String) -> String {
        (try? JSONDecoder().decode(Chunk.self, from: Data(body.utf8)))?.error?.message ?? ""
    }
}

/// Subscriptions through the vendor's own CLI, run from the user's login shell so PATH matches Terminal.
/// The text goes in on stdin and never touches a command line.
enum CLI {
    static func arguments(_ provider: Provider, model: String, system: String) -> [String] {
        let pick = model.isEmpty ? [] : ["--model", model]
        switch provider {
        case .claudeCode:
            return ["-p", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
                    "--system-prompt", system, "--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence",
                    "--disallowedTools", "Bash Edit Write Read Glob Grep WebFetch WebSearch Task NotebookEdit TodoWrite"] + pick
        case .chatGPT:
            return ["exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only", "--color", "never",
                    "-c", "model_reasoning_effort=\"low\""] + pick + ["-"]
        default: // Gemini CLI appends stdin to the -p prompt
            return ["-p", system + "\n\nThe text to translate follows."] + pick
        }
    }

    /// Codex has no system prompt flag, so its instructions travel with the text.
    static func input(_ provider: Provider, system: String, text: String) -> String {
        provider == .chatGPT ? "\(system)\n\nText to translate, between the markers:\n<<<\n\(text)\n>>>\n" : text
    }

    /// Claude Code's stream-json: text deltas while streaming, one result line at the end.
    static func claudeLine(_ line: String) throws -> String? {
        struct Line: Decodable {
            struct Event: Decodable { struct Delta: Decodable { var type: String?; var text: String? }; var type: String?; var delta: Delta? }
            var type: String?
            var event: Event?
            var is_error: Bool?
            var result: String?
        }
        guard let parsed = try? JSONDecoder().decode(Line.self, from: Data(line.utf8)) else { return nil }
        if parsed.type == "result", parsed.is_error == true { throw EngineError.cli(parsed.result ?? "Claude Code failed.") }
        guard parsed.type == "stream_event", parsed.event?.type == "content_block_delta", parsed.event?.delta?.type == "text_delta" else { return nil }
        return parsed.event?.delta?.text
    }

    static func stream(_ provider: Provider, tool: String, model: String, system: String, text: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", #"exec "$0" "$@""#, tool] + arguments(provider, model: model, system: system)
            process.currentDirectoryURL = FileManager.default.temporaryDirectory // nothing for an agent to read
            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr

            let task = Task {
                do {
                    try process.run()
                    // Drain stderr alongside stdout: a full pipe would stall the CLI.
                    let errors = Task.detached { stderr.fileHandleForReading.readDataToEndOfFile() }
                    stdin.fileHandleForWriting.write(Data(input(provider, system: system, text: text).utf8))
                    try? stdin.fileHandleForWriting.close()
                    var first = true
                    for try await line in stdout.fileHandleForReading.bytes.lines {
                        if provider == .claudeCode {
                            if let piece = try claudeLine(line) { continuation.yield(piece) }
                        } else {
                            continuation.yield((first ? "" : "\n") + line)
                            first = false
                        }
                    }
                    process.waitUntilExit()
                    let status = process.terminationStatus
                    if status == 127 { throw EngineError.notInstalled(provider) }
                    if status != 0 {
                        let message = String(decoding: await errors.value, as: UTF8.self)
                            .split(separator: "\n").suffix(3).joined(separator: "\n")
                        throw EngineError.cli(message.isEmpty ? "\(provider.name) exited with status \(status). \(provider.setup ?? "")" : message)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                if process.isRunning { process.terminate() }
            }
        }
    }

    /// Where the CLI is, as the login shell sees it; nil if it isn't installed.
    static func locate(_ tool: String) async -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", #"command -v "$0""#, tool]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = await Task.detached { out.fileHandleForReading.readDataToEndOfFile() }.value
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }
}

/// Apple's Foundation Models, on device (macOS 26). Private Cloud Compute is left out: on macOS 27.2
/// it fails for this app with an unexplained LanguageModelError, likely pending an entitlement.
enum AppleModel {
    static func stream(system: String, text: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    #if canImport(FoundationModels)
                    guard #available(macOS 26, *) else { throw EngineError.unavailable("Apple's model needs macOS 26 or later.") }
                    // Permissive guardrails are Apple's setting for transforming user text, like translation.
                    let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
                    if case .unavailable(let reason) = model.availability {
                        throw EngineError.unavailable("Apple Intelligence isn't available (\(reason)). Turn it on in System Settings.")
                    }
                    let session = LanguageModelSession(model: model, instructions: system)
                    // Snapshots are cumulative; pass on only what's new.
                    // ponytail: a snapshot that rewrites earlier text is skipped, not re-rendered.
                    var sent = ""
                    for try await snapshot in session.streamResponse(to: text) {
                        let full = snapshot.content
                        if full.hasPrefix(sent) { continuation.yield(String(full.dropFirst(sent.count))) }
                        sent = full
                    }
                    continuation.finish()
                    #else
                    throw EngineError.unavailable("This build doesn't include Apple's models.")
                    #endif
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
