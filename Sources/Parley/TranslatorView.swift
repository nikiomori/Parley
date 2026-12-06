import NaturalLanguage
import SwiftUI

/// What the panel asks of the window around it.
struct ShellActions {
    var toggleDock: () -> Void
    var openSettings: () -> Void
    var replace: () -> Void
    var escape: () -> Void
    var hoverChanged: (Bool) -> Void
    var openFile: () -> Void
    /// A file dropped on the panel.
    var openURL: (URL) -> Void
    var saveFile: () -> Void
    /// The translation is this much taller than its card (negative: shorter). The shelf grows to fit.
    var outputOverflow: (CGFloat) -> Void = { _ in }
}

/// Monochrome: a black shell, the text you give on a dark card, the translation on a white one.
enum Palette {
    static let shell = Color.black
    static let sourceCard = Color(white: 0.1)
    static let targetCard = Color.white
    /// Text and its quieter grey on the shell and the dark card.
    static let ink = Color.white
    static let inkSub = Color(white: 0.6)
    /// The dotted rim of round buttons on the dark side.
    static let outline = Color(white: 0.3)
    /// Chips and buttons on the dark side.
    static let chip = Color(white: 0.17)
    static let chipHover = Color(white: 0.23)
    static let amberLight = Color(red: 1, green: 0.77, blue: 0.42)

    // On the white card.
    static let cardInk = Color(white: 0.04)
    static let pill = Color(white: 0.94)
    static let pillHover = Color(white: 0.89)
    static let raised = Color(white: 0.94)
    static let raisedHover = Color(white: 0.89)
    static let line = Color(white: 0.9)
    static let sub = Color(white: 0.42)
    static let amber = Color(red: 0.62, green: 0.36, blue: 0)
}

private extension NLLanguage {
    /// Two letters for a round chip: FR, EN, ZH.
    var code: String { String(rawValue.prefix(2)).uppercased() }
}

/// The panel: a shelf growing from the notch, or a column docked to the side.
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
    /// Kept for call sites; on the white card raised and plain look the same.
    var raised = false
    /// For the dark side: grey on black, white when on.
    var dark = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, style: self)
    }
}

/// Pill look with the states a button needs: hover, pressed, disabled.
private struct PillBody: View {
    let configuration: ButtonStyleConfiguration
    let style: Pill
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        let lit = hovering && enabled
        let fill: Color = switch (style.dark, style.on) {
        case (true, true): Color(white: lit ? 0.88 : 1)
        case (true, false): lit ? Palette.chipHover : Palette.chip
        case (false, true): Color(white: lit ? 0.2 : 0.04)
        case (false, false): lit ? Palette.pillHover : Palette.pill
        }
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: style.height)
            .background(Capsule().fill(fill))
            .foregroundStyle(style.on == style.dark ? Palette.cardInk : Color.white)
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.38)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: lit)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A round icon button: dark with a dotted rim on the shell, light grey on the white card.
struct Round: ButtonStyle {
    var dark = false
    var size: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View { RoundBody(configuration: configuration, style: self) }
}

private struct RoundBody: View {
    let configuration: ButtonStyleConfiguration
    let style: Round
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        let lit = hovering && enabled
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(style.dark ? Palette.ink : Palette.cardInk)
            .frame(width: style.size, height: style.size)
            .background(Circle().fill(style.dark ? (lit ? Palette.chipHover : Palette.sourceCard) : (lit ? Palette.pillHover : Palette.pill)))
            .overlay(Circle().strokeBorder(style.dark ? Palette.outline : .clear, style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
            .contentShape(Circle())
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: lit)
    }
}

/// A language as its two-letter code in a circle, black when it's the target.
private struct Code: ButtonStyle {
    var on: Bool
    var size: CGFloat

    func makeBody(configuration: Configuration) -> some View { CodeBody(configuration: configuration, style: self) }
}

private struct CodeBody: View {
    let configuration: ButtonStyleConfiguration
    let style: Code
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .frame(width: style.size, height: style.size)
            .background(Circle().fill(style.on ? Palette.cardInk : hovering ? Palette.pillHover : Palette.pill))
            .foregroundStyle(style.on ? Color.white : Palette.cardInk)
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: style.on)
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// The header's controls: sized for a pointer on the Mac, for a finger on iPad.
#if os(macOS)
private let headerButton: CGFloat = 30, segmentHeight: CGFloat = 26
#else
private let headerButton: CGFloat = 40, segmentHeight: CGFloat = 36
#endif

