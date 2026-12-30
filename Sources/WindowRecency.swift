import AppKit
import ApplicationServices

final class WindowRecency {
    private struct WindowKey: Hashable {
        let pid: pid_t
        let id: CGWindowID
    }

    private let workspace = NSWorkspace.shared
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [pid_t: AXObserver] = [:]
    private var ranks: [WindowKey: Int] = [:]
    private var nextRank = 0

    deinit {
        stop()
    }

    func start() {
        guard workspaceObservers.isEmpty else { return }
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ] {
            let observer = workspace.notificationCenter.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] notification in
                self?.applicationChanged(notification)
            }
            workspaceObservers.append(observer)
        }
        for app in workspace.runningApplications {
            observe(app)
        }
        if let app = workspace.frontmostApplication {
            recordFocusedWindow(in: app)
        }
    }

    func stop() {
        workspaceObservers.forEach(workspace.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
        for observer in appObservers.values {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        appObservers.removeAll()
    }

    func ordered(_ windows: [SwitchableWindow]) -> [SwitchableWindow] {
        guard !windows.isEmpty else { return [] }

        if !workspaceObservers.isEmpty, let app = workspace.frontmostApplication {
            recordFocusedWindow(in: app)
        }
        if !ranks.isEmpty {
            let existing = WindowList.allWindowIDs().mapValues(Set.init)
            if !existing.isEmpty {
                ranks = ranks.filter { existing[$0.key.pid]?.contains($0.key.id) == true }
            }
        }

        // Swift's stable sort preserves the WindowServer order for windows
        // whose focus or creation we haven't observed, such as at launch.
        return windows.sorted { rank(of: $0) > rank(of: $1) }
    }

    private func rank(of window: SwitchableWindow) -> Int {
        ranks[WindowKey(pid: window.application.processIdentifier, id: window.id)] ?? 0
    }

    private func applicationChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }

        switch notification.name {
        case NSWorkspace.didLaunchApplicationNotification:
            observe(app)
        case NSWorkspace.didActivateApplicationNotification:
            observe(app)
            recordFocusedWindow(in: app)
        case NSWorkspace.didTerminateApplicationNotification:
            let pid = app.processIdentifier
            if let observer = appObservers.removeValue(forKey: pid) {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            }
            ranks = ranks.filter { $0.key.pid != pid }
        default:
            break
        }
    }

    private func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid > 0, pid != ownPID, app.activationPolicy == .regular, appObservers[pid] == nil
        else { return }

        var observer: AXObserver?
        let result = AXObserverCreate(pid, { _, element, notification, context in
            guard let context else { return }
            let recency = Unmanaged<WindowRecency>.fromOpaque(context).takeUnretainedValue()
            recency.windowChanged(element, notification: notification as String)
        }, &observer)
        guard result == .success, let observer else { return }

        let axApp = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var registered = false
        for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification] {
            if AXObserverAddNotification(observer, axApp, name as CFString, context) == .success {
                registered = true
            }
        }
        if registered {
            appObservers[pid] = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }

    private func windowChanged(_ element: AXUIElement, notification: String) {
        if notification == kAXWindowCreatedNotification {
            if !record(element) {
                // Some apps emit the creation event before assigning a window ID.
                DispatchQueue.main.async { [weak self] in
                    _ = self?.record(element)
                }
            }
        } else if let app = workspace.frontmostApplication {
            var pid: pid_t = 0
            if AXUIElementGetPid(element, &pid) == .success, pid == app.processIdentifier, !record(element) {
                let attribute = notification == kAXMainWindowChangedNotification
                    ? kAXMainWindowAttribute
                    : kAXFocusedWindowAttribute
                recordWindow(in: app, attribute: attribute)
            }
        }
    }

    private func recordFocusedWindow(in app: NSRunningApplication) {
        recordWindow(in: app, attribute: kAXFocusedWindowAttribute)
    }

    private func recordWindow(in app: NSRunningApplication, attribute: String) {
        guard app.processIdentifier != ownPID, app.activationPolicy == .regular else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return }
        record(value as! AXUIElement)
    }

    @discardableResult
    private func record(_ element: AXUIElement) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success,
              let id = WindowList.windowID(for: element)
        else { return false }

        nextRank += 1
        ranks[WindowKey(pid: pid, id: id)] = nextRank
        return true
    }
}
