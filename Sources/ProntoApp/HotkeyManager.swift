import Carbon
import Foundation

@MainActor
final class HotkeyManager {
    private var toggleHotKeyRef: EventHotKeyRef?
    private var joinHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    var onTogglePopover: (() -> Void)?
    var onJoinMeeting: (() -> Void)?

    private static weak var sharedInstance: HotkeyManager?

    init() {
        HotkeyManager.sharedInstance = self
        installHandler()
    }

    deinit {
        if let ref = toggleHotKeyRef { UnregisterEventHotKey(ref) }
        if let ref = joinHotKeyRef { UnregisterEventHotKey(ref) }
        if let handler = eventHandlerRef { RemoveEventHandler(handler) }
    }

    func registerDefaults(enableGlobalJoin: Bool) {
        if let ref = toggleHotKeyRef {
            UnregisterEventHotKey(ref)
            toggleHotKeyRef = nil
        }
        if let ref = joinHotKeyRef {
            UnregisterEventHotKey(ref)
            joinHotKeyRef = nil
        }

        // ⌥⌘N -> Toggle Pronto popover
        let toggleID = EventHotKeyID(signature: OSType(0x50524E54), id: 1) // 'PRNT'
        RegisterEventHotKey(
            UInt32(kVK_ANSI_N),
            UInt32(cmdKey | optionKey),
            toggleID,
            GetApplicationEventTarget(),
            0,
            &toggleHotKeyRef
        )

        if enableGlobalJoin {
            // ⌥⌘J -> Join active/next meeting from anywhere
            let joinID = EventHotKeyID(signature: OSType(0x50524E54), id: 2)
            RegisterEventHotKey(
                UInt32(kVK_ANSI_J),
                UInt32(cmdKey | optionKey),
                joinID,
                GetApplicationEventTarget(),
                0,
                &joinHotKeyRef
            )
        }
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return noErr }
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
                Task { @MainActor in
                    if hotKeyID.id == 1 {
                        HotkeyManager.sharedInstance?.onTogglePopover?()
                    } else if hotKeyID.id == 2 {
                        HotkeyManager.sharedInstance?.onJoinMeeting?()
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
    }
}
