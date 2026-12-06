#if os(iOS)
import SwiftUI

/// The iPad app: the Mac's panel filling a window, with Settings on a sheet.
struct ParleyApp: App {
    init() { Pref.register() }

    var body: some Scene {
        WindowGroup { PadWindow() }
    }
}

private struct PadWindow: View {
    @State private var c = TranslationController()
    @State private var showsSettings = false
    @State private var importing = false
    @State private var exporting = false

    var body: some View {
        TranslatorView(c: c, actions: ShellActions(
            toggleDock: {}, openSettings: { showsSettings = true }, replace: {},
            escape: { c.stop() }, hoverChanged: { _ in },
            openFile: { importing = true }, openURL: { c.open($0) }, saveFile: { exporting = true }))
            // Side by side when there's room, stacked in portrait or a narrow window: the Mac's shelf and dock layouts.
            .onGeometryChange(for: Bool.self) { $0.size.width < 900 } action: { c.isDocked = $0 }
            .background(Palette.shell.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .sheet(isPresented: $showsSettings, onDismiss: c.askForSetup) { SettingsSheet() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                if case .success(let url) = result { c.open(url) }
            }
            .fileExporter(isPresented: $exporting, item: c.result, contentTypes: [.plainText], defaultFilename: c.saveName) { _ in }
            .onAppear {
                c.revealed = true
                c.askForSetup()
            }
    }
}
#endif
