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

@Test func parsesOpenRouterStream() throws {
    #expect(try SSE.parse(": OPENROUTER PROCESSING") == .none)
    #expect(try SSE.parse(#"data: {"choices":[{"delta":{"content":"Bonjour"}}]}"#) == .text("Bonjour"))
    #expect(try SSE.parse("data: [DONE]") == .done)
    #expect(throws: OpenRouterError.api("Rate limited")) {
        try SSE.parse(#"data: {"error":{"message":"Rate limited"}}"#)
    }
    #expect(OpenRouter.error(status: 401, body: "") == .badKey)
    #expect(OpenRouter.error(status: 500, body: #"{"error":{"message":"Down"}}"#) == .http(500, "Down"))
}

@Test func rendersMarkdownBlocks() {
    let text = MarkdownRender.attributed("### Title\nSome **bold** text.\n\n- one\n- two\n\n1. first").string
    #expect(text.contains("Title\nSome bold text."))
    #expect(text.contains("•  one\n•  two"))
    #expect(text.contains("1. first"))
}