/// One side of Fast | Quality. The white thumb slides between the sides.
private struct Segment: ButtonStyle {
    var on: Bool
    var thumb: Namespace.ID

    func makeBody(configuration: Configuration) -> some View { SegmentBody(configuration: configuration, style: self) }
}

private struct SegmentBody: View {
    let configuration: ButtonStyleConfiguration
    let style: Segment
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 13)
            .frame(height: segmentHeight)
            .background {
                if style.on { Capsule().fill(Color.white).matchedGeometryEffect(id: "model", in: style.thumb) }
            }
            .foregroundStyle(style.on ? Palette.cardInk : hovering ? Palette.ink : Palette.inkSub)
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Translate, set into a cut-out where the two cards meet.
private struct Bridge: ButtonStyle {
    var next: Bool
    var streaming: Bool

    func makeBody(configuration: Configuration) -> some View { BridgeBody(configuration: configuration, style: self) }
}

private struct BridgeBody: View {
    let configuration: ButtonStyleConfiguration
    let style: Bridge
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var spin = false

    var body: some View {
        let lit = style.next || style.streaming
        configuration.label
            .foregroundStyle(lit ? Palette.cardInk : Palette.ink)
            .frame(width: 50, height: 50)
            .background(Circle().fill(lit ? Color.white : Palette.sourceCard))
            .overlay {
                if style.streaming {
                    Circle().trim(from: 0, to: 0.28)
                        .stroke(Palette.cardInk, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .padding(4)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spin = true }
                        }
                        .onDisappear { spin = false }
                } else {
                    Circle().strokeBorder(lit ? Palette.cardInk.opacity(0.85) : Palette.outline,
                                          style: StrokeStyle(lineWidth: 1, dash: lit ? [] : [2, 2]))
                        .padding(4)
                }
            }
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.92 : hovering && enabled ? 1.05 : 1)
            .padding(6)
            .background(Circle().fill(Palette.shell))
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.2), value: lit)
    }
}

struct TranslatorView: View {
    @Bindable var c: TranslationController
    let actions: ShellActions
    @AppStorage(Pref.pasteToTranslate) private var pasteToTranslate = false
    @AppStorage(Pref.lockCodes) private var lockCodes = Pref.defaultLock
    // Route.load reads these; watched so the Fast/Quality labels follow changes made in Settings.
    @AppStorage(Pref.provider(.fast)) private var fastProvider = ""
    @AppStorage(Pref.provider(.quality)) private var qualityProvider = ""
    @AppStorage(Pref.fastModel) private var fastModel = ""
    @AppStorage(Pref.qualityModel) private var qualityModel = ""
    @State private var flash: String?
    @State private var dropping = false
    @Namespace private var thumbs

