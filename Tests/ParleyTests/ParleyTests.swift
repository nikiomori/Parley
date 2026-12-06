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
    // A length stop is not a clean finish, and the text in the same chunk is kept.
    #expect(try SSE.openAI(#"data: {"choices":[{"delta":{"content":" end"},"finish_reason":"length"}]}"#) == .cutOff(" end"))
    #expect(try SSE.openAI(#"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#) == .none)
    #expect(Engine.error(status: 401, body: "", provider: .openAI) == .badKey(.openAI))
    #expect(Engine.error(status: 500, body: #"{"error":{"message":"Down"}}"#, provider: .gemini) == .http(500, "Down"))
}

@Test func parsesAnthropicStream() throws {
    #expect(try SSE.anthropic("event: content_block_delta") == .none)
    #expect(try SSE.anthropic(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hello"}}"#) == .text("Hello"))
    #expect(try SSE.anthropic(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"…"}}"#) == .none)
    #expect(try SSE.anthropic(#"data: {"type":"message_stop"}"#) == .done)
    #expect(try SSE.anthropic(#"data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}"#) == .cutOff(""))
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
    #expect(try ChatGPTPlan.parse(#"data: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}"#) == .cutOff(""))
    // An unknown code in a stream has no HTTP status: never "Error 0: …".
    #expect(throws: EngineError.plan("Something new")) {
        try ChatGPTPlan.parse(#"data: {"type":"error","code":"brand_new_code","message":"Something new"}"#)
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
    // Table rows stay rows: cells split by tabs, one row per line.
    #expect(MarkdownRender.attributed("| A | B |\n|---|---|\n| 1 | 2 |\n\nAfter").string == "A\tB\n1\t2\nAfter")
}

@Test func cancelledTranslationNeverLeaksIntoTheNext() async {
    let c = TranslationController()
    c.input = "Bonjour tout le monde"
    c.record = { _ in }
    var calls = 0
    c.stream = { _, _, _, _, _ in
        calls += 1
        let first = calls == 1
        return AsyncThrowingStream { continuation in
            // A cancelled stream still hands over what it had buffered.
            if first { continuation.yield(.text("old ")) } else { continuation.yield(.text("new")); continuation.finish() }
        }
    }
    c.translate()
    c.translate() // cancels the first before it has run
    for _ in 0..<1000 where c.phase == .streaming { await Task.yield() }
    #expect(c.output == "new")
    #expect(c.phase == .done)
}

@Test func outputLimitKeepsTheTextAndFlagsIt() async {
    let c = TranslationController()
    c.input = "Bonjour tout le monde"
    c.record = { _ in }
    c.stream = { _, _, _, _, _ in
        AsyncThrowingStream { $0.yield(.text("Hello every")); $0.finish(throwing: EngineError.cutOff) }
    }
    c.translate()
    for _ in 0..<1000 where c.phase == .streaming { await Task.yield() }
    #expect(c.phase == .done && c.cutOff && c.output == "Hello every")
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
            var usage = Usage()
            for try await piece in Engine.stream(Route(provider: provider, model: model), text: "**Bonjour**, merci pour le retour rapide.", from: "French", to: "English") {
                switch piece {
                case .text(let part): text += part
                case .usage(let reported): usage.merge(reported)
                }
            }
            print("[\(id)] \(text) · \(usage.input) in, \(usage.output) out")
            #expect(text.lowercased().contains("thank"), "\(id): \(text)")
        } catch {
            print("[\(id)] failed: \(error.localizedDescription)")
            Issue.record("\(id): \(error.localizedDescription)")
        }
    }
}

@Test func loopbackServerReceivesTheRedirect() async throws {
    // Holding 1455, as Codex's sign-in does, moves the server to the next port.
    let busy = try await LoopbackServer.start()
    defer { busy.stop() }
    let server = try await LoopbackServer.start()
    defer { server.stop() }
    #expect(server.port != busy.port)
    let url = URL(string: "http://127.0.0.1:\(server.port)/auth/callback?code=abc&state=s1&client_id=oaiapp_1&scope=openid")!
    async let callback = server.waitForCallback()
    try await Task.sleep(for: .milliseconds(200))
    let (data, _) = try await URLSession.shared.data(from: url)
    let received = try await callback
    #expect(received["code"] == "abc" && received["state"] == "s1" && received["client_id"] == "oaiapp_1")
    #expect(String(decoding: data, as: UTF8.self).contains("signed in"))
}

