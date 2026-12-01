import NaturalLanguage
import SwiftUI

/// What the panel asks of the window around it.
struct ShellActions {
    var toggleDock: () -> Void
    var openSettings: () -> Void
    var replace: () -> Void
    var escape: () -> Void
    var hoverChanged: (Bool) -> Void
}

enum Palette {
    static let card = Color(red: 0.086, green: 0.086, blue: 0.094)
    static let result = Color(red: 0.122, green: 0.122, blue: 0.133)
    static let pill = Color(red: 0.11, green: 0.11, blue: 0.118)
    static let pillHover = Color(red: 0.17, green: 0.17, blue: 0.18)
    static let sub = Color(red: 0.6, green: 0.6, blue: 0.62)
    static let amber = Color(red: 1, green: 0.77, blue: 0.42)
    static let green = Color(red: 0.2, green: 0.78, blue: 0.35)
}

/// The black panel: a shelf growing from the notch, or a column docked to the side.
nonisolated struct ShelfShape: Shape {
    static let ear: CGFloat = 16
    var docked: Bool

    func path(in r: CGRect) -> Path {
        if docked { return Path(roundedRect: r, cornerRadius: 34, style: .continuous) }
        let e = Self.ear, radius: CGFloat = 36
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + e, y: r.minY + e), control: CGPoint(x: r.minX + e, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + e, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: r.minX + e + radius, y: r.maxY), control: CGPoint(x: r.minX + e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - e - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - e, y: r.maxY - radius), control: CGPoint(x: r.maxX - e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - e, y: r.minY + e))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - e, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// The panel's entrance: out of the notch (or in from the edge), as one motion.
private struct Reveal: ViewModifier {
    var shown: Bool
    var docked: Bool
    var from: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = shown || reduceMotion
        content
            .scaleEffect(x: still || docked ? 1 : from.width, y: still || docked ? 1 : from.height, anchor: .top)
            .offset(x: still || !docked ? 0 : 48)
            .blur(radius: still ? 0 : 6)
            .opacity(shown ? 1 : 0)
    }
}

struct Pill: ButtonStyle {
    var on = false
    var height: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, on: on, height: height)
    }
}

/// Pill look with the states a button needs: hover, pressed, disabled.
private struct PillBody: View {
    let configuration: ButtonStyleConfiguration
    let on: Bool
    let height: CGFloat
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        let lit = hovering && enabled
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Capsule().fill(on ? Color(white: lit ? 0.9 : 1) : (lit ? Palette.pillHover : Palette.pill)))
            .foregroundStyle(on ? Color.black : Color(white: 0.86))
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.38)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: lit)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

struct TranslatorView: View {
    @Bindable var c: TranslationController
    let actions: ShellActions
    @AppStorage(Pref.pasteToTranslate) private var pasteToTranslate = false
    @AppStorage(Pref.lockCodes) private var lockCodes = Pref.defaultLock
    @State private var flash: String?