    private func say(_ message: String) {
        flash = message
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if flash == message { flash = nil }
        }
    }

    var body: some View {
        let _ = (fastProvider, qualityProvider, fastModel, qualityModel)
        let r = c.resolution
        VStack(spacing: 12) {
            header
            cards(r)
        }
        .padding(.horizontal, c.isDocked ? 14 : 14 + ShelfShape.ear)
        .padding(.top, c.isDocked ? 14 : (c.notchHeight > 0 ? 0 : 8))
        .padding(.bottom, 14)
        .background(qualityShortcut)
        .background(ShelfShape(docked: c.isDocked).fill(Palette.shell))
        .overlay { if dropping { dropHint } }
        // Anywhere on the panel; the editor takes drops over itself the same way.
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: \.isFileURL) else { return false }
            actions.openURL(url)
            return true
        } isTargeted: { dropping = $0 }
        .foregroundStyle(Palette.ink)
        .modifier(Reveal(shown: c.revealed, docked: c.isDocked, from: c.revealFrom))
        .environment(\.colorScheme, .dark)
        .onHover(perform: actions.hoverChanged)
        .onChange(of: c.input) {
            c.keepLabel = false
            if c.input.isEmpty { c.file = nil }
        }
    }

    private var dropHint: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.shell.opacity(0.8)))
            .overlay {
                Label("Drop to translate the file", systemImage: "doc.badge.plus")
                    .font(.system(size: 17, weight: .semibold))
            }
            .padding(.horizontal, c.isDocked ? 8 : 8 + ShelfShape.ear)
            .padding(.vertical, 8)
            .allowsHitTesting(false)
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
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Palette.cardInk)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white))
            Text("Parley").font(.system(size: 15, weight: .semibold))
            Spacer(minLength: c.isDocked ? 8 : 240) // keeps the camera housing clear
            modelSwitch
            #if os(macOS)
            Button(action: actions.toggleDock) {
                Image(systemName: c.isDocked ? "menubar.arrow.up.rectangle" : "sidebar.right")
            }
            .buttonStyle(Round(dark: true, size: headerButton))
            .help(c.isDocked ? "Return to the notch" : "Dock to the side")
            .accessibilityLabel(c.isDocked ? "Return to the notch" : "Dock to the side")
            #endif
            Button(action: actions.openSettings) { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(Round(dark: true, size: headerButton))
                .help("Settings")
                .accessibilityLabel("Settings")
        }
        // Beside a notch, the top row fills the notch's band, level with the menu bar.
        .frame(height: c.isDocked ? headerButton + 2 : max(headerButton + 2, c.notchHeight))
    }

    private var modelSwitch: some View {
        HStack(spacing: 0) {
            Button("Fast") { c.useQuality = false }
                .buttonStyle(Segment(on: !c.useQuality, thumb: thumbs))
                .help(Route.load(.fast).label)
                .accessibilityAddTraits(c.useQuality ? [] : .isSelected)
            Button("Quality") { c.useQuality = true }
                .buttonStyle(Segment(on: c.useQuality, thumb: thumbs))
                .help(Route.load(.quality).label)
                .accessibilityAddTraits(c.useQuality ? .isSelected : [])
        }
        .padding(2)
        .background(Capsule().fill(Palette.sourceCard))
        .overlay(Capsule().strokeBorder(Palette.outline, style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
        .animation(.snappy(duration: 0.3), value: c.useQuality)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Model")
    }

    // MARK: Cards

    /// The text on a dark card, the translation on white, Translate where they meet.
    /// Once there's a translation, its card takes the larger share.
    private func cards(_ r: LanguageResolver.Result) -> some View {
        let share: CGFloat = c.output.isEmpty && c.phase != .streaming ? 0.5 : 0.4
        let gap: CGFloat = 10
        return GeometryReader { g in
            let along = c.isDocked ? g.size.height : g.size.width
            let first = (along - gap) * share
            let meet = first + gap / 2 - bridgeRadius
            let layout = c.isDocked ? AnyLayout(VStackLayout(spacing: gap)) : AnyLayout(HStackLayout(spacing: gap))
            layout {
                source(r).frame(width: c.isDocked ? nil : first, height: c.isDocked ? first : nil)
                target(r)
            }
            .overlay(alignment: c.isDocked ? .top : .leading) {
                bridge.offset(x: c.isDocked ? 0 : meet, y: c.isDocked ? meet : 0)
            }
        }
        .animation(.snappy(duration: 0.35), value: share)
        .frame(maxHeight: .infinity)
    }

    /// Half the bridge: its 50-point button and 6-point rim.
    private var bridgeRadius: CGFloat { 31 }

    /// Clear of the bridge, on the side of each card that meets it.
    private var bridgeRoom: CGFloat { 30 }

    private var bridge: some View {
        let streaming = c.phase == .streaming
        let next = c.canTranslate && !c.isTranslated && c.keyProvider == nil && c.planNotice == nil
        return Button {
            streaming ? c.stop() : c.translate()
        } label: {
            Image(systemName: streaming ? "stop.fill" : c.isDocked ? "arrow.down" : "arrow.right")
                .font(.system(size: streaming ? 13 : 17, weight: .semibold))
        }
        .buttonStyle(Bridge(next: next, streaming: streaming))
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!c.canTranslate && !streaming)
        .help(streaming ? "Stop (esc)" : "Translate (⌘↩). With the Quality model: ⌥⌘↩")
        .accessibilityLabel(streaming ? "Stop" : "Translate")
    }

    private func chip(caption: String, name: String, code: String, dark: Bool, warn: Bool = false) -> some View {
        let warnColor = dark ? Palette.amberLight : Palette.amber
        return HStack(spacing: 9) {
            Text(code).font(.system(size: 11, weight: .bold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(dark ? Color.white : Palette.cardInk))
                .foregroundStyle(dark ? Palette.cardInk : Color.white)
            VStack(alignment: .leading, spacing: 0) {
                Text(caption).font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(warn ? warnColor : dark ? Palette.inkSub : Palette.sub)
                Text(name).font(.system(size: 13, weight: .semibold))
            }
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                .foregroundStyle(dark ? Palette.inkSub : Palette.sub)
                .padding(.leading, 4)
        }
        .padding(.leading, 5).padding(.trailing, 14)
        .frame(height: 40)
        .background(Capsule().fill(dark ? Palette.chip : Palette.pill))
        .overlay(Capsule().strokeBorder(warn ? warnColor : .clear, lineWidth: 1.5))
        .foregroundStyle(dark ? Palette.ink : Palette.cardInk)
        .contentShape(Capsule())
    }

    // MARK: Source

    private func source(_ r: LanguageResolver.Result) -> some View {
        let mismatch = r.mismatch && !c.keepLabel && c.canTranslate
        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { sourceMenu(r); kindMenu; fileButton; if mismatch { treatAs(r) } }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { sourceMenu(r); kindMenu; fileButton }
                    if mismatch { treatAs(r) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    sourceMenu(r)
                    HStack(spacing: 8) { kindMenu; fileButton }
                    if mismatch { treatAs(r) }
                }
            }
            ZStack(alignment: .topLeading) {
                MarkdownEditor(
                    text: $c.input, focusRequest: c.focusRequest,
                    onPasteIntoEmpty: { if pasteToTranslate { c.translate() } },
                    onEscape: actions.escape,
                    onDropFile: actions.openURL)
                if c.input.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Paste, type or drop text or a file").font(.system(size: 17))
                        Text(pasteToTranslate ? "Pasting into this empty field translates right away." : "Markdown and tables are kept, box-drawn ones too.")
                            .font(.system(size: 13))
                    }
                    .foregroundStyle(Palette.inkSub)
                    .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(.leading, 12).padding(.top, 12)
        .padding(.trailing, c.isDocked ? 12 : bridgeRoom)
        .padding(.bottom, c.isDocked ? bridgeRoom : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.sourceCard))
    }

    /// What the text is: General, Code, Formal, slang of a topic… Sent to the model with the text.
    private var kindMenu: some View {
        Menu {
            Picker("Text type", selection: $c.kind) {
                ForEach(TextKind.allCases) { kind in Label(kind.name, systemImage: kind.symbol).tag(kind) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: c.kind.symbol).font(.system(size: 11, weight: .semibold))
                Text(c.kind == .general ? "Type" : c.kind.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(c.kind == .general ? Palette.chip : Color.white))
            .foregroundStyle(c.kind == .general ? Palette.inkSub : Palette.cardInk)
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("What the text is: the model picks its register and vocabulary to match")
        .accessibilityLabel("Text type: \(c.kind.name)")
    }

    /// Open a file; once one is open, its name, with a way to let it go.
    @ViewBuilder
    private var fileButton: some View {
        if let file = c.file {
            HStack(spacing: 6) {
                Image(systemName: "doc.text").font(.system(size: 11, weight: .semibold))
                Text(file.lastPathComponent).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Button {
                    c.file = nil
                    c.input = ""
                } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close \(file.lastPathComponent)")
            }
            .padding(.horizontal, 12)
            .frame(height: 32, alignment: .leading)
            .frame(maxWidth: 200, alignment: .leading)
            .background(Capsule().fill(Palette.chip))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .help(file.path)
        } else {
            Button(action: actions.openFile) { Image(systemName: "doc.badge.plus") }
                .buttonStyle(Round(dark: true, size: 32))
                .help("Translate a file: text, Markdown, code, subtitles, Word, RTF, HTML or PDF")
                .accessibilityLabel("Open a file")
        }
    }

    private func treatAs(_ r: LanguageResolver.Result) -> some View {
        let label = c.sourceLabel?.displayName ?? ""
        return Button("Treat as \(label)") { c.keepLabel = true }
            .buttonStyle(Pill(height: 32, dark: true))
            .help("The text reads as \(r.from.displayName). Translate it as \(label) anyway.")
    }

    /// The source chip: what the text is in, and how that was decided. A menu labels it by hand.
    private func sourceMenu(_ r: LanguageResolver.Result) -> some View {
        let empty = !c.canTranslate
        let mismatch = r.mismatch && !c.keepLabel && !empty
        let lang = empty ? c.sourceLabel : r.from
        let name = lang?.displayName ?? "Auto-detect"
        let caption = mismatch ? "Not \(c.sourceLabel?.displayName ?? "")" : (!empty && r.detected != nil) ? "Detected" : "From"
        return Menu {
            Button("Auto-detect") { c.sourceLabel = nil; c.keepLabel = false }
            Divider()
            ForEach(NLLanguage.common, id: \.self) { lang in
                Button(lang.displayName) { c.sourceLabel = lang; c.keepLabel = false }
            }
        } label: {
            chip(caption: caption, name: name, code: lang?.code ?? "Aa", dark: true, warn: mismatch)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Source language: \(name), \(caption)")
    }

    // MARK: Target

    private func target(_ r: LanguageResolver.Result) -> some View {
        let showsBar = c.planNotice == nil && c.keyProvider == nil && (c.phase == .streaming || !c.output.isEmpty)
        return VStack(alignment: .leading, spacing: 14) {
            targetRow(r)
            resultContent
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if showsBar { bar.padding(.leading, 4) }
        }
        .padding(.trailing, 12).padding(.bottom, 12)
        .padding(.leading, c.isDocked ? 12 : bridgeRoom)
        .padding(.top, c.isDocked ? bridgeRoom : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.targetCard))
        .foregroundStyle(Palette.cardInk)
        .environment(\.colorScheme, .light)
    }

    /// The target chip with every language in its menu, then the locked pair and quick picks as codes.
    private func targetRow(_ r: LanguageResolver.Result) -> some View {
        _ = lockCodes // re-render when the lock changes in Settings
        let locked = Pref.lock
        var picks = c.isDocked ? [] : Array(NLLanguage.common.filter { !locked.contains($0) }.prefix(2))
        if !locked.contains(r.to), !picks.contains(r.to) { picks.append(r.to) }
        let choose = { (lang: NLLanguage) in c.manualTarget = lang == c.manualTarget ? nil : lang }
        let code = { (lang: NLLanguage, size: CGFloat) in
            Button(lang.code) { choose(lang) }
                .buttonStyle(Code(on: lang == r.to, size: size))
                .help(lang.displayName)
                .accessibilityLabel(lang.displayName)
                .accessibilityAddTraits(lang == r.to ? .isSelected : [])
        }
        return HStack(spacing: 6) {
            // The chip is drawn under a clear menu: a menu's own label comes out faded on a card whose scheme differs from the panel's.
            chip(caption: "To", name: r.to.displayName, code: r.to.code, dark: false)
                .overlay {
                    Menu {
                        ForEach(NLLanguage.common, id: \.self) { lang in Button(lang.displayName) { c.manualTarget = lang } }
                    } label: {
                        Color.clear.contentShape(Capsule())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .accessibilityLabel("Target language: \(r.to.displayName)")
                }
            Spacer(minLength: 6)
            HStack(spacing: 3) {
                Image(systemName: "lock.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.sub)
                    .padding(.horizontal, 6)
                ForEach(locked, id: \.self) { code($0, 34) }
            }
            .padding(3)
            .background(Capsule().fill(Palette.pill))
            .help("Language lock: \(locked[0].displayName) and \(locked[1].displayName)")
            ForEach(picks, id: \.self) { code($0, 40) }
        }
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
        } else if case .failed(let message) = c.phase, c.output.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(message).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button("Retry") { c.translate(quality: c.lastWasQuality) }.buttonStyle(Pill(on: true))
                    if !c.lastWasQuality {
                        Button("Try Quality") { c.translate(quality: true) }.buttonStyle(Pill(raised: true))
                            .help(Route.load(.quality).label)
                    }
                    Button("Change model", action: actions.openSettings).buttonStyle(Pill(raised: true))
                }
            }
        } else if c.output.isEmpty && c.phase != .streaming {
            VStack(spacing: 10) {
                #if os(macOS)
                shortcut("Open Parley", "⌥ Space")
                shortcut("Translate a selection in any app", "⌥ ⇧ T")
                #endif
                shortcut("Translate", "⌘ ↩\u{FE0E}") // as text: iPadOS would draw the arrow as an emoji
            }
            .frame(maxHeight: .infinity)
        } else {
            MarkdownOutput(markdown: c.output, follow: c.phase == .streaming, onOverflow: actions.outputOverflow)
        }
    }

    private func shortcut(_ title: String, _ keys: String) -> some View {
        #if os(macOS)
        let taken = HotKeys.shared.taken.contains(keys)
        #else
        let taken = false // no global shortcuts to lose to another app
        #endif
        return HStack {
            Text(title).foregroundStyle(Palette.sub)
            Spacer()
            if taken {
                Text("taken by another app").font(.system(size: 12)).foregroundStyle(Palette.amber)
            }
            HStack(spacing: 3) {
                ForEach(keys.split(separator: " ").map(String.init), id: \.self) { key in
                    Text(key).font(.system(size: 11.5, weight: .medium))
                        .strikethrough(taken, color: Palette.amber)
                        .frame(minWidth: 22, minHeight: 22)
                        .padding(.horizontal, key.count > 1 ? 6 : 0)
                        .background(Capsule().fill(Palette.pill))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(keys)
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
            if case .failed(let message) = c.phase {
                warning("Stopped partway: \(message)") {
                    Button("Retry") { c.translate(quality: c.lastWasQuality) }.buttonStyle(Pill(height: 26, raised: true))
                }
            } else if c.cutOff && done {
                warning("Cut off at the model's output limit.") {
                    if !c.lastWasQuality {
                        Button("Retry with Quality") { c.translate(quality: true) }.buttonStyle(Pill(height: 26, raised: true))
                    }
                }
            }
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
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.sub)
                    .help(done ? (c.lastUsage.flatMap(Pricing.breakdown) ?? "") : "")
                }
                Spacer(minLength: 8)
                if !c.output.isEmpty && c.phase != .streaming { tools }
            }
        }
    }

    private func warning(_ text: String, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
            Text(text).font(.system(size: 12.5)).lineLimit(2)
            Spacer(minLength: 4)
            action()
        }
        .foregroundStyle(Palette.amber)
    }

    /// Copy leads once the text is translated; Copy Markdown and Replace stay icons.
    private var tools: some View {
        HStack(spacing: 6) {
            Button {
                Clipboard.copyRich(c.output, plain: c.result); say("copied")
            } label: {
                if c.isDocked { Image(systemName: "doc.on.doc") } else { Label("Copy", systemImage: "doc.on.doc") }
            }
            .buttonStyle(Pill(on: c.isTranslated, height: 34, raised: true))
            .help("Copy")
            .accessibilityLabel("Copy")
            toolIcon("number", label: "Copy Markdown (⌘⇧C)") { Clipboard.copyPlain(c.result); say("copied as markdown") }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            toolIcon("square.and.arrow.down", label: "Save as \(c.saveName)", action: actions.saveFile)
            #if os(macOS)
            toolIcon("arrow.left.arrow.right", label: "Replace the selection in the app you were using", action: actions.replace)
            #endif
        }
    }

    private func toolIcon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
        }
        .buttonStyle(Round(size: 34))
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
    @State private var saveFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(slot) · \(provider.name)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.sub)
            Text("Add your \(provider.name) key").font(.system(size: 17, weight: .bold))
            Text(saveFailed ? "Keychain didn't save the key. Try again." : "It stays in Keychain. Your text goes only to the model you pick.")
                .font(.system(size: 13)).foregroundStyle(saveFailed ? Palette.amber : Palette.sub)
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
                .foregroundStyle(Palette.cardInk)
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
        saveFailed = !Keychain.save(trimmed, for: provider)
        guard !saveFailed else { return }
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
