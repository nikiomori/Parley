import NaturalLanguage
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            LanguageSettings().tabItem { Label("Languages", systemImage: "character.bubble") }
            ModelSettings().tabItem { Label("Model", systemImage: "sparkles") }
            ShortcutSettings().tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 540, height: 380)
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
                Text("\(lock[0].displayName) goes to \(lock[1].displayName). Everything else goes to \(lock[0].displayName). The source label only decides when the text is too short to detect.")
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
    @AppStorage(Pref.fastModel) private var fast = ""
    @AppStorage(Pref.qualityModel) private var quality = ""
    @AppStorage(Pref.fallback) private var fallback = true
    @State private var key = Keychain.read() ?? ""
    @State private var saved = false

    var body: some View {
        Form {
            Section {
                HStack {
                    SecureField("OpenRouter key", text: $key)
                    Button("Save") {
                        Keychain.save(key.trimmingCharacters(in: .whitespacesAndNewlines))
                        saved = true
                    }
                }
                Link("Get a key at openrouter.ai/keys", destination: URL(string: "https://openrouter.ai/keys")!)
            } footer: {
                Text(saved ? "Saved in Keychain." : "Stored in Keychain and sent only in the Authorization header.")
            }
            Section {
                TextField("Fast (default)", text: $fast)
                TextField("Quality (⌥⌘↩)", text: $quality)
                Toggle("If one model fails, try the other", isOn: $fallback)
            } footer: {
                Text("Any OpenRouter model id. Fallback is done by OpenRouter.")
            }
        }
        .formStyle(.grouped)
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
