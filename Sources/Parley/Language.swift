import Foundation
import NaturalLanguage

extension NLLanguage {
    static let common: [NLLanguage] = [
        .english, .french, .german, .spanish, .italian, .portuguese, .dutch, .polish,
        .ukrainian, .russian, .turkish, .arabic, .hindi, .japanese, .korean, .simplifiedChinese,
    ]

    var displayName: String {
        Locale.current.localizedString(forIdentifier: rawValue)?.capitalized(with: .current) ?? rawValue
    }

    /// Used in the prompt, so the model always gets English language names.
    var englishName: String {
        Locale(identifier: "en").localizedString(forIdentifier: rawValue) ?? rawValue
    }
}

/// Decides translation direction from the text itself. The field's label is only a hint.
enum LanguageResolver {
    struct Result: Equatable {
        var detected: NLLanguage?
        var from: NLLanguage
        var to: NLLanguage
        /// The user labelled the source one language, but the text reads as another.
        var mismatch: Bool
    }

    /// `lock[0]` is the primary language; `lock[1]` is where primary text goes.
    /// Everything not primary goes to the primary. Output never equals input.
    static func resolve(
        _ text: String, label: NLLanguage?, lock: [NLLanguage],
        manualTarget: NLLanguage? = nil, forceLabel: Bool = false
    ) -> Result {
        decide(detected: detect(text, lock: lock), label: label, lock: lock, manualTarget: manualTarget, forceLabel: forceLabel)
    }

    /// Hints act almost as a constraint (German scores as English when hinted EN/FR),
    /// so they only break ties for text too short to tell, like "Merci" or "OK".
    static func detect(_ text: String, lock: [NLLanguage]) -> NLLanguage? {
        func detect(hinted: Bool) -> NLLanguage? {
            let recognizer = NLLanguageRecognizer()
            if hinted {
                recognizer.languageHints = Dictionary(lock.map { ($0, 0.9 / Double(lock.count)) }, uniquingKeysWith: { a, _ in a })
            }
            recognizer.processString(text)
            let best = recognizer.languageHypotheses(withMaximum: 1).first
            return (best?.value ?? 0) >= 0.5 ? best?.key : nil
        }
        return detect(hinted: false) ?? detect(hinted: true)
    }

    static func decide(
        detected: NLLanguage?, label: NLLanguage?, lock: [NLLanguage],
        manualTarget: NLLanguage?, forceLabel: Bool
    ) -> Result {
        let from = forceLabel ? (label ?? detected ?? lock[0]) : (detected ?? label ?? lock[0])
        let byLock = from == lock[0] ? lock[1] : lock[0]
        let to = (manualTarget == nil || manualTarget == from) ? byLock : manualTarget!
        let mismatch = !forceLabel && label != nil && detected != nil && detected != label
        return Result(detected: detected, from: from, to: to, mismatch: mismatch)
    }
}

extension String {
    var fenceCount: Int { components(separatedBy: "```").count - 1 }
}
