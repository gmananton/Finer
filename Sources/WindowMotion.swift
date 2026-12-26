import AppKit
import QuartzCore

/// Optional WindowServer support for synchronizing Finer's panels with another
/// process. Registration and all AppKit work stay on the main thread.
enum WindowMotion {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias Move = @convention(c) (Int32, CGWindowID, UnsafePointer<CGPoint>) -> CGError
    private typealias Bounds = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<CGRect>) -> CGError
    private typealias Notify = @convention(c) (UInt32, UnsafeRawPointer?, UInt32, UnsafeMutableRawPointer?) -> Void
    private typealias Register = @convention(c) (Notify, UInt32, UnsafeMutableRawPointer?) -> CGError
    private typealias Request = @convention(c) (Int32, UnsafePointer<CGWindowID>?, Int32) -> CGError

    private static let connection: Int32? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSMainConnectionID") else { return nil }
        return unsafeBitCast(symbol, to: MainConnection.self)()
    }()
    private static let move: Move? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSMoveWindowWithGroup") else { return nil }
        return unsafeBitCast(symbol, to: Move.self)
    }()
    private static let translate: Move? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSMoveWindow") else { return nil }
        return unsafeBitCast(symbol, to: Move.self)
    }()
    private static let bounds: Bounds? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSGetWindowBounds") else { return nil }
        return unsafeBitCast(symbol, to: Bounds.self)
    }()

    /// During translation, exactly one writer moves the existing panel. Do not
    /// enqueue AppKit frame changes that can be presented after a newer move.
    final class Drag {
        private static weak var current: Drag?

        static func notify(_ id: CGWindowID) {
            guard Thread.isMainThread, let drag = current, drag.host == id else { return }
            drag.queue.async { drag.sample() }
        }

        private let queue = DispatchQueue(label: "Finer.path.drag", qos: .userInteractive)
        private let timer: DispatchSourceTimer
        private let host: CGWindowID
        private let panel: CGWindowID
        private let size: CGSize
        private let offset: CGPoint
        // Accessed only on queue. No NSWindow or NSScreen access from here.
        private var last: CGPoint?
        private var lastMove = 0.0
        private var running = false
        private var failed = false

        init?(number: Int32, window: CGRect, panel: NSPanel, target: CGRect) {
            guard number > 0, panel.windowNumber > 0, panel.isVisible,
                  connection != nil, bounds != nil, translate != nil else { return nil }
            host = CGWindowID(number)
            self.panel = CGWindowID(panel.windowNumber)
            size = window.size
            // Both inputs are AppKit rectangles. The server uses top-left coordinates.
            offset = CGPoint(x: target.minX - window.minX, y: window.maxY - target.maxY)
            timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            timer.setEventHandler { [weak self] in self?.sample() }
            timer.resume()
            Self.current = self
        }

        func follow(number: Int32, window: CGRect, panel: NSPanel, target: CGRect) -> Bool {
            guard number == host, panel.windowNumber == self.panel, window.size == size,
                  target.minX - window.minX == offset.x, window.maxY - target.maxY == offset.y
            else { return false }
            return queue.sync {
                guard !failed else { return false }
                if !running {
                    // A short burst follows actual motion. Holding the button
                    // still, selecting files and idle Finder cost no fast polls.
                    running = true
                    lastMove = ProcessInfo.processInfo.systemUptime
                    timer.schedule(deadline: .now() + .microseconds(500), repeating: .microseconds(500),
                                   leeway: .microseconds(30))
                }
                // A notification can beat the next timer tick. Read live bounds
                // here too, since the incoming AppKit frame can already be stale.
                sample()
                return !failed
            }
        }

        private func sample() {
            guard running, let connection, let bounds, let translate else { return }
            var frame = CGRect.zero
            guard bounds(connection, host, &frame) == .success, frame.size == size else {
                pause(failed: true)
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            if frame.origin == last {
                if now - lastMove > 0.045 { pause(failed: false) }
                return
            }
            var point = CGPoint(x: frame.minX + offset.x, y: frame.minY + offset.y)
            guard translate(connection, panel, &point) == .success else {
                pause(failed: true)
                return
            }
            last = frame.origin
            lastMove = now
        }

        private func pause(failed: Bool) {
            self.failed = failed
            running = false
            timer.schedule(deadline: .distantFuture)
        }

        func stop() {
            if Self.current === self { Self.current = nil }
            // Drain the last move before AppKit takes over, including on resize,
            // focus loss, and a switch to a different Finder window.
            queue.sync {
                running = false
                timer.cancel()
            }
        }
    }

    // Notifications use one window list per connection. The path/size panels
    // and the conflict dialog can have separate followers during a transition.
    private static var observers: [ObjectIdentifier: (id: CGWindowID, update: () -> Void)] = [:]
    private static let request: Request? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)
        guard let registration = dlsym(handle, "SLSRegisterNotifyProc"),
              let subscription = dlsym(handle, "SLSRequestNotificationsForWindows") else { return nil }
        let register = unsafeBitCast(registration, to: Register.self)
        let notify: Notify = { _, data, size, _ in
            guard let data, size >= MemoryLayout<CGWindowID>.size else { return }
            let id = data.loadUnaligned(as: CGWindowID.self)
            Drag.notify(id)
            // Leave the system callback before querying Quartz or moving AppKit
            // windows. Never enqueue old coordinates across a focus change.
            DispatchQueue.main.async {
                for observer in observers.values where observer.id == id { observer.update() }
            }
        }
        let moved: UInt32 = 806
        let resized: UInt32 = 807
        guard register(notify, moved, nil) == .success else { return nil }
        _ = register(notify, resized, nil)
        return unsafeBitCast(subscription, to: Request.self)
    }()

    static func observe(_ owner: AnyObject, number: Int32, update: @escaping () -> Void) {
        guard number > 0, connection != nil, request != nil else { return }
        observers[ObjectIdentifier(owner)] = (CGWindowID(number), update)
        subscribe()
    }

    static func remove(_ owner: AnyObject) {
        if observers.removeValue(forKey: ObjectIdentifier(owner)) != nil { subscribe() }
    }

    private static func subscribe() {
        guard let connection, let request else { return }
        let windows = Array(Set(observers.values.map(\.id)))
        windows.withUnsafeBufferPointer { ids in
            _ = request(connection, ids.baseAddress, Int32(ids.count))
        }
    }

    /// Keep AppKit's frame, hit testing and child windows in sync. Even after
    /// flushing, AppKit can defer presentation until the next display cycle.
    /// Submit the same translation directly for our own visible panel only.
    static func movePanel(_ panel: NSPanel, to origin: CGPoint, force: Bool = false) {
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        else if !force { return }
        guard panel.isVisible else { return }
        CATransaction.flush()
        guard let connection, let move = move ?? translate, panel.windowNumber > 0,
              let primary = NSScreen.screens.first else { return }
        var point = Layout.cocoaFrame(panel.frame, primaryHeight: primary.frame.height).origin
        _ = move(connection, CGWindowID(panel.windowNumber), &point)
    }
}
