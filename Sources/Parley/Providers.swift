import Foundation

/// Every way Parley can reach a model. API providers use your key; subscriptions run the vendor's
/// own CLI, signed in with your plan; local ones never leave your Mac (or your network).
nonisolated enum Provider: String, CaseIterable, Identifiable, Sendable {
    // APIs with your own key. Raw values are Keychain accounts: "openrouter" predates this list.
    case openRouter = "openrouter", openAI = "openai", anthropic, gemini, mistral, groq, deepSeek = "deepseek", xAI = "xai"
    // Subscriptions, through the vendor's official CLI.
    case chatGPT = "codex", claudeCode = "claude-code", geminiCLI = "gemini-cli"
    // On this Mac, or a server you run.
    case appleOnDevice = "apple", ollama, lmStudio = "lmstudio", custom

    enum Group: String, CaseIterable { case api = "API key", subscription = "Subscription", local = "On this Mac" }

    enum Wire {
        case openAI(URL)       // Chat Completions; also Gemini, Mistral, Groq, DeepSeek, xAI, Ollama, LM Studio
        case anthropic
        case cli(String)       // the executable's name
        case apple            // Foundation Models, on device
    }

    var id: String { rawValue }

    var group: Group {
        switch self {
        case .openRouter, .openAI, .anthropic, .gemini, .mistral, .groq, .deepSeek, .xAI: .api
        case .chatGPT, .claudeCode, .geminiCLI: .subscription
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
        case .chatGPT: "ChatGPT plan (Codex CLI)"
        case .claudeCode: "Claude plan (Claude Code)"
        case .geminiCLI: "Google account (Gemini CLI)"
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
        case .chatGPT: .cli("codex")
        case .claudeCode: .cli("claude")
        case .geminiCLI: .cli("gemini")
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
        case .openRouter: ["google/gemini-2.5-flash", "anthropic/claude-sonnet-4.5", "openai/gpt-5-mini"]
        case .openAI: ["gpt-5-mini", "gpt-5"]
        case .anthropic: ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]
        case .gemini: ["gemini-2.5-flash", "gemini-2.5-pro"]
        case .mistral: ["mistral-small-latest", "mistral-large-latest"]
        case .groq: ["llama-3.3-70b-versatile"]
        case .deepSeek: ["deepseek-chat"]
        case .xAI: ["grok-3-mini"]
        case .claudeCode: ["sonnet", "opus", "haiku"]
        case .ollama: ["llama3.2", "qwen2.5"]
        default: []
        }
    }

    /// What to tell someone whose CLI is missing or signed out.
    var setup: String? {
        switch self {
        case .chatGPT: "Install the Codex CLI (npm install -g @openai/codex) and run codex login to sign in with ChatGPT. Slower than an API: Codex runs as an agent."
        case .claudeCode: "Install Claude Code (npm install -g @anthropic-ai/claude-code) and run claude once to sign in with your Claude plan."
        case .geminiCLI: "Install the Gemini CLI (npm install -g @google/gemini-cli) and run gemini once to sign in with your Google account."
        case .appleOnDevice: "Needs macOS 26 or later with Apple Intelligence turned on. Free, private, works offline; best with shorter text."
        case .ollama: "Run ollama serve, then ollama pull a model."
        case .lmStudio: "Start the local server in LM Studio's Developer tab."
        case .custom: "Any server that speaks the OpenAI Chat Completions API."
        default: nil
        }
    }

    static func grouped(_ group: Group) -> [Provider] { allCases.filter { $0.group == group } }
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
}
