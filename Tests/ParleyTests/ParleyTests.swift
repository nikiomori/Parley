import NaturalLanguage
import Testing
@testable import Parley

private let lock: [NLLanguage] = [.english, .french]

@Test func textDecidesDirectionNotLabel() {
    let r = LanguageResolver.resolve("Je ne trouve pas le fichier de configuration.", label: .english, lock: lock)
    #expect(r.from == .french)
    #expect(r.to == .english)
    #expect(r.mismatch)
}

@Test func primaryGoesToSecondLockedLanguage() {
    let r = LanguageResolver.resolve("Can we move the call to three in the afternoon?", label: .english, lock: lock)
    #expect(r.to == .french)
    #expect(!r.mismatch)
}

@Test func outsideTheLockGoesToPrimary() {
    let r = LanguageResolver.resolve("Bitte prüft, ob der Termin am Freitag noch passt.", label: nil, lock: lock)
    #expect(r.from == .german)
    #expect(r.to == .english)
}

@Test func neverEchoesTheInputLanguage() {
    let r = LanguageResolver.resolve("Je ne trouve pas le fichier de configuration.", label: nil, lock: lock, manualTarget: .french)
    #expect(r.to == .english)
}

@Test func keepLabelTrustsTheLabel() {
    let r = LanguageResolver.resolve("Je ne trouve pas le fichier de configuration.", label: .english, lock: lock, forceLabel: true)
    #expect(r.from == .english)
    #expect(r.to == .french)
    #expect(!r.mismatch)
}

@Test func parsesChatCompletionsStream() throws {
    #expect(try SSE.openAI(": OPENROUTER PROCESSING") == .none)
    #expect(try SSE.openAI(#"data: {"choices":[{"delta":{"content":"Bonjour"}}]}"#) == .text("Bonjour"))
    #expect(try SSE.openAI("data: [DONE]") == .done)
    #expect(throws: EngineError.api("Rate limited")) {
        try SSE.openAI(#"data: {"error":{"message":"Rate limited"}}"#)
    }
    #expect(Engine.error(status: 401, body: "", provider: .openAI) == .badKey(.openAI))
    #expect(Engine.error(status: 500, body: #"{"error":{"message":"Down"}}"#, provider: .gemini) == .http(500, "Down"))
}

@Test func parsesAnthropicStream() throws {
    #expect(try SSE.anthropic("event: content_block_delta") == .none)
    #expect(try SSE.anthropic(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hello"}}"#) == .text("Hello"))
    #expect(try SSE.anthropic(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"…"}}"#) == .none)
    #expect(try SSE.anthropic(#"data: {"type":"message_stop"}"#) == .done)
    #expect(throws: EngineError.refused) {
        try SSE.anthropic(#"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#)
    }
}

@Test func onlyOpenAIOffersASubscription() {
    // Claude and Google plans may not be used from other apps; only the ChatGPT plan is offered.
    #expect(Provider.grouped(.subscription) == [.chatGPT])
}

@Test func parsesChatGPTPlanStream() throws {
    #expect(try ChatGPTPlan.parse("event: response.output_text.delta") == .none)
    #expect(try ChatGPTPlan.parse(#"data: {"type":"response.output_text.delta","delta":"Hello"}"#) == .text("Hello"))
    #expect(try ChatGPTPlan.parse(#"data: {"type":"response.created","response":{}}"#) == .none)
    #expect(try ChatGPTPlan.parse(#"data: {"type":"response.completed","response":{}}"#) == .done)
    #expect(throws: EngineError.planLimit) {
        try ChatGPTPlan.parse(#"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded","message":"limit"}}}"#)
    }
    #expect(throws: EngineError.planBusy) {
        try ChatGPTPlan.parse(#"data: {"type":"error","code":"subscription_sharing_usage_unavailable","message":"later"}"#)
    }
}