    private func say(_ message: String) {
        flash = message
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if flash == message { flash = nil }
        }
    }

    var body: some View {
        let r = c.resolution
        VStack(spacing: 12) {
            header
            languages(r)
            cards(r)
            footer
        }
        .padding(.horizontal, c.isDocked ? 16 : 18 + ShelfShape.ear)
        .padding(.top, c.isDocked ? 16 : (c.notchHeight > 0 ? 0 : 8))
        .padding(.bottom, c.isDocked ? 16 : 18)
        .background(ShelfShape(docked: c.isDocked).fill(.black))
        .foregroundStyle(.white)
        .modifier(Reveal(shown: c.revealed, docked: c.isDocked, from: c.revealFrom))
        .environment(\.colorScheme, .dark)
        .onHover(perform: actions.hoverChanged)
        .onChange(of: c.input) { c.keepLabel = false }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "character.bubble.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white))
            Text("Parley").font(.system(size: 15, weight: .semibold))
            Spacer(minLength: c.isDocked ? 8 : 240) // keeps the camera housing clear
            Button("Fast") { c.useQuality = false }.buttonStyle(Pill(on: !c.useQuality, height: 30))
                .help(Route.load(.fast).label)
            Button("Quality") { c.useQuality = true }.buttonStyle(Pill(on: c.useQuality, height: 30))
                .help(Route.load(.quality).label)
            iconButton(c.isDocked ? "menubar.arrow.up.rectangle" : "sidebar.right",
                       label: c.isDocked ? "Return to the notch" : "Dock to the side", action: actions.toggleDock)
            iconButton("slider.horizontal.3", label: "Settings", action: actions.openSettings)
        }
        // Beside a notch, the top row fills the notch's band, level with the menu bar.
        .frame(height: c.isDocked ? 32 : max(32, c.notchHeight))
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Palette.pill))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    // MARK: Languages

    @ViewBuilder
    private func languages(_ r: LanguageResolver.Result) -> some View {
        if c.isDocked {
            VStack(alignment: .leading, spacing: 8) { sourceMenu(r); targets(r) }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 6) { sourceMenu(r); targets(r) }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sourceMenu(_ r: LanguageResolver.Result) -> some View {
        let empty = !c.canTranslate
        let mismatch = r.mismatch && !c.keepLabel
        let name = empty ? (c.sourceLabel?.displayName ?? "Auto-detect") : r.from.displayName
        let detail = empty ? "" : mismatch ? "not \(c.sourceLabel?.displayName ?? "")" : (r.detected != nil ? "detected" : "chosen")
        let dot = empty ? Color(white: 0.4) : mismatch ? Palette.amber : Palette.green
        return Menu {
            Button("Auto-detect") { c.sourceLabel = nil; c.keepLabel = false }
            Divider()
            ForEach(NLLanguage.common, id: \.self) { lang in
                Button(lang.displayName) { c.sourceLabel = lang; c.keepLabel = false }
            }
        } label: {
            HStack(spacing: 8) {
                Circle().fill(dot).frame(width: 8, height: 8)
                Text(name).font(.system(size: 13, weight: .semibold))
                if !detail.isEmpty {
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(mismatch ? Palette.amber : Palette.sub)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(Palette.pill))
            .overlay(Capsule().strokeBorder(mismatch ? Palette.amber : .clear, lineWidth: 1.5))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Source language: \(name) \(detail)")
    }

    private func targets(_ r: LanguageResolver.Result) -> some View {
        _ = lockCodes // re-render when the lock changes in Settings
        let locked = Pref.lock
        var shown = locked + (c.isDocked ? [] : Array(NLLanguage.common.filter { !locked.contains($0) }.prefix(3)))
        if !shown.contains(r.to) { shown.append(r.to) }
        let others = NLLanguage.common.filter { !shown.contains($0) }
        return HStack(spacing: 6) {
            Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.sub)
                .padding(.horizontal, 2)
            ForEach(shown, id: \.self) { lang in
                Button {
                    c.manualTarget = lang == c.manualTarget ? nil : lang
                } label: {
                    HStack(spacing: 5) {
                        if locked.contains(lang) { Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)) }
                        Text(lang.displayName)
                    }
                }
                .buttonStyle(Pill(on: lang == r.to))
                .accessibilityAddTraits(lang == r.to ? .isSelected : [])
            }
            Menu {
                ForEach(others, id: \.self) { lang in Button(lang.displayName) { c.manualTarget = lang } }
            } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Palette.pill))
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More languages")
        }
    }

    // MARK: Cards

    private func cards(_ r: LanguageResolver.Result) -> some View {
        let layout = c.isDocked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            source(r)
            result
        }
        .frame(maxHeight: .infinity)
    }

    private func source(_ r: LanguageResolver.Result) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if r.mismatch, !c.keepLabel, let label = c.sourceLabel {
                HStack(spacing: 8) {
                    Text("Labelled \(label.displayName), reads as \(r.from.displayName). Sending it to \(r.to.displayName).")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.amber)
                    Spacer(minLength: 4)
                    Button("Keep \(label.displayName)") { c.keepLabel = true }.buttonStyle(Pill(height: 26))
                }
            }
            ZStack(alignment: .topLeading) {
                MarkdownEditor(
                    text: $c.input, focusRequest: c.focusRequest,
                    onPasteIntoEmpty: { if pasteToTranslate { c.translate() } },
                    onEscape: actions.escape)
                if c.input.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Paste, type or drop text").font(.system(size: 22, weight: .bold))
                        Text(pasteToTranslate ? "Pasting into this empty field translates right away." : "Markdown is kept, from headings to tables.")
                            .font(.system(size: 14)).foregroundStyle(Palette.sub)
                    }
                    .padding(.leading, 5) // clear of the insertion point
                    .allowsHitTesting(false)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.card))
    }

    @ViewBuilder
    private var resultContent: some View {
        if let notice = c.planNotice {
            PlanCard(notice: notice, c: c, otherProvider: actions.openSettings)
        } else if let provider = c.keyProvider {
            KeyEntry(provider: provider, otherProvider: actions.openSettings) {
                c.keyProvider = nil
                if c.canTranslate { c.translate() }
            }
        } else if case .failed(let message) = c.phase {
            VStack(alignment: .leading, spacing: 10) {
                Text(message).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button("Retry") { c.translate() }.buttonStyle(Pill(on: true))
                    Button("Change model", action: actions.openSettings).buttonStyle(Pill())
                }
            }
        } else if c.output.isEmpty && c.phase != .streaming {
            VStack(spacing: 10) {
                shortcut("Open Parley", "⌥ Space")
                shortcut("Translate a selection in any app", "⌥ ⇧ T")
                shortcut("Translate", "⌘ ↩")
            }
            .frame(maxHeight: .infinity)
        } else {
            MarkdownOutput(markdown: c.output, follow: c.phase == .streaming)
        }
    }

    private var result: some View {
        resultContent
            .padding(.horizontal, 18).padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.result))
    }

    private func shortcut(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Palette.sub)
            Spacer()
            if HotKeys.shared.taken.contains(keys) {
                Text("taken by another app").font(.system(size: 12)).foregroundStyle(Palette.amber)
            }
            Text(keys).font(.system(size: 13, design: .monospaced))
                .strikethrough(HotKeys.shared.taken.contains(keys), color: Palette.amber)
        }
        .font(.system(size: 13.5))
    }

    // MARK: Footer

    private var status: String {
        if let flash { return flash }
        return switch c.phase {
        case .idle: pasteToTranslate ? "paste-to-translate on" : "⌘↩ translates"
        case .streaming: "streaming · \(Route.load(c.useQuality ? .quality : .fast).provider.name.lowercased())"
        // The cut-off warning leads, so the one-line status never truncates it away.
        case .done: (c.cutOff ? "cut off at the model's output limit · " : "") + c.lastRoute
            + String(format: " · %.1f s", c.lastSeconds)
            + (c.lastUsage.flatMap { Pricing.cost($0).label }.map { " · \($0)" } ?? "")
            + (c.formattingChanged ? " · formatting may have changed" : "")
        case .stopped: "stopped"
        case .failed: "not translated"
        }
    }

    private var footer: some View {
        let streaming = c.phase == .streaming
        let translate = Button {
            streaming ? c.stop() : c.translate()
        } label: {
            HStack(spacing: 10) {
                Text(streaming ? "Stop" : "Translate").font(.system(size: 14.5, weight: .semibold))
                Text(streaming ? "esc" : "⌘↩").font(.system(size: 12, design: .monospaced)).opacity(0.6)
            }
            .frame(maxWidth: c.isDocked ? .infinity : nil)
        }
        .buttonStyle(Pill(on: c.canTranslate || streaming, height: 40))
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!c.canTranslate && !streaming)

        let quality = Button("") { c.translate(quality: true) }
            .keyboardShortcut(.return, modifiers: [.command, .option])
            .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)

        let tools = HStack(spacing: 6) {
            Button("Copy") { Clipboard.copyRich(c.output); say("copied") }.buttonStyle(Pill(height: 40))
            Button("Markdown") { Clipboard.copyPlain(c.output); say("copied as markdown") }.buttonStyle(Pill(height: 40))
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("Replace", action: actions.replace).buttonStyle(Pill(height: 40))
                .help("Replace the selection in the app you were using")
        }
        .disabled(c.output.isEmpty || streaming)

        let onPlan = Route.load(c.useQuality ? .quality : .fast).provider == .chatGPT && ChatGPTAccount.session != nil
        let statusText = HStack(spacing: 10) {
            // OpenAI asks apps to show this whenever requests use the plan.
            if onPlan {
                HStack(spacing: 6) {
                    Text("Using ChatGPT plan").font(.system(size: 12, weight: .semibold))
                    Link("Manage usage", destination: ChatGPTAccount.usageURL).font(.system(size: 12))
                }
            }
            Text(status).font(.system(size: 12, design: .monospaced))
                .foregroundStyle(c.cutOff && c.phase == .done && flash == nil ? Palette.amber : Palette.sub).lineLimit(1)
                .help(c.phase == .done ? (c.lastUsage.flatMap(Pricing.breakdown) ?? "") : "")
        }

        return Group {
            if c.isDocked {
                VStack(alignment: .leading, spacing: 8) {
                    statusText
                    tools
                    translate
                }
            } else {
                HStack(spacing: 6) {
                    statusText
                    Spacer(minLength: 8)
                    tools
                    translate
                }
            }
        }
        .background(quality)
    }
}

