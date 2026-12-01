import AppKit
import Carbon.HIToolbox
import NaturalLanguage
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let controller = TranslationController()
    private let panel = ShelfPanel()
    private var notchPanel: NSPanel?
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
        HotKeys.shared.register(keyCode: kVK_Space, modifiers: optionKey) { [unowned self] in toggleShelf() }
        HotKeys.shared.register(keyCode: kVK_ANSI_T, modifiers: optionKey | shiftKey) { [unowned self] in translateSelection() }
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

    private static var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main }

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
        if let notchPanel, let notch = Self.notchRect(screen) { notchPanel.setFrame(notch, display: true) }
    }

    private func show(byHover: Bool = false) {
        openedByHover = byHover
        panel.hasInteracted = false
        // First run: ask for the key up front instead of after the first Translate.
        let provider = Route.load(.fast).provider
        if provider.needsKey, Keychain.read(provider) == nil { controller.keyProvider = provider }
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

    private func setUpNotchHover() {
        guard let screen = Self.screen, let rect = Self.notchRect(screen) else { return }
        let hoverPanel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hoverPanel.level = .statusBar
        hoverPanel.backgroundColor = .black // hidden behind the camera housing
        hoverPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let view = NotchHoverView()
        view.onEnter = { [unowned self] in
            if UserDefaults.standard.bool(forKey: Pref.notchHover), !panel.isVisible { show(byHover: true) }
        }
        hoverPanel.contentView = view
        hoverPanel.orderFrontRegardless()
        notchPanel = hoverPanel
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
            let host = NSHostingController(rootView: SettingsView())
            host.sizingOptions = .preferredContentSize // the window follows each tab's height
            let window = NSWindow(contentViewController: host)
            window.title = "Parley Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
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
        guard let text = Accessibility.selectedText(), !text.allSatisfy(\.isWhitespace) else { return NSSound.beep() }
        controller.input = text
        show()
        controller.translate()
    }

    private func replaceSelection() {
        let text = controller.output
        guard !text.isEmpty else { return }
        if Accessibility.isTrusted(prompt: true), Accessibility.replaceSelection(with: text) {
            hide()
        } else {
            Clipboard.copyPlain(text) // the user can still paste it themselves
            NSSound.beep()
        }
    }
}
