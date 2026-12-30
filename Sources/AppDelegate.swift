import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let switcher = WindowSwitcher()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        switcher.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        switcher.stop()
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
}
