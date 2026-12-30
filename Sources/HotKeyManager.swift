import AppKit
import Carbon
import OSLog

final class HotKeyManager {
    var onHotKey: ((WindowSelection.Direction) -> Void)?

    private static let signature: OSType = 0x53505357 // "SPSW"
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SpaceSwitch", category: "HotKeys")
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var generation: UInt = 0

    func register() {
        unregister()
        let target = GetApplicationEventTarget()
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            target,
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(context).takeUnretainedValue()
                return manager.receive(event)
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
        guard status == noErr else {
            Self.logger.error("Could not install the global shortcut handler (OSStatus \(status)).")
            return
        }
        register(modifiers: UInt32(optionKey), id: 1, target: target)
        register(modifiers: UInt32(optionKey | shiftKey), id: 2, target: target)
    }

    private func register(modifiers: UInt32, id: UInt32, target: EventTargetRef?) {
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_Tab), modifiers, EventHotKeyID(signature: Self.signature, id: id),
            target, 0, &reference
        )
        if status == noErr, let reference {
            hotKeyRefs.append(reference)
        } else {
            Self.logger.error("Could not register shortcut \(id) (OSStatus \(status)).")
        }
    }

    private func receive(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        guard status == noErr, id.signature == Self.signature else { return OSStatus(eventNotHandledErr) }
        let direction: WindowSelection.Direction
        switch id.id {
        case 1: direction = .next
        case 2: direction = .previous
        default: return OSStatus(eventNotHandledErr)
        }

        let generation = self.generation
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == self.generation else { return }
            self.onHotKey?(direction)
        }
        return noErr
    }

    func unregister() {
        generation &+= 1
        for reference in hotKeyRefs {
            UnregisterEventHotKey(reference)
        }
        hotKeyRefs.removeAll()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }

    deinit {
        unregister()
    }
}
