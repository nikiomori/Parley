import Foundation

/// Tokens one request used, as the provider reported them, and its cost when the provider states it
/// (OpenRouter does, in dollars).
nonisolated struct Usage: Equatable, Sendable {
    var input = 0
    var output = 0
    var cost: Double?

    /// Providers report usage in parts (Anthropic: input at the start, output at the end).
    mutating func merge(_ other: Usage) {
        input = max(input, other.input)
        output = max(output, other.output)
        cost = other.cost ?? cost
    }
}

/// What a translation stream carries: text as it arrives, and token usage when the provider reports it.
nonisolated enum Piece: Equatable, Sendable {
    case text(String)
    case usage(Usage)
}

extension SSE {
    /// Token usage in a stream line, in any of the wire formats: Chat Completions' `usage` (Groq's
    /// `x_groq.usage`), Anthropic's message_start and message_delta, the Responses API's `response.usage`.
    static func usage(_ line: String) -> Usage? {
        guard line.hasPrefix("data:"), line.contains("usage") else { return nil }
        struct Counts: Decodable {
            var prompt_tokens: Int?, completion_tokens: Int?, input_tokens: Int?, output_tokens: Int?, cost: Double?
        }
        struct Holder: Decodable { var usage: Counts? }
        struct Line: Decodable { var usage: Counts?; var message: Holder?; var response: Holder?; var x_groq: Holder? }
        let payload = Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8)
        guard let line = try? JSONDecoder().decode(Line.self, from: payload),
              let c = line.usage ?? line.message?.usage ?? line.response?.usage ?? line.x_groq?.usage else { return nil }
        return Usage(input: c.prompt_tokens ?? c.input_tokens ?? 0, output: c.completion_tokens ?? c.output_tokens ?? 0, cost: c.cost)
    }
}

/// One finished translation, as the usage statistics keep it.
nonisolated struct UsageRecord: Codable, Equatable, Sendable {
    var date: Date
    var provider: String
    var model: String
    var input: Int
    var output: Int
    /// Dollars, when the provider reported the cost itself.
    var cost: Double?
}

/// The last 30 days of translations, kept in UserDefaults on this Mac only.
nonisolated enum UsageLog {
    static let days = 30

    static func decode(_ data: Data) -> [UsageRecord] {
        (try? JSONDecoder().decode([UsageRecord].self, from: data)) ?? []
    }

    static var records: [UsageRecord] { decode(UserDefaults.standard.data(forKey: Pref.usageLog) ?? Data()) }

    // ponytail: the whole log is re-encoded on each translation; fine at 30 days, a file or SQLite past that.
    static func add(_ record: UsageRecord) {
        let cutoff = record.date.addingTimeInterval(-Double(days) * 86400)
        let kept = records.filter { $0.date >= cutoff } + [record]
        UserDefaults.standard.set(try? JSONEncoder().encode(kept), forKey: Pref.usageLog)
    }

    static func reset() { UserDefaults.standard.removeObject(forKey: Pref.usageLog) }

    /// Start of a period: today since midnight, otherwise the last `days` days.
    static func since(days: Int, now: Date = .now) -> Date {
        days <= 1 ? Calendar.current.startOfDay(for: now) : now.addingTimeInterval(-Double(days) * 86400)
    }
}

/// What one translation cost, or why there's no figure.
nonisolated enum Cost: Equatable {
    case dollars(Double)
    /// On this Mac or a local server.
    case free
    /// The ChatGPT plan: no per-request price, it counts toward the plan.
    case plan
    /// No price known: the token count, never a guess.
    case tokens(Int)
    /// The provider reported no usage.
    case unknown

    /// For the shelf's status line. The plan has its own "Using ChatGPT plan" label.
    var label: String? {
        switch self {
        case .dollars(let amount): Pricing.format(amount)
        case .free: "free"
        case .tokens(let count): "\(count) tokens"
        case .plan, .unknown: nil
        }
    }
}

/// Prices the user sets per model, and the cost of a translation from its token counts.
nonisolated enum Pricing {
    /// Dollars per million tokens.
    struct Rate: Codable, Equatable { var input: Double; var output: Double }

    static func key(_ provider: Provider, _ model: String) -> String { "\(provider.rawValue)/\(model)" }

    private static var rates: [String: Rate] {
        guard let data = UserDefaults.standard.data(forKey: Pref.prices) else { return [:] }
        return (try? JSONDecoder().decode([String: Rate].self, from: data)) ?? [:]
    }

    static func rate(_ provider: Provider, _ model: String) -> Rate? { rates[key(provider, model)] }

    static func setRate(_ rate: Rate?, _ provider: Provider, _ model: String) {
        var all = rates
        all[key(provider, model)] = rate
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Pref.prices)
    }

    /// Providers that charge per request without saying how much in the reply: these take a price.
    static func needsPrice(_ provider: Provider) -> Bool {
        (provider.needsKey && provider != .openRouter) || provider == .custom
    }

    static func cost(_ record: UsageRecord) -> Cost {
        let provider = Provider(rawValue: record.provider)
        switch provider {
        case .appleOnDevice?, .ollama?, .lmStudio?: return .free
        case .chatGPT?: return .plan
        default: break
        }
        if let reported = record.cost { return .dollars(reported) }
        if let provider, let rate = rate(provider, record.model) {
            return .dollars((Double(record.input) * rate.input + Double(record.output) * rate.output) / 1_000_000)
        }
        let tokens = record.input + record.output
        return tokens > 0 ? .tokens(tokens) : .unknown
    }

    /// How the cost was worked out, for the status line's tooltip.
    static func breakdown(_ record: UsageRecord) -> String? {
        let provider = Provider(rawValue: record.provider)
        let tokens = "\(record.input) in, \(record.output) out"
        switch cost(record) {
        case .dollars where record.cost != nil:
            return "Cost reported by \(provider?.name ?? record.provider). Tokens: \(tokens)."
        case .dollars:
            guard let provider, let rate = rate(provider, record.model) else { return nil }
            return "\(record.input) tokens in × $\(rate.input.formatted()) + \(record.output) out × $\(rate.output.formatted()), per 1M tokens"
        case .tokens:
            return "Tokens: \(tokens). Set this model's price in Settings › Usage to see the cost."
        case .free:
            return record.input + record.output > 0 ? "Free. Tokens: \(tokens)." : "Free."
        case .plan:
            return "Counts toward your ChatGPT plan. Tokens: \(tokens)."
        case .unknown:
            return nil
        }
    }

    /// Cents for most amounts; tiny ones to their first significant digit ($0.0003), never "$0.00".
    static func format(_ amount: Double) -> String {
        guard amount > 0, amount < 0.01 else { return String(format: "$%.2f", amount) }
        let places = Int(floor(-log10(amount))) + 1
        return String(format: "$%.\(places)f", amount)
    }

    static func name(_ record: UsageRecord) -> String {
        let provider = Provider(rawValue: record.provider)?.name ?? record.provider
        return record.model.isEmpty ? provider : "\(provider) · \(record.model)"
    }
}
