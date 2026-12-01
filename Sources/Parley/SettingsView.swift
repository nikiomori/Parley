import AppKit
import NaturalLanguage
import ServiceManagement
import SwiftUI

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

private struct GeneralSettings: View {
    @AppStorage(Pref.pasteToTranslate) private var paste = false
    @AppStorage(Pref.notchHover) private var hover = true
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Toggle(isOn: $paste) {
                Text("Paste to translate")
                Text("A paste into the empty field translates at once. Typing still waits for the button.")
            }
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
            RouteEditor(slot: .quality, title: "Quality (⌥⌘↩)")
            Section {
                Toggle("If one fails, try the other", isOn: $fallback)
            } footer: {
                Note("API keys stay in Keychain. A ChatGPT plan runs through OpenAI's Codex CLI. Claude and Google plans can't be used from other apps under their terms, so use their API keys instead.")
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

    init(slot: Route.Slot, title: String) {
        self.slot = slot
        self.title = title
        _providerID = AppStorage(wrappedValue: Provider.openRouter.rawValue, Pref.provider(slot))
        _model = AppStorage(wrappedValue: "", Pref.model(slot))
    }

    private var provider: Provider { Provider(rawValue: providerID) ?? .openRouter }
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
                TextField("Base URL", text: $customBaseURL, prompt: Text("http://localhost:8080/v1"))
            }
            if provider.acceptsKey {
                HStack {
                    SecureField(provider.needsKey ? "API key" : "API key (optional)", text: $key, prompt: Text("Paste your key"))
                    Button("Save") {
                        Keychain.save(key.trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
                        note = "Saved in Keychain."
                    }
                    if let url = provider.keyURL { Link("Get a key", destination: url) }
                }
            }
            if choosesModel {
                HStack {
                    TextField("Model", text: $model, prompt: Text(provider.group == .subscription ? "The CLI's default" : "Model id"))
                    if !(provider.group == .subscription && provider.suggestedModels.isEmpty) {
                    Menu("Models") {
                        ForEach(loaded.isEmpty ? provider.suggestedModels : loaded, id: \.self) { id in
                            Button(id) { model = id }
                        }
                        if provider.group != .subscription {
                            Divider()
                            Button("Load from \(provider.name)") { load() }
                        }
                    }
                    .fixedSize()
                    }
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
        guard case .cli(let tool) = provider.wire else { return }
        let current = provider
        Task {
            let path = await CLI.locate(tool)
            guard current == provider else { return }
            note = path.map { "Found \($0). If translations fail, run \(tool) once in Terminal to sign in." } ?? current.setup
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
                LabeledContent(row.0) { Text(row.1).font(.system(.body, design: .monospaced)) }
            }
        }
        .formStyle(.grouped)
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
