import Foundation
import NaturalLanguage

/// UserDefaults keys. The API key is not here: it lives in Keychain.
enum Pref {
    static let pasteToTranslate = "pasteToTranslate"
    static let notchHover = "notchHover"
    static let lockCodes = "lock"
    static let fastModel = "fastModel"
    static let qualityModel = "qualityModel"
    static let fallback = "fallback"
    static let docked = "docked"

    static func register() {
        UserDefaults.standard.register(defaults: [
            pasteToTranslate: false,
            notchHover: true,
            lockCodes: defaultLock,
            fastModel: "google/gemini-2.5-flash",
            qualityModel: "anthropic/claude-sonnet-4.5",
            fallback: true,
            docked: false,
        ])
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