@Test func readsTokenUsageFromEveryStream() {
    // Chat Completions: the final chunk, with OpenRouter's own cost.
    #expect(SSE.usage(#"data: {"choices":[],"usage":{"prompt_tokens":412,"completion_tokens":398,"cost":0.0003}}"#)
        == Usage(input: 412, output: 398, cost: 0.0003))
    #expect(SSE.usage(#"data: {"choices":[{"delta":{"content":"usage"}}],"usage":null}"#) == nil)
    #expect(SSE.usage(#"data: {"x_groq":{"usage":{"prompt_tokens":5,"completion_tokens":7}}}"#) == Usage(input: 5, output: 7))
    // Anthropic: input at the start, output at the end; merged they make one request.
    var anthropic = Usage()
    anthropic.merge(SSE.usage(#"data: {"type":"message_start","message":{"usage":{"input_tokens":412,"output_tokens":1}}}"#)!)
    anthropic.merge(SSE.usage(#"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":398}}"#)!)
    #expect(anthropic == Usage(input: 412, output: 398))
    // Responses API (ChatGPT plan).
    #expect(SSE.usage(#"data: {"type":"response.completed","response":{"usage":{"input_tokens":9,"output_tokens":4}}}"#)
        == Usage(input: 9, output: 4))
}

@Test func pricesATranslation() {
    func record(_ provider: Provider, _ model: String = "m", cost: Double? = nil) -> UsageRecord {
        UsageRecord(date: .now, provider: provider.rawValue, model: model, input: 412, output: 398, cost: cost)
    }
    let model = "pricing-test-\(UUID().uuidString)"
    defer { Pricing.setRate(nil, .mistral, model) }
    #expect(Pricing.cost(record(.mistral, model)) == .tokens(810)) // no price: tokens, not a guess
    Pricing.setRate(Pricing.Rate(input: 0.15, output: 0.60), .mistral, model)
    guard case .dollars(let amount) = Pricing.cost(record(.mistral, model)) else { Issue.record("not priced"); return }
    #expect(abs(amount - 0.0003006) < 1e-12) // 412 × 0.15/1M + 398 × 0.60/1M
    #expect(Pricing.format(amount) == "$0.0003")
    #expect(Pricing.format(0.0072) == "$0.007" && Pricing.format(0.41) == "$0.41" && Pricing.format(0) == "$0.00")
    #expect(Pricing.cost(record(.openRouter, cost: 0.0021)) == .dollars(0.0021)) // the provider's figure wins
    #expect(Pricing.cost(record(.appleOnDevice)) == .free)
    #expect(Pricing.cost(record(.chatGPT)) == .plan)
}

@Test func finishedTranslationIsLoggedWithItsUsage() async {
    let c = TranslationController()
    c.input = "Bonjour tout le monde"
    var logged: [UsageRecord] = []
    c.record = { logged.append($0) }
    c.stream = { _, _, _, _, _ in
        AsyncThrowingStream {
            $0.yield(.usage(Usage(input: 412)))
            $0.yield(.text("Hello everyone"))
            $0.yield(.usage(Usage(output: 398)))
            $0.finish()
        }
    }
    c.translate()
    for _ in 0..<1000 where c.phase == .streaming { await Task.yield() }
    #expect(logged.count == 1 && logged.first?.input == 412 && logged.first?.output == 398)
    #expect(c.lastUsage == logged.first)
}

@Test func retiredModelsMoveToCurrentOnes() {
    for (old, new) in Provider.retiredModels {
        #expect(Provider.retiredModels[new] == nil, "\(old) → \(new) is itself retired")
        #expect(Provider.allCases.contains { $0.suggestedModels.contains(new) }, "\(new) isn't suggested anywhere")
    }
}


/// Both change the saved routes, so they run one at a time.
@Suite(.serialized) struct SavedRoutes {
    @Test func onDeviceFailureNeverFallsBackToTheCloud() async {
        let defaults = UserDefaults.standard
        let keys = [Pref.provider(.fast), Pref.provider(.quality), Pref.fallback]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        defaults.set(Provider.appleOnDevice.rawValue, forKey: Pref.provider(.fast))
        defaults.set(Provider.openRouter.rawValue, forKey: Pref.provider(.quality))
        defaults.set(true, forKey: Pref.fallback)

        let c = TranslationController()
        c.input = "Bonjour tout le monde"
        c.record = { _ in }
        var asked: [Provider] = []
        c.stream = { route, _, _, _, _ in
            asked.append(route.provider)
            return AsyncThrowingStream { $0.finish(throwing: EngineError.unavailable("Too long")) }
        }
        c.translate()
        for _ in 0..<1000 where c.phase == .streaming { await Task.yield() }
        #expect(asked == [.appleOnDevice])
        #expect(c.phase == .failed("Too long"))

        // Cloud to cloud still falls back.
        defaults.set(Provider.anthropic.rawValue, forKey: Pref.provider(.fast))
        asked = []
        c.translate()
        for _ in 0..<1000 where c.phase == .streaming { await Task.yield() }
        #expect(asked == [.anthropic, .openRouter])
    }

    @Test func fastProviderIsSavedNotRecomputed() {
        let defaults = UserDefaults.standard
        let key = Pref.provider(.fast)
        let saved = defaults.object(forKey: key)
        defer { defaults.set(saved, forKey: key) }
        defaults.removeObject(forKey: key)
        Pref.register()
        #expect(defaults.string(forKey: key) != nil) // Fast has no registered default, so this was saved
        defaults.set(Provider.openRouter.rawValue, forKey: key)
        Pref.register()
        #expect(defaults.string(forKey: key) == Provider.openRouter.rawValue)
    }
}

@Test func boxTablesGoToTheModelAsMarkdownAndComeBackAsBoxes() {
    // As a terminal prints it, cut off before its bottom rule.
    let box = """
    Disk use:
    ┌──────────────────────────────────┬────────┐
    │                                  │  Size  │
    ├──────────────────────────────────┼────────┤
    │ Your files (home folder)         │ 395.0G │
    ├──────────────────────────────────┼────────┤
    │ /private (tmp 36G, var 14G)      │ 50.4G  │
    ├──────────────────────────────────┼────────┤
    │ System assets (iOS simulator     │ 16.7G  │
    │ runtime 7.5G, etc.)              │        │
    """
    let md = TextTable.markdown(box)
    #expect(md == """
    Disk use:

    |  | Size |
    |---|---|
    | Your files (home folder) | 395.0G |
    | /private (tmp 36G, var 14G) | 50.4G |
    | System assets (iOS simulator runtime 7.5G, etc.) | 16.7G |
    """)
    #expect(TextTable.markdown("+---+---+\n| a | b |\n+---+---+\n| 1 | 2 |\n+---+---+") == "| a | b |\n|---|---|\n| 1 | 2 |")
    #expect(TextTable.markdown("No table | here\n- a list") == "No table | here\n- a list")

    // The translation, longer and in another script, gets its columns sized to fit.
    #expect(TextTable.boxes("Итог:\n\n|  | Размер |\n|---|---|\n| Ваши файлы | 395.0G |\n| a \\| b | 日本 |") == """
    Итог:

    ┌────────────┬────────┐
    │            │ Размер │
    ├────────────┼────────┤
    │ Ваши файлы │ 395.0G │
    ├────────────┼────────┤
    │ a | b      │ 日本   │
    └────────────┴────────┘
    """)
}

@Test func tableWithAnEmptyFirstCellKeepsItsColumns() {
    #expect(MarkdownRender.attributed("|  | Size |\n|---|---|\n| Files | 395G |").string == "\tSize\nFiles\t395G")
}

@Test func wideTablesFitTheCard() {
    // A narrow column keeps its width; the wide one takes what's left.
    #expect(MarkdownRender.fit([700, 60], into: 536) == [476, 60])
    #expect(MarkdownRender.fit([100, 60], into: 536) == [100, 60])
    // A long cell wraps inside its column; the size stays on the row's first line.
    let md = "| Item | Size |\n|---|---|\n| one two three four five six seven eight nine ten | 16.7G |\n| Apps | 31.1G |"
    let lines = MarkdownRender.attributed(md, width: 220).string.components(separatedBy: "\n")
    #expect(lines.count > 3)
    #expect(lines[1].hasPrefix("one") && lines[1].hasSuffix("\t16.7G"))
    #expect(lines.dropFirst(2).dropLast().allSatisfy { !$0.contains("16.7G") && $0.hasSuffix("\t") })
    #expect(lines.last == "Apps\t31.1G")
}
