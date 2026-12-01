import NaturalLanguage
import SwiftUI
#if os(macOS)
import AppKit
import ServiceManagement

/// The standard macOS preferences window: icon tabs in the toolbar, each tab sized to its content.
enum SettingsWindow {
    static func make() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func add(_ view: some View, _ id: String, _ title: String, _ symbol: String, height: CGFloat) {
            let host = NSHostingController(rootView: view.frame(width: 560, height: height))
            host.sizingOptions = .preferredContentSize
            host.title = title // the window shows the selected tab's name, like System Settings
            let item = NSTabViewItem(viewController: host)
            item.identifier = id
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        add(GeneralSettings(), "general", "General", "gearshape", height: 176)
        add(LanguageSettings(), "languages", "Languages", "character.bubble", height: 196)
        add(ModelSettings(), "model", "Model", "sparkles", height: 470)
        add(ShortcutSettings(), "shortcuts", "Shortcuts", "keyboard", height: 300)
        add(UsageSettings(), "usage", "Usage", "chart.bar", height: 470)

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        return window
    }

    static func select(_ id: String, in window: NSWindow) {
        guard let tabs = window.contentViewController as? NSTabViewController,
              let index = tabs.tabViewItems.firstIndex(where: { ($0.identifier as? String) == id }) else { return }
        tabs.selectedTabViewItemIndex = index
    }
}
#else
/// Settings on iPad: the same pages, pushed from a list on a sheet.
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                page("General", "gearshape") { GeneralSettings() }
                page("Languages", "character.bubble") { LanguageSettings() }
                page("Model", "sparkles") { ModelSettings() }
                page("Usage", "chart.bar") { UsageSettings() }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func page(_ title: String, _ symbol: String, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        NavigationLink { content().navigationTitle(title) } label: { Label(title, systemImage: symbol) }
    }
}
#endif

private struct GeneralSettings: View {
    @AppStorage(Pref.pasteToTranslate) private var paste = false
    #if os(macOS)
    @AppStorage(Pref.notchHover) private var hover = true
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    #endif

