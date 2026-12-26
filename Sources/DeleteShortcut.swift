import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Change the original event delivered to Finder. Finder resolves the selection,
/// enforces permissions and owns the confirmation for Delete Immediately.
enum FinderDelete: Equatable {
    case trash, immediately

    static func command(key: Int64, flags: CGEventFlags) -> Self? {
        guard key == kVK_Delete || key == kVK_ForwardDelete,
              flags.intersection([.maskControl, .maskAlternate, .maskCommand]).isEmpty,
              !flags.contains(.maskSecondaryFn) || key == kVK_ForwardDelete else { return nil }
        return flags.contains(.maskShift) ? .immediately : .trash
    }

    func apply(to event: CGEvent) {
        // Never add Command to the physical flags. Shift-Command-Delete is
        // Empty Trash, and Option-Shift-Command-Delete skips its confirmation.
        event.flags = self == .trash ? [.maskCommand] : [.maskCommand, .maskAlternate]
        event.setIntegerValueField(.keyboardEventKeycode, value: Int64(kVK_Delete))
    }
}

enum FinderSelectionFocus {
    private static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func element(_ parent: AXUIElement, _ key: String) -> AXUIElement? {
        guard let raw = value(parent, key), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    static func accepts(role: String, identifier: String?, subrole: String?, inColumns: Bool) -> Bool {
        switch role {
        case kAXOutlineRole: return identifier == "ListView"
        case kAXListRole: return identifier == "IconView" || identifier == "GalleryView" || inColumns
        case kAXGroupRole, kAXScrollAreaRole: return subrole == "AXDesktop"
        default: return false
        }
    }

    static func hasSelection(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.06)
        guard value(app, kAXFrontmostAttribute) as? Bool == true,
              let focus = element(app, kAXFocusedUIElementAttribute),
              let role = value(focus, kAXRoleAttribute) as? String else { return false }
        let id = value(focus, kAXIdentifierAttribute) as? String
        let subrole = value(focus, kAXSubroleAttribute) as? String
        var columns = false
        if role == kAXListRole && id == nil {
            var next = focus
            for _ in 0..<4 {
                guard let parent = element(next, kAXParentAttribute) else { break }
                next = parent
                if value(parent, kAXIdentifierAttribute) as? String == "ColumnView" {
                    columns = true
                    break
                }
            }
        }
        guard accepts(role: role, identifier: id, subrole: subrole, inColumns: columns) else { return false }
        let key = role == kAXOutlineRole ? kAXSelectedRowsAttribute : kAXSelectedChildrenAttribute
        var count = 0
        return AXUIElementGetAttributeValueCount(focus, key as CFString, &count) == .success && count > 0
    }
}

/// Finder-only event tap on the main run loop. No event is posted globally.
final class DeleteShortcut {
    private var port: CFMachPort?
    private var pid: pid_t = 0
    private var pressed: [Int64: FinderDelete] = [:]
    var canHandle: () -> Bool = { false }

    func attach(to pid: pid_t) {
        if self.pid == pid, let port, CFMachPortIsValid(port) { return }
        stop()
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreateForPid(pid: pid, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<DeleteShortcut>.fromOpaque(context).takeUnretainedValue()
                return tap.receive(type, event) ? Unmanaged.passUnretained(event) : nil
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.port = port
        self.pid = pid
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    func stop() {
        if let port { CFMachPortInvalidate(port) }
        port = nil
        pressed.removeAll()
        pid = 0
    }

    deinit { stop() }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            pressed.removeAll()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return true
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        guard key == kVK_Delete || key == kVK_ForwardDelete else { return true }
        if type == .keyUp {
            pressed.removeValue(forKey: key)?.apply(to: event)
            return true
        }
        guard type == .keyDown else { return true }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return pressed[key] == nil }
        pressed[key] = nil
        guard let command = FinderDelete.command(key: key, flags: event.flags), canHandle(),
              FinderSelectionFocus.hasSelection(pid: pid) else { return true }
        pressed[key] = command
        command.apply(to: event)
        return true
    }
}
