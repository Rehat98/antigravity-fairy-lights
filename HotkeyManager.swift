import Foundation
import Carbon

public enum HotkeyAction: UInt32, CaseIterable {
    case demo = 1
    case repair = 2
    case thinking = 3
    case pass = 4
    case strum = 5
    case resetOff = 6

    var keyCode: UInt32 {
        switch self {
        case .demo: return UInt32(kVK_ANSI_D)
        case .repair: return UInt32(kVK_ANSI_E)
        case .thinking: return UInt32(kVK_ANSI_T)
        case .pass: return UInt32(kVK_ANSI_G)
        case .strum: return UInt32(kVK_ANSI_S)
        case .resetOff: return UInt32(kVK_ANSI_R)
        }
    }
}

public final class HotkeyManager {
    private let onAction: (HotkeyAction) -> Void
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private let signature: OSType = 0x4147_464C // 'AGFL'

    public init(onAction: @escaping (HotkeyAction) -> Void) {
        self.onAction = onAction
    }

    deinit {
        unregisterAll()
    }

    public func registerAll() {
        unregisterAll()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData = userData, let eventRef = eventRef else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if err == noErr, hotKeyID.signature == manager.signature,
                   let action = HotkeyAction(rawValue: hotKeyID.id) {
                    DispatchQueue.main.async {
                        manager.onAction(action)
                    }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
        guard status == noErr else { return }

        let modifiers = UInt32(controlKey | optionKey | shiftKey)
        for action in HotkeyAction.allCases {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: signature, id: action.rawValue)
            let regStatus = RegisterEventHotKey(
                action.keyCode,
                modifiers,
                hkID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if regStatus == noErr, let ref = ref {
                hotKeyRefs.append(ref)
            }
        }
    }

    public func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }
}