@Test func mapsOpenAIPlanErrors() {
    #expect(PlanErrors.error(status: 429, body: #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#) == .planLimit)
    #expect(PlanErrors.error(status: 503, body: #"{"error":{"code":"subscription_sharing_user_unavailable"}}"#) == .planBusy)
    #expect(PlanErrors.error(status: 401, body: #"{"error":{"code":"subscription_sharing_invalid_user"}}"#) == .signInNeeded)
    #expect(PlanErrors.error(status: 403, body: #"{"detail":"Not available in your region"}"#) == .http(403, "Not available in your region"))
    if case .plan = PlanErrors.error(status: 403, body: #"{"error":{"code":"subscription_sharing_user_not_eligible"}}"#) {} else {
        Issue.record("not eligible should explain, not retry")
    }
}

@Test func signInHelpers() {
    // PKCE values and form bodies must be URL-safe; ID token claims are read from the payload.
    let token = ChatGPTAccount.randomToken(32)
    #expect(!token.contains("+") && !token.contains("/") && !token.contains("="))
    #expect(String(decoding: ChatGPTAccount.form(["redirect_uri": "http://127.0.0.1:1455/auth/callback"]), as: UTF8.self)
        == "redirect_uri=http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback")
    let payload = ChatGPTAccount.base64url(Data(#"{"nonce":"n1","email":"a@b.c"}"#.utf8))
    let claims = ChatGPTAccount.jwtClaims("x.\(payload).y")
    #expect(claims["nonce"] as? String == "n1")
    #expect(claims["email"] as? String == "a@b.c")
}

@Test func everyAPIProviderHasAKeyLinkAndAModel() {
    for provider in Provider.allCases where provider.needsKey {
        #expect(provider.keyURL != nil, "\(provider)")
        #expect(!provider.suggestedModels.isEmpty, "\(provider)")
    }
}

@Test func rendersMarkdownBlocks() {
    let text = MarkdownRender.attributed("### Title\nSome **bold** text.\n\n- one\n- two\n\n1. first").string
    #expect(text.contains("Title\nSome bold text."))
    #expect(text.contains("•  one\n•  two"))
    #expect(text.contains("1. first"))
}

/// Real translations through providers that need no API key, each optionally with a model:
/// PARLEY_LIVE=apple,ollama=qwen3:4b swift test --filter liveProviders
@Test(.enabled(if: ProcessInfo.processInfo.environment["PARLEY_LIVE"] != nil))
func liveProviders() async {
    let ids = ProcessInfo.processInfo.environment["PARLEY_LIVE"]!.split(separator: ",").map(String.init)
    for entry in ids {
        let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
        let id = parts[0], model = parts.count > 1 ? parts[1] : ""
        guard let provider = Provider(rawValue: id) else { Issue.record("Unknown provider \(id)"); continue }
        var text = ""
        do {
            for try await piece in Engine.stream(Route(provider: provider, model: model), text: "**Bonjour**, merci pour le retour rapide.", from: "French", to: "English") {
                text += piece
            }
            print("[\(id)] \(text)")
            #expect(text.lowercased().contains("thank"), "\(id): \(text)")
        } catch {
            print("[\(id)] failed: \(error.localizedDescription)")
            Issue.record("\(id): \(error.localizedDescription)")
        }
    }
}

@Test func loopbackServerReceivesTheRedirect() async throws {
    let server = try LoopbackServer()
    defer { server.stop() }
    let url = URL(string: "http://127.0.0.1:\(server.port)/auth/callback?code=abc&state=s1&client_id=oaiapp_1&scope=openid")!
    async let callback = server.waitForCallback()
    try await Task.sleep(for: .milliseconds(200))
    let (data, _) = try await URLSession.shared.data(from: url)
    let received = try await callback
    #expect(received["code"] == "abc" && received["state"] == "s1" && received["client_id"] == "oaiapp_1")
    #expect(String(decoding: data, as: UTF8.self).contains("signed in"))
}