    var body: some View {
        Form {
            Toggle(isOn: $paste) {
                Text("Paste to translate")
                Text("A paste into the empty field translates at once. Typing still waits for the button.")
            }
            #if os(macOS)
            Toggle("Open when the pointer reaches the notch", isOn: $hover)
            Toggle("Open at login", isOn: $login)
                .onChange(of: login) {
                    do {
                        if login { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch {
                        loginError = "Open at login works from the built Parley.app: \(error.localizedDescription)"
                    }
                }
            if let loginError { Text(loginError).foregroundStyle(.secondary) }
            #endif
        }
        .formStyle(.grouped)
    }
}

private struct LanguageSettings: View {
    @AppStorage(Pref.lockCodes) private var lockCodes = Pref.defaultLock

    var body: some View {
        let lock = Pref.lock
        let options = NLLanguage.common + lock.filter { !NLLanguage.common.contains($0) }
        Form {
            Section {
                Picker("Primary", selection: binding(0)) {
                    ForEach(options, id: \.self) { Text($0.displayName).tag($0) }
                }
                Picker("Locked with", selection: binding(1)) {
                    ForEach(options, id: \.self) { Text($0.displayName).tag($0) }
                }
            } header: {
                Text("Language lock")
            } footer: {
                Note("\(lock[0].displayName) goes to \(lock[1].displayName). Everything else goes to \(lock[0].displayName). The source label only decides when the text is too short to detect.")
            }
        }
        .formStyle(.grouped)
    }

    private func binding(_ index: Int) -> Binding<NLLanguage> {
        Binding {
            Pref.lock[index]
        } set: { new in
            var lock = Pref.lock
            let old = lock[index]
            lock[index] = new
            if lock[1 - index] == new { lock[1 - index] = old }
            lockCodes = lock.map(\.rawValue).joined(separator: ",")
        }
    }
}

private struct ModelSettings: View {
    @AppStorage(Pref.fallback) private var fallback = true

    var body: some View {
        Form {
            RouteEditor(slot: .fast, title: "Fast (default)")
            RouteEditor(slot: .quality, title: "Quality (⌥⌘↩\u{FE0E})")
            Section {
                Toggle("If one fails, try the other", isOn: $fallback)
            } footer: {
                Note("A model on this \(Device.name) never hands your text to a cloud one by itself: \(Device.panel) offers Quality instead. API keys stay in Keychain. Your ChatGPT plan connects through OpenAI's Sign in with ChatGPT. Claude and Google plans can't be used from other apps under their terms, so use their API keys instead.")
            }
        }
        .formStyle(.grouped)
    }
}

/// Provider, model and key for one of the shelf's Fast / Quality slots.
private struct RouteEditor: View {
    let slot: Route.Slot
    let title: String
    @AppStorage private var providerID: String
    @AppStorage private var model: String
    @AppStorage(Pref.customBaseURL) private var customBaseURL = ""
    @State private var key = ""
    @State private var loaded: [String] = []
    @State private var note: String?
    @State private var account = ChatGPTAccount.session?.email
    @State private var signedIn = ChatGPTAccount.session != nil
    @State private var signingIn = false
    @State private var welcome = false

    init(slot: Route.Slot, title: String) {
        self.slot = slot
        self.title = title
        _providerID = AppStorage(wrappedValue: Provider.openRouter.rawValue, Pref.provider(slot))
        _model = AppStorage(wrappedValue: "", Pref.model(slot))
    }

    private var provider: Provider { Provider(rawValue: providerID) ?? .openRouter }

    /// App Transport Security allows http:// only to local hosts (see NSAllowsLocalNetworking in build-app.sh).
    static func blockedByTransportSecurity(_ baseURL: String) -> Bool {
        guard let url = URL(string: baseURL), url.scheme == "http", let host = url.host() else { return false }
        let local = host == "localhost" || host.hasSuffix(".local") || !host.contains(".")
            || host.allSatisfy { $0.isHexDigit || $0 == "." || $0 == ":" } // an IPv4 or IPv6 address
        return !local
    }
    private var choosesModel: Bool {
        if case .apple = provider.wire { return false }
        return true
    }

    var body: some View {
        Section(title) {
            Picker("Provider", selection: $providerID) {
                ForEach(Provider.Group.allCases, id: \.self) { group in
                    Section(group.rawValue) {
                        ForEach(Provider.grouped(group)) { Text($0.name).tag($0.rawValue) }
                    }
                }
            }
            .onChange(of: providerID) {
                model = provider.suggestedModels.first ?? ""
                loaded = []
                refresh()
            }

            if provider == .custom {
                TextField("Base URL", text: $customBaseURL, prompt: Text(Device.serverExample)).verbatim()
                if Self.blockedByTransportSecurity(customBaseURL) {
                    Note("\(Device.system) blocks plain http:// to servers on the internet. Use https://, or a server on your network (localhost, a .local name or an IP address).")
                }
            }
            if provider.acceptsKey {
                HStack {
                    SecureField(provider.needsKey ? "API key" : "API key (optional)", text: $key, prompt: Text("Paste your key"))
                    Button("Save") {
                        note = Keychain.save(key.trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
                            ? "Saved in Keychain." : "Keychain didn't save the key. Try again."
                    }
                    if let url = provider.keyURL { Link("Get a key", destination: url) }
                }
            }
            if provider == .chatGPT {
                LabeledContent("ChatGPT") {
                    if signedIn {
                        HStack {
                            Text(account ?? "Signed in").foregroundStyle(.secondary)
                            Button("Sign out") {
                                Task {
                                    await ChatGPTAccount.signOut()
                                    ChatGPTPlan.forgetModel()
                                    signedIn = false
                                    account = nil
                                    loaded = []
                                }
                            }
                        }
                    } else {
                        Button(signingIn ? "Waiting for the browser…" : "Continue with ChatGPT", action: signIn)
                            .disabled(signingIn)
                    }
                }
                .alert(PlanWelcome.title, isPresented: $welcome) { Button("Got it") {} } message: { Text(PlanWelcome.body) }
                if signedIn {
                    LabeledContent("Usage") {
                        HStack {
                            Text("Using ChatGPT plan").foregroundStyle(.secondary)
                            Link("Manage usage", destination: ChatGPTAccount.usageURL)
                        }
                    }
                }
            }
            if choosesModel {
                HStack {
                    TextField("Model", text: $model, prompt: Text(provider == .chatGPT ? "First model on your plan" : "Model id")).verbatim()
                    Menu("Models") {
                        ForEach(loaded.isEmpty ? provider.suggestedModels : loaded, id: \.self) { id in
                            Button(id) { model = id }
                        }
                        Divider()
                        Button("Load from \(provider.name)") { load() }
                    }
                    .fixedSize()
                }
            }
            if let text = note ?? provider.setup {
                Note(text)
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        key = Keychain.read(provider) ?? ""
        note = nil
        signedIn = ChatGPTAccount.session != nil
        account = ChatGPTAccount.session?.email
    }

    private func signIn() {
        signingIn = true
        note = "Finish signing in in your browser."
        Task {
            defer { signingIn = false }
            do {
                let session = try await ChatGPTAccount.signIn()
                signedIn = true
                account = session.email
                note = session.canUsePlan ? nil : EngineError.planScopeMissing.localizedDescription
                if PlanWelcome.needed {
                    PlanWelcome.markShown()
                    welcome = true
                }
            } catch {
                note = error.localizedDescription
            }
        }
    }

    private func load() {
        let current = provider
        note = "Loading…"
        Task {
            do {
                loaded = try await Engine.models(current)
                note = "\(loaded.count) models from \(current.name)."
            } catch {
                note = error.localizedDescription
            }
        }
    }
}

/// Translations, tokens and estimated cost over a period, and the prices that cost is worked out from.
private struct UsageSettings: View {
    @AppStorage(Pref.usageLog) private var log = Data()
    @AppStorage(Pref.prices) private var prices = Data()
    @State private var days = UsageLog.days
    @State private var confirmReset = false

    var body: some View {
        let _ = prices // re-render when a price changes
        let all = UsageLog.decode(log)
        let records = all.filter { $0.date >= UsageLog.since(days: days) }
        let byModel = Dictionary(grouping: records, by: Pricing.name).sorted { $0.value.count > $1.value.count }
        let unpriced = records.filter { if case .tokens = Pricing.cost($0) { true } else { false } }.count
        Form {
            Section {
                Picker("Period", selection: $days) {
                    Text("Today").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(UsageLog.days)
                }
                .pickerStyle(.segmented)
                LabeledContent("Translations", value: "\(records.count)")
                LabeledContent("Tokens in · out", value: tokens(records))
                LabeledContent("Estimated cost", value: Pricing.format(dollars(records)))
            } footer: {
                Note(unpriced > 0
                     ? "\(unpriced) translations have no price yet, so they aren't in the cost. Set their price below."
                     : "Kept on this \(Device.name) only, for \(UsageLog.days) days.")
            }
            Section("By model") {
                if byModel.isEmpty { Text("No translations in this period.").foregroundStyle(.secondary) }
                ForEach(byModel, id: \.key) { name, group in
                    LabeledContent(name) {
                        Text("\(group.count) · \(tokens(group)) · \(summary(group))").monospacedDigit()
                    }
                }
            }
            let priceable = priceable(all)
            if !priceable.isEmpty {
                Section {
                    ForEach(priceable, id: \.self) { key in
                        let provider = key.provider, model = key.model
                        LabeledContent(model.isEmpty ? provider.name : "\(provider.name) · \(model)") {
                            HStack {
                                TextField("Input price", value: price(provider, model, \.input), format: .number, prompt: Text("in"))
                                    .frame(width: 64)
                                TextField("Output price", value: price(provider, model, \.output), format: .number, prompt: Text("out"))
                                    .frame(width: 64)
                            }
                            .labelsHidden()
                        }
                    }
                } header: {
                    Text("Prices in $ per 1M tokens, in and out")
                } footer: {
                    Note("For providers that don't state the cost in their reply. OpenRouter does, so it needs no price. These are estimates: your provider's bill is the final word.")
                }
            }
            Section {
                Button("Reset statistics…", role: .destructive) { confirmReset = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset usage statistics?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive, action: UsageLog.reset)
        } message: {
            Text("This clears the counts and costs kept on this \(Device.name). Prices stay.")
        }
    }

    private struct Key: Hashable { var provider: Provider; var model: String }

    /// Models that need a price: those used so far and those set for Fast and Quality.
    private func priceable(_ records: [UsageRecord]) -> [Key] {
        let used = records.compactMap { r in Provider(rawValue: r.provider).map { Key(provider: $0, model: r.model) } }
        let chosen = [Route.load(.fast), Route.load(.quality)].map { Key(provider: $0.provider, model: $0.effectiveModel) }
        return Set(used + chosen).filter { Pricing.needsPrice($0.provider) }
            .sorted { ($0.provider.name, $0.model) < ($1.provider.name, $1.model) }
    }

    private func price(_ provider: Provider, _ model: String, _ side: WritableKeyPath<Pricing.Rate, Double>) -> Binding<Double?> {
        Binding {
            Pricing.rate(provider, model)?[keyPath: side]
        } set: { value in
            var rate = Pricing.rate(provider, model) ?? Pricing.Rate(input: 0, output: 0)
            rate[keyPath: side] = value ?? 0
            Pricing.setRate(rate == Pricing.Rate(input: 0, output: 0) ? nil : rate, provider, model)
        }
    }

    private func tokens(_ records: [UsageRecord]) -> String {
        let compact = IntegerFormatStyle<Int>.number.notation(.compactName)
        return "\(records.reduce(0) { $0 + $1.input }.formatted(compact)) · \(records.reduce(0) { $0 + $1.output }.formatted(compact))"
    }

    private func dollars(_ records: [UsageRecord]) -> Double {
        records.reduce(0) { total, record in
            if case .dollars(let amount) = Pricing.cost(record) { total + amount } else { total }
        }
    }

    private func summary(_ records: [UsageRecord]) -> String {
        let costs = records.map(Pricing.cost)
        if costs.contains(where: { if case .dollars = $0 { true } else { false } }) { return Pricing.format(dollars(records)) }
        return switch costs.first {
        case .free?: "free"
        case .plan?: "plan"
        default: "no price"
        }
    }
}

#if os(macOS)
private struct ShortcutSettings: View {
    private let rows = [
        ("Open Parley", "⌥ Space"),
        ("Translate a selection in any app", "⌥ ⇧ T"),
        ("Translate", "⌘ ↩"),
        ("Translate with the Quality model", "⌥ ⌘ ↩"),
        ("Stop, or close the shelf", "esc"),
        ("Copy translation as Markdown", "⌘ ⇧ C"),
    ]

    var body: some View {
        Form {
            ForEach(rows, id: \.0) { row in
                LabeledContent(row.0) {
                    HStack {
                        if HotKeys.shared.taken.contains(row.1) {
                            Text("Taken by another app").foregroundStyle(.orange)
                        }
                        Text(row.1).font(.system(.body, design: .monospaced))
                    }
                }
            }
            if !HotKeys.shared.taken.isEmpty {
                Note("Another app already uses a shortcut marked here. Change it in that app, or open Parley from the menu bar icon or the notch.")
            }
        }
        .formStyle(.grouped)
    }
}
#endif

private extension View {
    /// For model ids and URLs: an iPad keyboard would otherwise capitalise and correct them.
    func verbatim() -> some View {
        #if os(macOS)
        self
        #else
        autocorrectionDisabled().textInputAutocapitalization(.never)
        #endif
    }
}

/// A section footnote: secondary, leading, like System Settings.
private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// OpenAI's one-time notice after the first sign-in with plan usage.
enum PlanWelcome {
    static let title = "You're using your ChatGPT plan"
    static let body = "Eligible translations in Parley now use your ChatGPT plan. You can manage usage in your ChatGPT settings."
    private static let key = "chatgptWelcomed"

    static var needed: Bool { !UserDefaults.standard.bool(forKey: key) }
    static func markShown() { UserDefaults.standard.set(true, forKey: key) }
}