/// Shown where the translation would be when the chosen provider has no usable key.
struct KeyEntry: View {
    var provider: Provider
    var otherProvider: () -> Void
    var onSaved: () -> Void
    @State private var key = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connect \(provider.name)").font(.system(size: 17, weight: .bold))
            Text("Your own key, kept in Keychain. Text goes only to the model you pick.")
                .font(.system(size: 13)).foregroundStyle(Palette.sub)
            HStack(spacing: 8) {
                SecureField("API key", text: $key)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, design: .monospaced))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Capsule().fill(Palette.pill))
                    .accessibilityLabel("\(provider.name) API key")
                    .onSubmit(save)
                Button("Save", action: save).buttonStyle(Pill(on: !key.isEmpty, height: 38)).disabled(key.isEmpty)
            }
            HStack(spacing: 14) {
                if let url = provider.keyURL {
                    Link("Get a key", destination: url).font(.system(size: 13))
                }
                Button("Use a subscription or Apple's model instead", action: otherProvider)
                    .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Palette.sub)
            }
        }
    }

    private func save() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Keychain.save(trimmed, for: provider)
        key = ""
        onSaved()
    }
}

/// ChatGPT plan states, laid out as OpenAI's guidelines ask: "Continue with ChatGPT" to sign in,
/// a one-time "You're using your ChatGPT plan", and "Usage limit reached" with Manage usage first.
struct PlanCard: View {
    let notice: TranslationController.PlanNotice
    @Bindable var c: TranslationController
    var otherProvider: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ChatGPT plan").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.sub)
            switch notice {
            case .signIn:
                Text("Sign in to translate with your plan").font(.system(size: 17, weight: .bold))
                Text("Uses your ChatGPT Plus or Pro plan. Parley never sees your password.")
                    .font(.system(size: 13)).foregroundStyle(Palette.sub)
                HStack(spacing: 8) {
                    Button("Continue with ChatGPT", action: c.signInWithChatGPT).buttonStyle(Pill(on: true, height: 38))
                    Button("Use another model", action: otherProvider).buttonStyle(Pill(height: 38))
                }
            case .welcome:
                Text(PlanWelcome.title).font(.system(size: 17, weight: .bold))
                Text(PlanWelcome.body).font(.system(size: 13)).foregroundStyle(Palette.sub)
                Button("Got it") {
                    c.planNotice = nil
                    if c.canTranslate { c.translate() }
                }
                .buttonStyle(Pill(on: true, height: 38))
            case .limit:
                Text("Usage limit reached").font(.system(size: 17, weight: .bold))
                Text("You've used Parley's share of your ChatGPT plan for now. You can change the limit or see when it resets in ChatGPT.")
                    .font(.system(size: 13)).foregroundStyle(Palette.sub)
                HStack(spacing: 8) {
                    Link(destination: ChatGPTAccount.usageURL) { Text("Manage usage") }.buttonStyle(Pill(on: true, height: 38))
                    Button("Use another model", action: otherProvider).buttonStyle(Pill(height: 38))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
