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
        let defaults = UserDefaults.standard
        // Translates with no setup at all when Apple's model is ready. Someone who already saved an
        // OpenRouter key keeps OpenRouter, the earlier default. Decided once and saved: a registered
        // default is worked out again at each launch, so a key added later for Quality, or Apple
        // Intelligence not yet ready at login, would quietly move Fast from on-device to the cloud.
        if defaults.object(forKey: provider(.fast)) == nil {
            let apple = AppleModel.isReady && Keychain.read(.openRouter) == nil
            defaults.set((apple ? Provider.appleOnDevice : .openRouter).rawValue, forKey: provider(.fast))
            if defaults.object(forKey: fastModel) == nil { defaults.set(apple ? "" : "openai/gpt-6.1-terra", forKey: fastModel) }
        }
        defaults.register(defaults: [
            pasteToTranslate: false,
            notchHover: true,
            lockCodes: defaultLock,
            provider(.quality): Provider.openRouter.rawValue,
            qualityModel: "openai/gpt-6.2-sol",
            fallback: true,
            docked: false,
        ])
        // A model saved from an older list of suggestions moves to its successor. Local models stay: they're installed.
        for slot in [Route.Slot.fast, .quality] {
            let route = Route.load(slot)
            if route.provider.group != .local, let new = Provider.retiredModels[route.model] {
                defaults.set(new, forKey: model(slot))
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
