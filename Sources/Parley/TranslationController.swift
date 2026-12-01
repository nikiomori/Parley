import Foundation
import NaturalLanguage
import Observation

@Observable
final class TranslationController {
    enum Phase: Equatable { case idle, streaming, done, stopped, failed(String) }

    var input = ""
    var output = ""
    var phase: Phase = .idle
    /// nil means auto-detect.
    var sourceLabel: NLLanguage?
    /// Set by "Keep English": trust the label over detection until the text changes.
    var keepLabel = false
    var manualTarget: NLLanguage?
    var useQuality = false
    var needsKey = false
    var isDocked = UserDefaults.standard.bool(forKey: Pref.docked)
    /// Bumped to move keyboard focus into the editor.
    var focusRequest = 0
    private(set) var lastRoute = ""
    private(set) var lastSeconds = 0.0
    private(set) var formattingChanged = false
    @ObservationIgnored private var task: Task<Void, Never>?

    var resolution: LanguageResolver.Result {
        LanguageResolver.resolve(input, label: sourceLabel, lock: Pref.lock, manualTarget: manualTarget, forceLabel: keepLabel)
    }

    var canTranslate: Bool { !input.allSatisfy(\.isWhitespace) }

    func translate(quality: Bool? = nil) {
        guard canTranslate else { return }
        task?.cancel()
        guard let key = Keychain.read() else {
            needsKey = true
            phase = .failed(OpenRouterError.noKey.localizedDescription)
            return
        }
        needsKey = false

        let useQuality = quality ?? self.useQuality
        let defaults = UserDefaults.standard
        let first = defaults.string(forKey: useQuality ? Pref.qualityModel : Pref.fastModel) ?? ""
        let second = defaults.string(forKey: useQuality ? Pref.fastModel : Pref.qualityModel) ?? ""
        let models = defaults.bool(forKey: Pref.fallback) && !second.isEmpty && second != first ? [first, second] : [first]

        let route = resolution
        let text = input
        let client = OpenRouter(key: key, models: models)
        let start = Date()
        output = ""
        formattingChanged = false
        phase = .streaming

        task = Task {
            do {
                for try await piece in client.stream(text: text, from: route.from.englishName, to: route.to.englishName) {
                    output += piece
                }
                guard !Task.isCancelled else { return }
                lastRoute = "\(route.from.rawValue) → \(route.to.rawValue) · \(useQuality ? "quality" : "fast")"
                lastSeconds = Date().timeIntervalSince(start)
                formattingChanged = text.fenceCount != output.fenceCount
                phase = .done
            } catch {
                guard !Task.isCancelled else { return }
                if (error as? OpenRouterError)?.needsKey == true { needsKey = true }
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if phase == .streaming { phase = .stopped }
    }
}
