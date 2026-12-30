import AppKit
import ApplicationServices

final class WindowRecency {
    private let workspace = NSWorkspace.shared
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [pid_t: AXObserver] = [:]
    private var history = WindowHistory()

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
        history = WindowHistory()
    }

    func ordered(_ windows: [SwitchableWindow]) -> [SwitchableWindow] {
        guard !windows.isEmpty else { return [] }

        if !workspaceObservers.isEmpty, let app = workspace.frontmostApplication {
            recordFocusedWindow(in: app)
        }
        if !history.isEmpty {
            history.removeClosedWindows(existing: WindowList.allWindowIDs())
        }
        return history.ordered(windows, by: \.identity)
    }

    private func applicationChanged(_ notification: Notification) {
        guard !workspaceObservers.isEmpty,
              let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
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
            history.removeWindows(for: pid)
        default:
            break
        }
    }

    private func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid > 0, pid != ownPID, !app.isTerminated, app.activationPolicy == .regular, appObservers[pid] == nil
        else { return }

        var observer: AXObserver?
        let result = AXObserverCreate(pid, { observer, element, notification, context in
            guard let context else { return }
            let recency = Unmanaged<WindowRecency>.fromOpaque(context).takeUnretainedValue()
            recency.windowChanged(element, observer: observer, notification: notification as String)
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

    private func windowChanged(_ element: AXUIElement, observer: AXObserver, notification: String) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, appObservers[pid] === observer else { return }
        if notification == kAXWindowCreatedNotification {
            if !record(element, pid: pid) {
                // Some apps emit the creation event before assigning a window ID.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.appObservers[pid] === observer else { return }
                    self.record(element, pid: pid)
                }
            }
        } else if let app = workspace.frontmostApplication, pid == app.processIdentifier, !record(element, pid: pid) {
            let attribute = notification == kAXMainWindowChangedNotification
                ? kAXMainWindowAttribute
                : kAXFocusedWindowAttribute
            recordWindow(in: app, attribute: attribute)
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
        record(value as! AXUIElement, pid: app.processIdentifier)
    }

    @discardableResult
    private func record(_ element: AXUIElement, pid: pid_t) -> Bool {
        guard let id = WindowList.windowID(for: element) else { return false }
        history.record(WindowIdentity(processID: pid, windowID: id))
        return true
    }
}
