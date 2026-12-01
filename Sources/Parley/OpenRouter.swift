import Foundation

enum OpenRouterError: LocalizedError, Equatable {
    case noKey, badKey, noCredits
    case http(Int, String)
    case api(String)

    var errorDescription: String? {
        switch self {
        case .noKey: "Add your OpenRouter key to translate."
        case .badKey: "OpenRouter rejected the key."
        case .noCredits: "Your OpenRouter balance is empty."
        case .http(let code, let message): message.isEmpty ? "OpenRouter error \(code)." : "OpenRouter error \(code): \(message)"
        case .api(let message): message
        }
    }

    var needsKey: Bool { self == .noKey || self == .badKey }
}

/// One streamed chat completion per translation. Fallback models are retried by OpenRouter, not here.
struct OpenRouter {
    var key: String
    var models: [String]

    static let endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    static func systemPrompt(from: String, to: String) -> String {
        """
        Translate the user's text from \(from) into \(to). It may contain words or sentences in other \
        languages: translate all of it into \(to). Keep the Markdown exactly: headings, lists, emphasis, \
        links, tables, line breaks. Do not translate code spans, code blocks, URLs, @mentions or emoji. \
        Output only the translation, with no preamble, quotes or notes.
        """
    }

    func request(text: String, from: String, to: String) throws -> URLRequest {
        struct Message: Encodable { var role: String; var content: String }
        struct Body: Encodable {
            var models: [String]
            var stream = true
            var temperature = 0.2
            var messages: [Message]
        }
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Parley", forHTTPHeaderField: "X-Title")
        request.httpBody = try JSONEncoder().encode(Body(models: models, messages: [
            Message(role: "system", content: Self.systemPrompt(from: from, to: to)),
            Message(role: "user", content: text),
        ]))
        return request
    }

    func stream(text: String, from: String, to: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request(text: text, from: from, to: to))
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else {
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        throw Self.error(status: status, body: body)
                    }
                    for try await line in bytes.lines {
                        switch try SSE.parse(line) {
                        case .text(let piece): continuation.yield(piece)
                        case .done: continuation.finish(); return
                        case .none: continue
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func error(status: Int, body: String) -> OpenRouterError {
        switch status {
        case 401: return .badKey
        case 402: return .noCredits
        default:
            let message = (try? JSONDecoder().decode(SSE.Chunk.self, from: Data(body.utf8)))?.error?.message ?? ""
            return .http(status, message)
        }
    }
}

/// Server-sent events from OpenRouter: `data: {json}` lines, `: comment` keep-alives, `data: [DONE]`.
enum SSE {
    enum Event: Equatable { case text(String), done, none }

    struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { var content: String? }
            var delta: Delta?
        }
        struct APIError: Decodable { var message: String }
        var choices: [Choice]?
        var error: APIError?
    }

    static func parse(_ line: String) throws -> Event {
        guard line.hasPrefix("data:") else { return .none }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { return .done }
        let chunk = try JSONDecoder().decode(Chunk.self, from: Data(payload.utf8))
        if let error = chunk.error { throw OpenRouterError.api(error.message) }
        if let text = chunk.choices?.first?.delta?.content, !text.isEmpty { return .text(text) }
        return .none
    }
}
