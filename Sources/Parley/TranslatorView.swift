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
    /// Buttons and fields on a card, a step lighter than the card itself.
    static let raised = Color(red: 0.17, green: 0.17, blue: 0.18)
    static let raisedHover = Color(red: 0.23, green: 0.23, blue: 0.24)
    /// The chosen side of the Fast | Quality switch.
    static let segment = Color(red: 0.33, green: 0.33, blue: 0.345)
    /// Hairlines: the result bar, the divider before quick picks.
    static let line = Color(red: 0.17, green: 0.17, blue: 0.18)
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
    /// Lighter grey, for buttons that sit on a card rather than on the black panel.
    var raised = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, on: on, height: height, raised: raised)
    }
}

/// Pill look with the states a button needs: hover, pressed, disabled.
private struct PillBody: View {
    let configuration: ButtonStyleConfiguration
    let on: Bool
    let height: CGFloat
    let raised: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        let lit = hovering && enabled
        let fill = raised ? (lit ? Palette.raisedHover : Palette.raised) : (lit ? Palette.pillHover : Palette.pill)
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Capsule().fill(on ? Color(white: lit ? 0.9 : 1) : fill))
            .foregroundStyle(on ? Color.black : Color(white: 0.86))
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.38)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: lit)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// One side of a two-way switch inside a capsule track: Fast | Quality, or the locked language pair.
struct Segment: ButtonStyle {
    var on: Bool
    var height: CGFloat = 26
    /// The chosen side is white (a target language) rather than grey (a model).
    var white = false

    func makeBody(configuration: Configuration) -> some View {
        SegmentBody(configuration: configuration, on: on, height: height, white: white)
    }
}

private struct SegmentBody: View {
    let configuration: ButtonStyleConfiguration
    let on: Bool
    let height: CGFloat
    let white: Bool
    @State private var hovering = false

