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
    /// Set when the fix is entering this provider's key.
    var keyProvider: Provider?
    /// ChatGPT plan states the result card shows in place of a translation.
    enum PlanNotice: Equatable { case signIn, welcome, limit }
    var planNotice: PlanNotice?
    var isDocked = UserDefaults.standard.bool(forKey: Pref.docked)
    /// Drives the panel's entrance and exit animation.
    var revealed = false
    /// Height of the notch's band (0 without a notch), and the notch's size relative to the shelf.
    var notchHeight: CGFloat = 0
    var revealFrom = CGSize(width: 0.32, height: 0.12)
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
        keyProvider = nil
        planNotice = nil

        let useQuality = quality ?? self.useQuality
        let primary = Route.load(useQuality ? .quality : .fast)
        let backup = Route.load(useQuality ? .fast : .quality)
        let routes = UserDefaults.standard.bool(forKey: Pref.fallback) && backup != primary ? [primary, backup] : [primary]

        let resolved = resolution
        let text = input
        let start = Date()
        output = ""
        formattingChanged = false
        phase = .streaming

        task = Task {
            var firstError: Error?
            for route in routes {
                do {
                    for try await piece in Engine.stream(route, text: text, from: resolved.from.englishName, to: resolved.to.englishName) {
                        output += piece
                    }
                    guard !Task.isCancelled else { return }
                    lastRoute = "\(resolved.from.rawValue) → \(resolved.to.rawValue) · \(route.model.isEmpty ? route.provider.name : route.model)"
                    lastSeconds = Date().timeIntervalSince(start)
                    formattingChanged = text.fenceCount != output.fenceCount
                    phase = .done
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    firstError = firstError ?? error
                    if !output.isEmpty { break } // never splice two models' answers together
                }
            }
            let engineError = firstError as? EngineError
            keyProvider = engineError?.keyProvider
            switch engineError {
            case .signInNeeded?, .planScopeMissing?: planNotice = .signIn
            case .planLimit?: planNotice = .limit
            default: break
            }
            phase = .failed(firstError?.localizedDescription ?? "Translation failed.")
        }
    }

    /// Sign in with ChatGPT from the shelf, then translate what's waiting.
    func signInWithChatGPT() {
        planNotice = .signIn
        Task {
            do {
                _ = try await ChatGPTAccount.signIn()
                if PlanWelcome.needed {
                    PlanWelcome.markShown()
                    planNotice = .welcome
                } else {
                    planNotice = nil
                    if canTranslate { translate() }
                }
            } catch {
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
