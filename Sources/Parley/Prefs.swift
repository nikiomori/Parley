import Foundation
import NaturalLanguage

/// UserDefaults keys. API keys are not here: they live in Keychain.
nonisolated enum Pref {
    static let pasteToTranslate = "pasteToTranslate"
    static let notchHover = "notchHover"
    static let lockCodes = "lock"
    static let fastModel = "fastModel"
    static let qualityModel = "qualityModel"
    static let fallback = "fallback"
    static let customBaseURL = "customBaseURL"
    static func provider(_ slot: Route.Slot) -> String { "\(slot.rawValue)Provider" }
    static func model(_ slot: Route.Slot) -> String { slot == .fast ? fastModel : qualityModel }
    static let docked = "docked"
    static let settingsTab = "settingsTab"
    static let usageLog = "usageLog"
    static let prices = "prices"

    @MainActor static func register() {
        // Translates with no setup at all when Apple's model is ready. Someone who already saved an
        // OpenRouter key keeps OpenRouter, the earlier default.
        let apple = AppleModel.isReady && Keychain.read(.openRouter) == nil
        UserDefaults.standard.register(defaults: [
            pasteToTranslate: false,
            notchHover: true,
            lockCodes: defaultLock,
            provider(.fast): (apple ? Provider.appleOnDevice : .openRouter).rawValue,
            provider(.quality): Provider.openRouter.rawValue,
            fastModel: apple ? "" : "google/gemini-3.8-flash",
            qualityModel: "anthropic/claude-sonnet-5.5",
            fallback: true,
            docked: false,
        ])
        // A model saved from an older list of suggestions moves to its successor.
        for key in [fastModel, qualityModel] {
            if let old = UserDefaults.standard.string(forKey: key), let new = Provider.retiredModels[old] {
                UserDefaults.standard.set(new, forKey: key)
            }
        }
    }

    /// The user's first preferred language, locked with English (or Spanish for English speakers).
    static var defaultLock: String {
        var code = Locale(identifier: Locale.preferredLanguages.first ?? "en").language.languageCode?.identifier ?? "en"
        if code == "zh" { code = NLLanguage.simplifiedChinese.rawValue }
        return code == "en" ? "en,es" : "\(code),en"
    }

    static var lock: [NLLanguage] {
        let langs = (UserDefaults.standard.string(forKey: lockCodes) ?? defaultLock)
            .split(separator: ",").map { NLLanguage(rawValue: String($0)) }
        return langs.count >= 2 && langs[0] != langs[1] ? langs : [.english, .french]
    }
}
