import AppKit
import Carbon.HIToolbox
import NaturalLanguage
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let controller = TranslationController()
    private let panel = ShelfPanel()
    private var mouseMonitors: [Any] = []
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var openedByHover = false
    private var hideToken = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        Pref.register()
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = mainMenu()

        let actions = ShellActions(
            toggleDock: { [unowned self] in toggleDock() },
            openSettings: { [unowned self] in openSettings() },
            replace: { [unowned self] in replaceSelection() },
            escape: { [unowned self] in escape() },
            hoverChanged: { [unowned self] inside in
                if !inside, openedByHover, !panel.hasInteracted { hide() }
            })
        let hosting = NSHostingView(rootView: TranslatorView(c: controller, actions: actions))
        hosting.sizingOptions = []
        panel.contentView = hosting
        panel.delegate = self

        setUpStatusItem()
        setUpNotchHover()
        HotKeys.shared.register("⌥ Space", keyCode: kVK_Space, modifiers: optionKey) { [unowned self] in toggleShelf() }
        HotKeys.shared.register("⌥ ⇧ T", keyCode: kVK_ANSI_T, modifiers: optionKey | shiftKey) { [unowned self] in translateSelection() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
        if controller.isDocked { show() }
    }

    /// parley://open?text=…&from=fr&dock=1 opens the panel with text, for Shortcuts, Raycast or Alfred;
    /// parley://settings?tab=model opens Settings on a tab.
    /// It never translates by itself, so a web page can't spend the user's credits.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "parley" {
            if url.host == "settings" {
                let tab = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "tab" }?.value
                if let tab { UserDefaults.standard.set(tab, forKey: Pref.settingsTab) }
                openSettings()
                continue
            }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            if let text = value("text") { controller.input = text }
            if let from = value("from") { controller.sourceLabel = from == "auto" ? nil : NLLanguage(rawValue: from) }
            if let dock = value("dock") {
                controller.isDocked = dock == "1"
                UserDefaults.standard.set(controller.isDocked, forKey: Pref.docked)
            }
            DispatchQueue.main.async { self.show() } // after activation settles, so the panel ends up key
        }
    }

    // MARK: Showing

    /// The screen you're working on: the one with the pointer. On a notched screen the shelf grows from
    /// the notch; on others it hangs from the menu bar.
    private static var screen: NSScreen? {
        NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
    }

    private func layout() {
        guard let screen = Self.screen else { return }
        if controller.isDocked {
            let visible = screen.visibleFrame
            panel.level = .floating
            panel.setFrame(NSRect(x: visible.maxX - 408, y: visible.minY + 8, width: 400, height: visible.height - 16), display: true)
        } else {
            let frame = screen.frame
            let width = min(1040, frame.width - 160) + 2 * ShelfShape.ear
            let height: CGFloat = 420
            // Notched screens: flush with the top edge. Others: hang from the menu bar.
            let top = screen.safeAreaInsets.top > 0 ? frame.maxY : screen.visibleFrame.maxY
            panel.level = .statusBar
            panel.setFrame(NSRect(x: frame.midX - width / 2, y: top - height, width: width, height: height), display: true)
        }
        // The shelf grows from the notch's exact size, and its top row fills the notch's band.
        let notch = Self.notchRect(screen)
        let size = panel.frame.size
        controller.notchHeight = notch?.height ?? 0
        controller.revealFrom = notch.map { CGSize(width: $0.width / size.width, height: $0.height / size.height) }
            ?? CGSize(width: 0.32, height: 0.12)
    }

    private func show(byHover: Bool = false) {
        openedByHover = byHover
        panel.hasInteracted = false
        // First run: ask for the key up front instead of after the first Translate.
        let provider = Route.load(controller.useQuality ? .quality : .fast).provider
        if provider.needsKey, Keychain.read(provider) == nil { controller.keyProvider = provider }
        if provider == .chatGPT, ChatGPTAccount.session == nil, controller.planNotice == nil { controller.planNotice = .signIn }
        layout()
        hideToken += 1 // a show cancels a pending hide
        let entering = !panel.isVisible || !controller.revealed
        if entering { controller.revealed = false }
        if byHover {
            panel.orderFrontRegardless()
        } else {
            panel.makeKeyAndOrderFront(nil)
            controller.focusRequest += 1
        }
        if entering {
            DispatchQueue.main.async { [self] in
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { controller.revealed = true }
            }
        }
    }

    private func hide() {
        guard !controller.isDocked, panel.isVisible else { return }
        hideToken += 1
        let token = hideToken
        withAnimation(.easeIn(duration: 0.14)) { controller.revealed = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            if token == hideToken { panel.orderOut(nil) }
        }
    }

    private func toggleShelf() {
        if panel.isVisible, panel.isKeyWindow || openedByHover, !controller.isDocked { hide() } else { show() }
    }

    private func toggleDock() {
        controller.isDocked.toggle()
        UserDefaults.standard.set(controller.isDocked, forKey: Pref.docked)
        show()
    }

    private func escape() {
        if controller.phase == .streaming { controller.stop() } else { hide() }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) === panel else { return }
        DispatchQueue.main.async { [self] in
            // Close when the user moves to another app, not when Parley itself
            // was brought forward (a parley:// link).
            if NSWorkspace.shared.frontmostApplication != .current { hide() }
        }
    }

    // MARK: Notch, status item, menus

    private static func notchRect(_ screen: NSScreen) -> NSRect? {
        let inset = screen.safeAreaInsets.top
        guard inset > 0 else { return nil }
        let frame = screen.frame
        let left = screen.auxiliaryTopLeftArea?.width ?? (frame.width / 2 - 100)
        let right = screen.auxiliaryTopRightArea?.width ?? (frame.width / 2 - 100)
        return NSRect(x: frame.minX + left, y: frame.maxY - inset, width: frame.width - left - right, height: inset)
    }

    /// Opens the shelf when the pointer reaches the notch. Watches pointer moves instead of putting a
    /// window over the notch, so nothing is drawn there; mouse monitors need no permission.
    private func setUpNotchHover() {
        // Installed even when no notched screen is attached yet: a lid opened later brings one.
        let check: () -> Void = { [weak self] in
            guard let self, UserDefaults.standard.bool(forKey: Pref.notchHover), !panel.isVisible else { return }
            let pointer = NSEvent.mouseLocation
            // The pointer stops at the top edge, which NSRect.contains leaves out.
            if NSScreen.screens.contains(where: { Self.notchRect($0)?.insetBy(dx: 0, dy: -1).contains(pointer) ?? false }) {
                show(byHover: true)
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { _ in MainActor.assumeIsolated(check) }) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { event in check(); return event }) {
            mouseMonitors.append(local)
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "Parley")
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    @objc private func statusItemClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp else { return toggleShelf() }
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Parley", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc func openSettings() {
        hide()
        if settingsWindow == nil {
            settingsWindow = SettingsWindow.make()
            settingsWindow?.center()
        }
        if let tab = UserDefaults.standard.string(forKey: Pref.settingsTab), let settingsWindow {
            SettingsWindow.select(tab, in: settingsWindow)
            UserDefaults.standard.removeObject(forKey: Pref.settingsTab)
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
        // Don't start in the key field: it would open the Passwords suggestion straight away.
        DispatchQueue.main.async { [weak self] in self?.settingsWindow?.makeFirstResponder(nil) }
    }

    private func mainMenu() -> NSMenu {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Quit Parley", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z").keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }

    // MARK: Selection in other apps

    private func translateSelection() {
        guard Accessibility.isTrusted(prompt: true) else { return }
        Task {
            var text = Accessibility.selectedText() ?? ""
            // ⌘C would reach the shelf, not the other app, while the shelf has the keyboard.
            if text.isEmpty, !panel.isKeyWindow { text = await Accessibility.copySelection() ?? "" }
            guard !text.allSatisfy(\.isWhitespace) else { return NSSound.beep() }
            controller.input = text
            show()
            controller.translate()
        }
    }

    private func replaceSelection() {
        let text = controller.output
        guard !text.isEmpty else { return }
        guard Accessibility.isTrusted(prompt: true) else {
            Clipboard.copyPlain(text) // the user can still paste it themselves
            return NSSound.beep()
        }
        if Accessibility.replaceSelection(with: text) { return hide() }
        // The app doesn't take text through Accessibility: paste with ⌘V. The panel leaves the screen first,
        // so the keyboard goes back to the app (the dock returns afterwards).
        let docked = controller.isDocked
        if docked { panel.orderOut(nil) } else { hide() }
        Task {
            try? await Task.sleep(for: .milliseconds(200)) // past hide()'s 0.15 s exit
            await Accessibility.paste(text)
            if docked { panel.orderFrontRegardless() }
        }
    }
}
