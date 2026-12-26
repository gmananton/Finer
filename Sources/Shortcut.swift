import Carbon
import AppKit

/// Register only while Finder has a usable window. No event tap or input
/// monitoring permission is needed.
final class Shortcut {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onPress: (() -> Void)?

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            Unmanaged<Shortcut>.fromOpaque(context).takeUnretainedValue().onPress?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    var enabled: Bool { reference != nil }

    func setEnabled(_ flag: Bool) {
        if flag && !enabled && handler != nil {
            let id = EventHotKeyID(signature: 0x504C696E, id: 1)
            RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(optionKey), id,
                                GetApplicationEventTarget(), 0, &reference)
        } else if !flag, let reference {
            UnregisterEventHotKey(reference)
            self.reference = nil
        }
    }

    deinit {
        setEnabled(false)
        if let handler { RemoveEventHandler(handler) }
    }
}
