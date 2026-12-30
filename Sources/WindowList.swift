import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import OSLog

struct SwitchableWindow {
    let id: CGWindowID
    let application: NSRunningApplication
    let appName: String
    let title: String
    let icon: NSImage
    let accessibilityElement: AXUIElement?

    var identity: WindowIdentity {
        WindowIdentity(processID: application.processIdentifier, windowID: id)
    }
}

enum WindowList {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SpaceSwitch", category: "WindowActivation")

    private struct WindowInfo {
        let id: CGWindowID
        let pid: pid_t
        let title: String?
        let bounds: CGRect?
    }

    private typealias GetWindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    // macOS has no public AX-to-Core Graphics window ID API. Look up the
    // bridge at runtime so the single-window fallback works without it.
    private static let getWindowID: GetWindowID? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(defaultHandle, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: GetWindowID.self)
    }()

    static func currentSpaceSnapshot(excludingPID: pid_t) -> (windows: [SwitchableWindow], frontmostWindowBounds: CGRect?) {
        let workspace = NSWorkspace.shared
        let frontmostPID = workspace.frontmostApplication?.processIdentifier
        let apps = Dictionary(uniqueKeysWithValues: workspace.runningApplications
            .filter { $0.processIdentifier != excludingPID && $0.activationPolicy == .regular && !$0.isTerminated }
            .map { ($0.processIdentifier, $0) })
        let canReadAccessibility = AXIsProcessTrusted() && getWindowID != nil
        var accessibilityWindowsByPID: [pid_t: [CGWindowID: AXUIElement]] = [:]
        var allWindowIDsByPID: [pid_t: [CGWindowID]]?

        // Core Graphics returns front-to-back order, including covered windows
        // on the current Space. AX can also contain windows from other Spaces.
        let onScreen = windowInfo(onScreenOnly: true)
        let frontmostWindowBounds = onScreen.first { $0.pid == frontmostPID }?.bounds
        let windows: [SwitchableWindow] = onScreen.compactMap { info in
            guard let app = apps[info.pid] else { return nil }

            if canReadAccessibility && accessibilityWindowsByPID[info.pid] == nil {
                accessibilityWindowsByPID[info.pid] = accessibilityWindows(for: info.pid)
            }
            let element = accessibilityWindowsByPID[info.pid]?[info.id]
            if element == nil {
                if allWindowIDsByPID == nil {
                    allWindowIDsByPID = allWindowIDs()
                }
                // App-level activation is safe only when there is no other
                // normal-layer window to activate, even on a different Space.
                guard allWindowIDsByPID?[info.pid] == [info.id] else { return nil }
            }

            let appName = app.localizedName ?? app.bundleIdentifier ?? "App \(info.pid)"
            return SwitchableWindow(
                id: info.id,
                application: app,
                appName: appName,
                title: element.flatMap(accessibilityTitle) ?? info.title ?? "Untitled Window",
                icon: app.icon ?? NSImage(size: NSSize(width: 64, height: 64)),
                accessibilityElement: element
            )
        }
        return (windows, frontmostWindowBounds)
    }

    static func activate(_ window: SwitchableWindow) {
        let app = window.application
        let pid = app.processIdentifier
        guard !app.isTerminated, windowInfo(onScreenOnly: true).contains(where: {
            $0.id == window.id && $0.pid == pid
        }) else {
            logger.debug("Ignoring activation for a window no longer on the current Space.")
            return
        }

        if let element = window.accessibilityElement {
            let result = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            guard result == .success else {
                logger.error("Accessibility could not raise the selected window (AXError \(result.rawValue)).")
                return
            }
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            let axApp = AXUIElementCreateApplication(pid)
            if AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue) != .success {
                activateApplication(app)
            }
        } else if allWindowIDs()[pid] == [window.id] {
            activateApplication(app)
        }
    }

    private static func windowInfo(onScreenOnly: Bool) -> [WindowInfo] {
        let options: CGWindowListOption = onScreenOnly
            ? [.optionOnScreenOnly, .excludeDesktopElements]
            : [.optionAll, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []

        return windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t
            else { return nil }

            var bounds: CGRect?
            if onScreenOnly {
                let alpha = window[kCGWindowAlpha as String] as? Double ?? 1
                guard alpha > 0.01 else { return nil }
                if let rawBounds = window[kCGWindowBounds as String] as? [String: CGFloat] {
                    guard (rawBounds["Width"] ?? 0) >= 40, (rawBounds["Height"] ?? 0) >= 40 else { return nil }
                    bounds = CGRect(dictionaryRepresentation: rawBounds as CFDictionary)
                }
            }

            let title = nonemptyTitle(window[kCGWindowName as String] as? String)
            return WindowInfo(id: id, pid: pid, title: title, bounds: bounds)
        }
    }

    static func allWindowIDs() -> [pid_t: [CGWindowID]] {
        Dictionary(grouping: windowInfo(onScreenOnly: false), by: \.pid).mapValues { $0.map(\.id) }
    }

    static func windowID(for element: AXUIElement) -> CGWindowID? {
        guard let getWindowID else { return nil }
        var id = kCGNullWindowID
        guard getWindowID(element, &id) == .success, id != kCGNullWindowID else { return nil }
        return id
    }

    private static func accessibilityWindows(for pid: pid_t) -> [CGWindowID: AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement]
        else { return [:] }

        var result: [CGWindowID: AXUIElement] = [:]
        for window in windows {
            if let id = windowID(for: window), result[id] == nil {
                result[id] = window
            }
        }
        return result
    }

    private static func accessibilityTitle(_ window: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value) == .success
        else { return nil }
        return nonemptyTitle(value as? String)
    }

    private static func nonemptyTitle(_ title: String?) -> String? {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        return title
    }

    private static func activateApplication(_ app: NSRunningApplication) {
        let accepted: Bool
        if #available(macOS 14.0, *) {
            accepted = app.activate()
        } else {
            accepted = app.activate(options: [.activateIgnoringOtherApps])
        }
        if !accepted {
            logger.error("macOS rejected the request to activate the selected application.")
        }
    }
}
