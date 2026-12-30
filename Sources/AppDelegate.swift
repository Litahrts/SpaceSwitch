import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let hotKeys = HotKeyManager()
    private let hud = SwitcherHUD()
    private let windowRecency = WindowRecency()
    private var isSwitching = false
    private var optionMonitor: Any?
    private var localKeyMonitor: Any?
    private var accessibilityTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupHUDCallbacks()
        ensureAccessibility()
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        hotKeys.onHotKey = { [weak self] action in
            self?.handleHotKey(action)
        }
        hotKeys.register()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeys.unregister()
        windowRecency.stop()
        stopMonitors()
        accessibilityTimer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = NSImage(
                systemSymbolName: "arrow.left.arrow.right.square",
                accessibilityDescription: "SpaceSwitch"
            )
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "SpaceSwitch — ⌥Tab (current Space)", action: nil, keyEquivalent: "")
            .isEnabled = false
        menu.addItem(NSMenuItem.separator())

        let axItem = NSMenuItem(
            title: "Open Accessibility Settings",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        axItem.target = self
        menu.addItem(axItem)

        let helpItem = NSMenuItem(
            title: "About / Help",
            action: #selector(showHelp),
            keyEquivalent: ""
        )
        helpItem.target = self
        menu.addItem(helpItem)

        menu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "Quit SpaceSwitch", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem?.menu = menu
    }

    private func setupHUDCallbacks() {
        hud.onCancel = { [weak self] in
            self?.cancelSwitching()
        }
        hud.onConfirm = { [weak self] window in
            self?.confirm(window)
        }
    }

    private func ensureAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(opts)
        if trusted {
            windowRecency.start()
        } else {
            // Start observing windows when the user grants access.
            accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                if AXIsProcessTrusted() {
                    self?.windowRecency.start()
                    self?.accessibilityTimer?.invalidate()
                    self?.accessibilityTimer = nil
                }
            }
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showHelp() {
        let alert = NSAlert()
        alert.messageText = "SpaceSwitch"
        alert.informativeText = """
        ⌥ + Tab — next window on the current Space
        ⌥ + ⇧ + Tab — previous window
        ← / → — move selection
        Hover over an icon — move selection
        Release ⌥ — activate selection
        Return — activate selection
        Click an icon — activate its window
        Esc — cancel

        ⌘ + Tab — macOS app switcher

        Grant Accessibility permission to select individual windows:
        System Settings → Privacy & Security → Accessibility → SpaceSwitch
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Open Accessibility")
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            openAccessibilitySettings()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func handleHotKey(_ action: HotKeyManager.Action) {
        if !isSwitching {
            beginSwitching(initial: action)
        } else {
            switch action {
            case .next: hud.selectNext()
            case .previous: hud.selectPrevious()
            }
        }
    }

    private func beginSwitching(initial: HotKeyManager.Action) {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let snapshot = WindowList.currentSpaceSnapshot(excludingPID: selfPID)
        let windows = windowRecency.ordered(snapshot.windows)
        guard !windows.isEmpty else { return }

        isSwitching = true

        // Start after the currently focused window.
        let index = initial == .previous ? windows.count - 1 : min(1, windows.count - 1)
        hud.show(windows: windows, selectedIndex: index, frontmostWindowBounds: snapshot.frontmostWindowBounds)
        startMonitors()
        // Make HUD able to receive Esc / arrows without stealing focus permanently.
        hud.makeKeyAndOrderFront(nil)
        // Window lookup can outlast a quick tap of the shortcut.
        handleFlagsChanged(NSEvent.modifierFlags)
    }

    private func startMonitors() {
        stopMonitors()

        optionMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event.modifierFlags)
        }
        // Local too, while HUD is key.
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .flagsChanged {
                self.handleFlagsChanged(event.modifierFlags)
                return nil
            }
            if event.type == .keyDown {
                self.hud.keyDown(with: event)
                return nil
            }
            return event
        }
    }

    private func stopMonitors() {
        if let optionMonitor {
            NSEvent.removeMonitor(optionMonitor)
            self.optionMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    private func handleFlagsChanged(_ flags: NSEvent.ModifierFlags) {
        guard isSwitching, !flags.contains(.option) else { return }
        if let window = hud.selectedWindow() {
            confirm(window)
        } else {
            cancelSwitching()
        }
    }

    private func confirm(_ window: SwitchableWindow) {
        guard isSwitching else { return }
        isSwitching = false
        stopMonitors()
        hud.hide()
        WindowList.activate(window)
    }

    private func cancelSwitching() {
        guard isSwitching else { return }
        isSwitching = false
        stopMonitors()
        hud.hide()
    }

    @objc private func activeSpaceChanged(_ notification: Notification) {
        cancelSwitching()
    }
}
