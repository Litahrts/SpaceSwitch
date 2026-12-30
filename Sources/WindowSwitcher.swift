import AppKit
import ApplicationServices

final class WindowSwitcher: NSObject {
    private let hotKeys = HotKeyManager()
    private let hud = SwitcherHUD()
    private let recency = WindowRecency()
    private let workspace = NSWorkspace.shared
    private var optionMonitor: Any?
    private var localKeyMonitor: Any?
    private var accessibilityTimer: Timer?

    func start() {
        hud.onCancel = { [weak self] in self?.endSession() }
        hud.onConfirm = { [weak self] in self?.confirm($0) }
        hotKeys.onHotKey = { [weak self] in self?.handleHotKey($0) }
        workspace.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )

        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        AXIsProcessTrustedWithOptions(options as CFDictionary)
        updateAccessibility()
        hotKeys.register()
    }

    func stop() {
        hotKeys.unregister()
        endSession()
        recency.stop()
        accessibilityTimer?.invalidate()
        accessibilityTimer = nil
        workspace.notificationCenter.removeObserver(self)
    }

    private func updateAccessibility() {
        if AXIsProcessTrusted() {
            recency.start()
            accessibilityTimer?.invalidate()
            accessibilityTimer = nil
        } else {
            recency.stop()
            guard accessibilityTimer == nil else { return }
            accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] timer in
                guard let self else {
                    timer.invalidate()
                    return
                }
                self.updateAccessibility()
            }
        }
    }

    private func handleHotKey(_ direction: WindowSelection.Direction) {
        if hud.hasSelection {
            hud.moveSelection(direction)
            return
        }

        updateAccessibility()
        let snapshot = WindowList.currentSpaceSnapshot(excludingPID: ProcessInfo.processInfo.processIdentifier)
        let windows = recency.ordered(snapshot.windows)
        guard let selection = WindowSelection(windows: windows, initially: direction) else { return }

        hud.show(selection, frontmostWindowBounds: snapshot.frontmostWindowBounds)
        startMonitors()
        hud.makeKeyAndOrderFront(nil)
        // The user may release Option while the window list is being collected.
        handleFlagsChanged(NSEvent.modifierFlags)
    }

    private func startMonitors() {
        optionMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event.modifierFlags)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            guard let self, self.hud.hasSelection else { return event }
            switch event.type {
            case .flagsChanged:
                self.handleFlagsChanged(event.modifierFlags)
            case .keyDown:
                self.hud.keyDown(with: event)
            default:
                return event
            }
            return nil
        }
    }

    private func handleFlagsChanged(_ flags: NSEvent.ModifierFlags) {
        guard !flags.contains(.option), let window = hud.selectedWindow else { return }
        confirm(window)
    }

    private func confirm(_ window: SwitchableWindow) {
        guard hud.hasSelection else { return }
        endSession()
        WindowList.activate(window)
    }

    private func endSession() {
        guard hud.hasSelection else { return }
        if let optionMonitor { NSEvent.removeMonitor(optionMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        optionMonitor = nil
        localKeyMonitor = nil
        hud.hide()
    }

    @objc private func activeSpaceChanged(_ notification: Notification) {
        endSession()
    }
}
