import CoreGraphics
import Foundation
import Carbon.HIToolbox

/// A session-level key tap that swallows a plain Escape while Finer's conflict
/// overlay is attached to Finder's copy/move prompt. Finder has no Escape
/// equivalent for that prompt, so the key is turned into a press of the
/// native Stop button by the conflict controller.
///
/// The switcher's HID tap, when enabled, sits ahead of this tap. It consumes
/// Escape during a switcher session, so the two shortcuts keep their natural
/// priority without sharing state.
final class ConflictEscapeTap {
    private let lock = NSLock()
    private let onEscape: () -> Void
    private var stopping = false
    private var consumedDown = false
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var runLoop: CFRunLoop?
    private var thread: Thread?

    init(onEscape: @escaping () -> Void) {
        self.onEscape = onEscape
    }

    func start() -> Bool {
        lock.lock()
        stopping = false
        consumedDown = false
        lock.unlock()
        let mask: CGEventMask = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
            (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: ConflictEscapeTap.callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            return false
        }
        self.port = port
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self else { ready.signal(); return }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            self.source = source
            self.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Finer.conflict.escape"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        lock.lock()
        stopping = true
        consumedDown = false
        lock.unlock()
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
        port = nil
        source = nil
        runLoop = nil
    }

    deinit {
        stop()
    }

    private static let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let tap = Unmanaged<ConflictEscapeTap>.fromOpaque(context).takeUnretainedValue()
        return tap.handle(type: type, event: event)
    }

    private func isStopping() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopping
    }

    private func consumed() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return consumedDown
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if !isStopping(), let port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)

        case .keyDown:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            guard key == Int64(kVK_Escape) else { return Unmanaged.passUnretained(event) }
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                // Swallow repeats only for a press this tap already took.
                return consumed() ? nil : Unmanaged.passUnretained(event)
            }
            let flags = event.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
            // Cmd+Esc is Force Quit, and other modified Esc keystrokes belong
            // to the system or the application. Only plain Escape is ours.
            guard flags.isEmpty else { return Unmanaged.passUnretained(event) }
            lock.lock()
            consumedDown = true
            lock.unlock()
            DispatchQueue.main.async { [weak self] in self?.onEscape() }
            return nil

        case .keyUp:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            guard key == Int64(kVK_Escape) else { return Unmanaged.passUnretained(event) }
            lock.lock()
            let swallow = consumedDown
            consumedDown = false
            lock.unlock()
            return swallow ? nil : Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}
