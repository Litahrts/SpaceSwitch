import AppKit
import Carbon

private let hotKeySignature: OSType = 0x53505357 // "SPSW"

final class HotKeyManager {
    enum Action {
        case next
        case previous
    }

    var onHotKey: ((Action) -> Void)?

    private var nextHotKeyRef: EventHotKeyRef?
    private var prevHotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    private static weak var active: HotKeyManager?

    private let nextID = EventHotKeyID(signature: hotKeySignature, id: 1)
    private let prevID = EventHotKeyID(signature: hotKeySignature, id: 2)

    func register() {
        unregister()
        HotKeyManager.active = self

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, event, _) -> OSStatus in
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return noErr }
                guard hotKeyID.signature == hotKeySignature else { return noErr }

                DispatchQueue.main.async {
                    guard let manager = HotKeyManager.active else { return }
                    if hotKeyID.id == 1 {
                        manager.onHotKey?(.next)
                    } else if hotKeyID.id == 2 {
                        manager.onHotKey?(.previous)
                    }
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &handlerRef
        )

        // Option + Tab
        RegisterEventHotKey(
            UInt32(kVK_Tab),
            UInt32(optionKey),
            nextID,
            GetApplicationEventTarget(),
            0,
            &nextHotKeyRef
        )
        // Option + Shift + Tab
        RegisterEventHotKey(
            UInt32(kVK_Tab),
            UInt32(optionKey | shiftKey),
            prevID,
            GetApplicationEventTarget(),
            0,
            &prevHotKeyRef
        )
    }

    func unregister() {
        if HotKeyManager.active === self {
            HotKeyManager.active = nil
        }
        if let nextHotKeyRef {
            UnregisterEventHotKey(nextHotKeyRef)
            self.nextHotKeyRef = nil
        }
        if let prevHotKeyRef {
            UnregisterEventHotKey(prevHotKeyRef)
            self.prevHotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }

    deinit {
        unregister()
    }
}
