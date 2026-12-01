import Foundation

/// The machine Parley runs on, as the UI names it.
nonisolated enum Device {
    #if os(macOS)
    static let name = "Mac", system = "macOS", settings = "System Settings", panel = "the shelf"
    static let serverExample = "http://localhost:8080/v1"
    #else
    static let name = "iPad", system = "iPadOS", settings = "Settings", panel = "Parley"
    static let serverExample = "http://your-mac.local:11434/v1"
    #endif
}

/// Every way Parley can reach a model. API providers use your key; the ChatGPT plan uses OpenAI's
/// Sign in with ChatGPT; local ones never leave your Mac (or your network). Claude and Google plans
/// are not offered on purpose: only OpenAI permits using a subscription from another app.
nonisolated enum Provider: String, CaseIterable, Identifiable, Sendable {
    // APIs with your own key. Raw values are Keychain accounts: "openrouter" predates this list.
    case openRouter = "openrouter", openAI = "openai", anthropic, gemini, mistral, groq, deepSeek = "deepseek", xAI = "xai"
    // A ChatGPT Plus or Pro plan, through Sign in with ChatGPT.
    case chatGPT = "chatgpt"
    // On this Mac, or a server you run.
    case appleOnDevice = "apple", ollama, lmStudio = "lmstudio", custom

    enum Group: String, CaseIterable {
        case api = "API key", subscription = "Sign in"
        #if os(macOS)
        case local = "On this Mac"
        #else
        case local = "On this iPad or your network"
        #endif
    }

    enum Wire {
        case openAI(URL)       // Chat Completions; also Gemini, Mistral, Groq, DeepSeek, xAI, Ollama, LM Studio
        case anthropic
        case chatGPTPlan       // Responses API with the signed-in user's token
        case apple            // Foundation Models, on device
    }

    var id: String { rawValue }

    var group: Group {
        switch self {
        case .openRouter, .openAI, .anthropic, .gemini, .mistral, .groq, .deepSeek, .xAI: .api
        case .chatGPT: .subscription
        case .appleOnDevice, .ollama, .lmStudio, .custom: .local
        }
    }

    var name: String {
        switch self {
        case .openRouter: "OpenRouter"
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .gemini: "Google Gemini"
        case .mistral: "Mistral"
        case .groq: "Groq"
        case .deepSeek: "DeepSeek"
        case .xAI: "xAI"
        case .chatGPT: "ChatGPT plan"
        case .appleOnDevice: "Apple Intelligence, on device"
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .custom: "Custom (OpenAI-compatible)"
        }
    }

    var wire: Wire {
        switch self {
        case .openRouter: .openAI(URL(string: "https://openrouter.ai/api/v1")!)
        case .openAI: .openAI(URL(string: "https://api.openai.com/v1")!)
        case .anthropic: .anthropic
        case .gemini: .openAI(URL(string: "https://generativelanguage.googleapis.com/v1beta/openai")!)
        case .mistral: .openAI(URL(string: "https://api.mistral.ai/v1")!)
        case .groq: .openAI(URL(string: "https://api.groq.com/openai/v1")!)
        case .deepSeek: .openAI(URL(string: "https://api.deepseek.com/v1")!)
        case .xAI: .openAI(URL(string: "https://api.x.ai/v1")!)
        case .chatGPT: .chatGPTPlan
        case .appleOnDevice: .apple
        case .ollama: .openAI(URL(string: "http://localhost:11434/v1")!)
        case .lmStudio: .openAI(URL(string: "http://localhost:1234/v1")!)
        case .custom: .openAI(URL(string: UserDefaults.standard.string(forKey: Pref.customBaseURL) ?? "") ?? URL(string: "http://localhost:8080/v1")!)
        }
    }

    var needsKey: Bool { group == .api }
    var acceptsKey: Bool { needsKey || self == .custom }

    var keyURL: URL? {
        switch self {
        case .openRouter: URL(string: "https://openrouter.ai/keys")
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        case .mistral: URL(string: "https://console.mistral.ai/api-keys")
        case .groq: URL(string: "https://console.groq.com/keys")
        case .deepSeek: URL(string: "https://platform.deepseek.com/api_keys")
        case .xAI: URL(string: "https://console.x.ai")
        default: nil
        }
    }

    /// Starting points only; "Load models" asks the provider for its current list.
    var suggestedModels: [String] {
        switch self {
        // By Artificial Analysis' Intelligence Index against cost per task (Dec 2026).
        case .openRouter: ["openai/gpt-6.1-terra", "openai/gpt-6.2-sol", "google/gemini-4-hydrogen", "anthropic/claude-haiku-5.5", "anthropic/claude-sonnet-5.5"]
        case .openAI: ["gpt-6.1-terra", "gpt-6.2-sol", "gpt-6-luna"]
        case .anthropic: ["claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-5-5"]
        case .gemini: ["gemini-4-carbon", "gemini-3.8-flash"]
        case .mistral: ["mistral-small-latest", "mistral-large-4-0"]
        case .groq: ["openai/gpt-oss-120b", "llama-3.3-70b-versatile"]
        case .deepSeek: ["deepseek-flash", "deepseek-v4-pro"]
        case .xAI: ["grok-4.7"]
        case .ollama: ["qwen3.5:4b", "translategemma:4b"]
        default: []
        }
    }

    /// Setup notes shown under the provider in Settings, and when a local server isn't running.
    var setup: String? {
        switch self {
        case .chatGPT: "Uses your ChatGPT Plus or Pro plan. Usage counts toward your plan's limits, which you can manage in ChatGPT."
        case .appleOnDevice: "Needs \(Device.system) 26 or later with Apple Intelligence turned on. Free, private, works offline; best with shorter text."
        case .ollama: "Run ollama serve, then ollama pull a model."
        case .lmStudio: "Start the local server in LM Studio's Developer tab."
        case .custom: "Any server that speaks the OpenAI Chat Completions API."
        default: nil
        }
    }

    /// Servers known to accept `stream_options.include_usage`. Others may send usage anyway; it's read if so.
    var asksForUsage: Bool { [.openRouter, .openAI, .groq, .deepSeek, .xAI].contains(self) }

    /// Models these suggestions used to offer, and what replaces each. Local models stay: they're installed.
    static let retiredModels = [
        "google/gemini-2.5-flash": "google/gemini-4-hydrogen", "anthropic/claude-sonnet-4.5": "anthropic/claude-sonnet-5.5",
        "openai/gpt-5-mini": "openai/gpt-6.1-terra", "gpt-5-mini": "gpt-6.1-terra", "gpt-5": "gpt-6.2-sol",
        "gemini-2.5-flash": "gemini-3.8-flash", "gemini-2.5-pro": "gemini-3.8-flash",
        "mistral-large-latest": "mistral-large-4-0", "deepseek-chat": "deepseek-flash", "grok-3-mini": "grok-4.7",
    ]

    static func grouped(_ group: Group) -> [Provider] { allCases.filter { $0.group == group && !unreachable.contains($0) } }

    #if os(macOS)
    private static let unreachable: [Provider] = []
    #else
    /// Ollama and LM Studio answer on localhost, which on an iPad is the iPad itself. Custom, with the server's address, reaches them.
    private static let unreachable: [Provider] = [.ollama, .lmStudio]
    #endif
}

/// One slot in the shelf's Fast / Quality switch: a provider and a model.
struct Route: Equatable {
    var provider: Provider
    var model: String

    enum Slot: String { case fast, quality }

    static func load(_ slot: Slot) -> Route {
        let defaults = UserDefaults.standard
        let provider = Provider(rawValue: defaults.string(forKey: Pref.provider(slot)) ?? "") ?? .openRouter
        return Route(provider: provider, model: defaults.string(forKey: Pref.model(slot)) ?? "")
    }

    var label: String { model.isEmpty ? provider.name : "\(provider.name) · \(model)" }

    /// The model actually asked for: the chosen one, else the provider's first suggestion.
    var effectiveModel: String { model.isEmpty ? (provider.suggestedModels.first ?? "") : model }
}
