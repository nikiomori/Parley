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
    /// The browser is open for Sign in with ChatGPT.
    private(set) var signingIn = false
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
    /// The model hit its output limit, so the translation ends early.
    private(set) var cutOff = false
    /// Tokens and cost of the last finished translation.
    private(set) var lastUsage: UsageRecord?
    /// The input as it was sent, and whether the Quality model was asked for.
    private(set) var translatedInput = ""
    private(set) var lastWasQuality = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The engine: route, text, from, to. Replaced in tests.
    @ObservationIgnored var stream: (Route, String, String, String) -> AsyncThrowingStream<Piece, Error> = {
        Engine.stream($0, text: $1, from: $2, to: $3)
    }
    /// Where finished translations are counted for usage statistics. Replaced in tests.
    @ObservationIgnored var record: (UsageRecord) -> Void = UsageLog.add
    /// Detection runs once per input, not on every render (renders follow each streamed piece).
    @ObservationIgnored private var detection: (text: String, lock: [NLLanguage], language: NLLanguage?)?

    var resolution: LanguageResolver.Result {
        let lock = Pref.lock
        if detection?.text != input || detection?.lock != lock {
            detection = (input, lock, LanguageResolver.detect(input, lock: lock))
        }
        return LanguageResolver.decide(detected: detection?.language, label: sourceLabel, lock: lock,
                                       manualTarget: manualTarget, forceLabel: keepLabel)
    }

    var canTranslate: Bool { !input.allSatisfy(\.isWhitespace) }

    /// The translation on screen is of the text as it stands: copying comes next, not translating.
    var isTranslated: Bool { phase == .done && input == translatedInput }

    func translate(quality: Bool? = nil) {
        guard canTranslate else { return }
        task?.cancel()
        keyProvider = nil
        planNotice = nil

        let useQuality = quality ?? self.useQuality
        let primary = Route.load(useQuality ? .quality : .fast)
        let backup = Route.load(useQuality ? .fast : .quality)
        // Text meant for this Mac never goes to the cloud on its own: the failure card offers Quality instead.
        let leavesMac = primary.provider.group == .local && backup.provider.group != .local
        let routes = UserDefaults.standard.bool(forKey: Pref.fallback) && backup != primary && !leavesMac ? [primary, backup] : [primary]

        let resolved = resolution
        let text = input
        translatedInput = text
        lastWasQuality = useQuality
        let start = Date()
        output = ""
        formattingChanged = false
        cutOff = false
        lastUsage = nil
        phase = .streaming

        task = Task {
            var firstError: Error?
            for route in routes {
                var limited = false
                var usage = Usage()
                do {
                    for try await piece in stream(route, text, resolved.from.englishName, resolved.to.englishName) {
                        // A cancelled stream still hands over what it buffered; keep it out of the next translation.
                        guard !Task.isCancelled else { return }
                        switch piece {
                        case .text(let text): output += text
                        case .usage(let reported): usage.merge(reported)
                        }
                    }
                } catch EngineError.cutOff {
                    limited = true
                } catch {
                    guard !Task.isCancelled else { return }
                    firstError = firstError ?? error
                    if !output.isEmpty { break } // never splice two models' answers together
                    continue
                }
                guard !Task.isCancelled else { return }
                lastRoute = route.model.isEmpty ? route.provider.name : route.model
                lastSeconds = Date().timeIntervalSince(start)
                formattingChanged = text.fenceCount != output.fenceCount
                cutOff = limited
                let entry = UsageRecord(date: .now, provider: route.provider.rawValue, model: route.effectiveModel,
                                        input: usage.input, output: usage.output, cost: usage.cost)
                lastUsage = entry
                record(entry)
                phase = .done
                return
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

    /// First run: ask for the key or the sign-in up front instead of after the first Translate.
    func askForSetup() {
        let provider = Route.load(useQuality ? .quality : .fast).provider
        if provider.needsKey, Keychain.read(provider) == nil { keyProvider = provider }
        if provider == .chatGPT, ChatGPTAccount.session == nil, planNotice == nil { planNotice = .signIn }
    }

    /// From the key card: the slot that needed a key moves to Apple's on-device model, then translates.
    func useAppleModel() {
        let slot: Route.Slot = useQuality ? .quality : .fast
        UserDefaults.standard.set(Provider.appleOnDevice.rawValue, forKey: Pref.provider(slot))
        UserDefaults.standard.set("", forKey: Pref.model(slot))
        keyProvider = nil
        if canTranslate { translate() }
    }

    /// Sign in with ChatGPT from the shelf, then translate what's waiting.
    func signInWithChatGPT() {
        guard !signingIn else { return }
        planNotice = .signIn
        signingIn = true
        Task {
            defer { signingIn = false }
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
                planNotice = nil // the card would hide the reason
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