    var body: some View {
        let fill = on ? (white ? Color.white : Palette.segment) : (hovering ? Palette.pillHover : .clear)
        configuration.label
            .font(.system(size: white ? 13 : 12.5, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 13)
            .frame(height: height)
            .background(Capsule().fill(fill))
            .foregroundStyle(on && white ? Color.black : (on || hovering ? Color.white : Palette.sub))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: on)
            .animation(.easeOut(duration: 0.12), value: hovering)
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
        }
        .padding(.horizontal, c.isDocked ? 16 : 18 + ShelfShape.ear)
        .padding(.top, c.isDocked ? 16 : (c.notchHeight > 0 ? 0 : 8))
        .padding(.bottom, c.isDocked ? 16 : 18)
        .background(qualityShortcut)
        .background(ShelfShape(docked: c.isDocked).fill(.black))
        .foregroundStyle(.white)
        .modifier(Reveal(shown: c.revealed, docked: c.isDocked, from: c.revealFrom))
        .environment(\.colorScheme, .dark)
        .onHover(perform: actions.hoverChanged)
        .onChange(of: c.input) { c.keepLabel = false }
    }

    /// ⌥⌘↩ translates with the Quality model; it has no button of its own.
    private var qualityShortcut: some View {
        Button("") { c.translate(quality: true) }
            .keyboardShortcut(.return, modifiers: [.command, .option])
            .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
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
            modelSwitch
            iconButton(c.isDocked ? "menubar.arrow.up.rectangle" : "sidebar.right",
                       label: c.isDocked ? "Return to the notch" : "Dock to the side", action: actions.toggleDock)
            iconButton("slider.horizontal.3", label: "Settings", action: actions.openSettings)
        }
        // Beside a notch, the top row fills the notch's band, level with the menu bar.
        .frame(height: c.isDocked ? 32 : max(32, c.notchHeight))
    }

    /// Fast | Quality: grey, so the white fill is left for the target language and the next action.
    private var modelSwitch: some View {
        let height: CGFloat = c.isDocked ? 24 : 26
        return HStack(spacing: 0) {
            Button("Fast") { c.useQuality = false }
                .buttonStyle(Segment(on: !c.useQuality, height: height))
                .help(Route.load(.fast).label)
                .accessibilityAddTraits(c.useQuality ? [] : .isSelected)
            Button("Quality") { c.useQuality = true }
                .buttonStyle(Segment(on: c.useQuality, height: height))
                .help(Route.load(.quality).label)
                .accessibilityAddTraits(c.useQuality ? .isSelected : [])
        }
        .padding(3)
        .background(Capsule().fill(Palette.pill))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Model")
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
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { rowLabel("From"); source(menu: r) }
                HStack(spacing: 6) { rowLabel("To"); targets(r) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                source(menu: r)
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.sub)
                    .padding(.horizontal, 2)
                targets(r)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func rowLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.sub)
            .frame(width: 34, alignment: .leading)
    }

    /// The source pill, and when the text isn't in the labelled language, the way to keep the label.
    private func source(menu r: LanguageResolver.Result) -> some View {
        let mismatch = r.mismatch && !c.keepLabel && c.canTranslate
        let treat = c.sourceLabel.map { label in
            Button("Treat as \(label.displayName)") { c.keepLabel = true }
                .buttonStyle(Pill())
                .help("The text reads as \(r.from.displayName). Translate it as \(label.displayName) anyway.")
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { sourceMenu(r); if mismatch { treat } }
            VStack(alignment: .leading, spacing: 6) { sourceMenu(r); if mismatch { treat } }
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
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.sub)
            }
            .padding(.leading, 14).padding(.trailing, 12)
            .frame(height: 36)
            .background(Capsule().fill(Palette.pill))
            .overlay(Capsule().strokeBorder(mismatch && !empty ? Palette.amber : .clear, lineWidth: 1.5))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Source language: \(name) \(detail)")
    }

    /// The locked pair as one joined control, then quick picks after a divider, then the rest in a menu.
    private func targets(_ r: LanguageResolver.Result) -> some View {
        _ = lockCodes // re-render when the lock changes in Settings
        let locked = Pref.lock
        var picks = c.isDocked ? [] : Array(NLLanguage.common.filter { !locked.contains($0) }.prefix(3))
        if !locked.contains(r.to), !picks.contains(r.to) { picks.append(r.to) }
        let others = NLLanguage.common.filter { !locked.contains($0) && !picks.contains($0) }
        let choose = { (lang: NLLanguage) in c.manualTarget = lang == c.manualTarget ? nil : lang }
        return HStack(spacing: 6) {
            HStack(spacing: 2) {
                Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.sub)
                    .padding(.leading, 9).padding(.trailing, 3)
                ForEach(locked, id: \.self) { lang in
                    Button(lang.displayName) { choose(lang) }
                        .buttonStyle(Segment(on: lang == r.to, height: 30, white: true))
                        .accessibilityAddTraits(lang == r.to ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Capsule().fill(Palette.pill))
            .help("Language lock: \(locked[0].displayName) and \(locked[1].displayName)")
            if !picks.isEmpty {
                Rectangle().fill(Palette.line).frame(width: 1, height: 20).padding(.horizontal, 2)
                ForEach(picks, id: \.self) { lang in
                    Button(lang.displayName) { choose(lang) }
                        .buttonStyle(Pill(on: lang == r.to))
                        .accessibilityAddTraits(lang == r.to ? .isSelected : [])
                }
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
            input
            result
        }
        .frame(maxHeight: .infinity)
    }

    /// The text to translate, with its Translate button.
    private var input: some View {
        VStack(alignment: .leading, spacing: 8) {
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
            HStack {
                Spacer()
                translateButton
            }
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.card))
    }

    /// White when translating is the next step; grey once this text is translated (Copy leads then),
    /// or while a key or sign-in is needed first.
    private var translateButton: some View {
        let streaming = c.phase == .streaming
        let next = streaming || (c.canTranslate && !c.isTranslated && c.keyProvider == nil && c.planNotice == nil)
        return Button {
            streaming ? c.stop() : c.translate()
        } label: {
            HStack(spacing: 10) {
                Text(streaming ? "Stop" : "Translate").font(.system(size: 14, weight: .semibold))
                Text(streaming ? "esc" : "⌘↩").font(.system(size: 12, design: .monospaced)).opacity(0.6)
            }
        }
        .buttonStyle(Pill(on: next, height: 36, raised: true))
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!c.canTranslate && !streaming)
    }

    @ViewBuilder
    private var resultContent: some View {
        if let notice = c.planNotice {
            PlanCard(notice: notice, c: c, otherProvider: actions.openSettings)
        } else if let provider = c.keyProvider {
            KeyEntry(provider: provider, slot: c.useQuality ? "Quality" : "Fast", otherProvider: actions.openSettings,
                     useApple: AppleModel.isReady ? { c.useAppleModel() } : nil) {
                c.keyProvider = nil
                if c.canTranslate { c.translate() }
            }
        } else if case .failed(let message) = c.phase {
            VStack(alignment: .leading, spacing: 10) {
                Text(message).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button("Retry") { c.translate() }.buttonStyle(Pill(on: true))
                    Button("Change model", action: actions.openSettings).buttonStyle(Pill(raised: true))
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

    /// The translation, and below it a bar with what it took and what to do with it.
    private var result: some View {
        let showsBar = c.planNotice == nil && c.keyProvider == nil && (c.phase == .streaming || !c.output.isEmpty)
        return VStack(alignment: .leading, spacing: 10) {
            resultContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if showsBar { bar }
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)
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

    // MARK: Result bar

    /// What's happening, or what the last translation was: the model, then its time and cost.
    /// Only the model name gives way when space runs short.
    private var status: (lead: String, tail: String) {
        if let flash { return (flash, "") }
        return switch c.phase {
        case .streaming: ("translating · \(Route.load(c.useQuality ? .quality : .fast).provider.name)", "")
        case .done: (c.lastRoute, String(format: " · %.1f s", c.lastSeconds)
            + (c.lastUsage.flatMap { Pricing.cost($0).label }.map { " · \($0)" } ?? "")
            + (c.formattingChanged ? " · formatting may have changed" : ""))
        case .stopped: ("stopped", "")
        case .idle, .failed: ("", "")
        }
    }

    private var bar: some View {
        let done = c.phase == .done
        // OpenAI asks apps to show this whenever requests use the plan.
        let onPlan = Route.load(c.useQuality ? .quality : .fast).provider == .chatGPT && ChatGPTAccount.session != nil
        return VStack(alignment: .leading, spacing: 8) {
            // On a line of its own, so a long status can't truncate it away.
            if c.cutOff && done {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                    Text("Cut off at the model's output limit.").font(.system(size: 12.5))
                    Spacer(minLength: 4)
                    if !c.lastWasQuality {
                        Button("Retry with Quality") { c.translate(quality: true) }.buttonStyle(Pill(height: 26, raised: true))
                    }
                }
                .foregroundStyle(Palette.amber)
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    if onPlan {
                        HStack(spacing: 6) {
                            Text("Using ChatGPT plan").font(.system(size: 12, weight: .semibold))
                            Link("Manage usage", destination: ChatGPTAccount.usageURL).font(.system(size: 12))
                        }
                    }
                    let status = status
                    // Docked, the bar is too narrow for one line: the model above, time and cost below.
                    let layout = c.isDocked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 0))
                    layout {
                        Text(status.lead).lineLimit(1).truncationMode(.middle)
                        if !status.tail.isEmpty {
                            Text(c.isDocked ? String(status.tail.dropFirst(3)) : status.tail).lineLimit(1).fixedSize()
                        }
                    }
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.sub)
                    .help(done ? (c.lastUsage.flatMap(Pricing.breakdown) ?? "") : "")
                }
                Spacer(minLength: 8)
                if !c.output.isEmpty && c.phase != .streaming { tools }
            }
        }
    }

    /// Copy leads once the text is translated; Copy Markdown and Replace stay icons.
    private var tools: some View {
        HStack(spacing: 6) {
            Button {
                Clipboard.copyRich(c.output); say("copied")
            } label: {
                if c.isDocked { Image(systemName: "doc.on.doc") } else { Label("Copy", systemImage: "doc.on.doc") }
            }
            .buttonStyle(Pill(on: c.isTranslated, height: 34, raised: true))
            .help("Copy")
            .accessibilityLabel("Copy")
            toolIcon("number", label: "Copy Markdown (⌘⇧C)") { Clipboard.copyPlain(c.output); say("copied as markdown") }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            toolIcon("arrow.left.arrow.right", label: "Replace the selection in the app you were using", action: actions.replace)
        }
    }

    private func toolIcon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
        }
        .buttonStyle(Pill(height: 34, raised: true))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Shown where the translation would be when the chosen provider has no usable key.
struct KeyEntry: View {
    var provider: Provider
    var slot: String
    var otherProvider: () -> Void
    /// Switches to Apple's model; nil where it isn't available.
    var useApple: (() -> Void)?
    var onSaved: () -> Void
    @State private var key = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(slot) · \(provider.name)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.sub)
            Text("Add your \(provider.name) key").font(.system(size: 17, weight: .bold))
            Text("It stays in Keychain. Your text goes only to the model you pick.")
                .font(.system(size: 13)).foregroundStyle(Palette.sub)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                SecureField("API key", text: $key)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, design: .monospaced))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Capsule().fill(Palette.raised))
                    .accessibilityLabel("\(provider.name) API key")
                    .onSubmit(save)
                Button("Save", action: save).buttonStyle(Pill(on: !key.isEmpty, height: 38, raised: true)).disabled(key.isEmpty)
            }
            if let url = provider.keyURL {
                Link(destination: url) {
                    Label("Get a key", systemImage: "arrow.up.right").labelStyle(TrailingIcon())
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            }
            Spacer(minLength: 8)
            Rectangle().fill(Palette.line).frame(height: 1)
            if let useApple {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { appleButton(useApple); appleNote }
                    VStack(alignment: .leading, spacing: 6) { appleButton(useApple); appleNote }
                }
            } else {
                Button("Choose another model", action: otherProvider).buttonStyle(Pill(height: 34, raised: true))
            }
        }
    }

    private func appleButton(_ action: @escaping () -> Void) -> some View {
        Button("Use Apple's on-device model", action: action).buttonStyle(Pill(height: 34, raised: true))
    }

    private var appleNote: some View {
        Text("Free, private, no key").font(.system(size: 12.5)).foregroundStyle(Palette.sub)
    }

    private func save() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Keychain.save(trimmed, for: provider)
        key = ""
        onSaved()
    }
}

/// Text, then its icon: "Get a key ↗".
private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.font(.system(size: 10, weight: .bold))
        }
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
                    Button(c.signingIn ? "Waiting for the browser…" : "Continue with ChatGPT", action: c.signInWithChatGPT)
                        .buttonStyle(Pill(on: !c.signingIn, height: 38))
                        .disabled(c.signingIn)
                    Button("Use another model", action: otherProvider).buttonStyle(Pill(height: 38, raised: true))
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
                    Button("Use another model", action: otherProvider).buttonStyle(Pill(height: 38, raised: true))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
