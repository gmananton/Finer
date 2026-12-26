import AppKit
import ApplicationServices
import CoreGraphics

/// Accessibility and WindowServer access for the window switcher. All
/// functions are safe to call from a background queue; AX calls carry short
/// timeouts so one busy application cannot hold up the inventory for long.
enum SystemWindows {
    private typealias AXWindowIDFunction = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias SetFrontFunction = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventFunction = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias GetPSNFunction = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    private static let axWindowIDFunction: AXWindowIDFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: AXWindowIDFunction.self)
    }()
    private static let setFrontFunction: SetFrontFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_SLPSSetFrontProcessWithOptions") else { return nil }
        return unsafeBitCast(symbol, to: SetFrontFunction.self)
    }()
    private static let postEventFunction: PostEventFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLPSPostEventRecordTo") else { return nil }
        return unsafeBitCast(symbol, to: PostEventFunction.self)
    }()
    private static let getPSNFunction: GetPSNFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetProcessForPID") else { return nil }
        return unsafeBitCast(symbol, to: GetPSNFunction.self)
    }()

    static var accessibilityTrusted: Bool { AXIsProcessTrusted() }
    static var screenCaptureAllowed: Bool { CGPreflightScreenCaptureAccess() }

    @discardableResult
    static func requestScreenCapture() -> Bool { CGRequestScreenCaptureAccess() }

    // MARK: Accessibility helpers

    private static func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name, &value)
        return error == .success ? value : nil
    }

    private static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let function = axWindowIDFunction else { return nil }
        var id: CGWindowID = 0
        guard function(element, &id) == .success, id > 0 else { return nil }
        return id
    }

    private struct WindowAttributes {
        let role: String?
        let title: String?
        let minimized: Bool
        let origin: CGPoint
        let size: CGSize
    }

    private static let windowAttributeNames = [kAXRoleAttribute, kAXTitleAttribute, kAXMinimizedAttribute,
                                               kAXPositionAttribute, kAXSizeAttribute]

    /// One Accessibility round trip per window instead of five.
    private static func windowAttributes(_ element: AXUIElement) -> WindowAttributes? {
        var raw: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(element, windowAttributeNames as CFArray, [], &raw)
        guard error == .success, let values = raw as? [AnyObject], values.count >= 5 else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        if CFGetTypeID(values[3]) == AXValueGetTypeID() {
            AXValueGetValue(values[3] as! AXValue, .cgPoint, &origin)
        }
        if CFGetTypeID(values[4]) == AXValueGetTypeID() {
            AXValueGetValue(values[4] as! AXValue, .cgSize, &size)
        }
        return WindowAttributes(role: values[0] as? String, title: values[1] as? String,
                                minimized: (values[2] as? Bool) ?? false, origin: origin, size: size)
    }

    /// The window a user is looking at in the front application. Used for the
    /// most-recently-used order and for the first selected neighbour.
    static func frontWindowID() -> CGWindowID? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.12)
        if let value = attribute(app, kAXFocusedWindowAttribute as CFString),
           let id = windowID(of: value as! AXUIElement) {
            return id
        }
        if let value = attribute(app, kAXMainWindowAttribute as CFString),
           let id = windowID(of: value as! AXUIElement) {
            return id
        }
        return nil
    }

    static func focusedWindowID(pid: pid_t) -> CGWindowID? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        if let value = attribute(app, kAXFocusedWindowAttribute as CFString),
           let id = windowID(of: value as! AXUIElement) {
            return id
        }
        return nil
    }

    // MARK: Inventory

    /// Every ordinary window of every running regular application: all Spaces,
    /// hidden and minimised windows included. The order is the window server's
    /// current front-to-back app order, with each app's own window order below
    /// it. That is only a seed for the live MRU order kept by Switcher.
    static func enumerate() -> [SwitchWindow] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != ownPID
        }
        var appByPID: [pid_t: NSRunningApplication] = [:]
        for app in apps { appByPID[app.processIdentifier] = app }

        let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                  kCGNullWindowID) as? [[String: Any]] ?? []
        var appOrder: [pid_t] = []
        var seenPIDs = Set<pid_t>()
        for info in onScreen {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32,
                  appByPID[pid] != nil, seenPIDs.insert(pid).inserted else { continue }
            appOrder.append(pid)
        }
        if let frontPID, appByPID[frontPID] != nil, seenPIDs.insert(frontPID).inserted {
            appOrder.insert(frontPID, at: 0)
        }
        let remaining = apps.filter { !seenPIDs.contains($0.processIdentifier) }.sorted {
            ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending
        }
        let orderedApps = appOrder.compactMap { appByPID[$0] } + remaining
        guard !orderedApps.isEmpty else { return [] }

        // A normal app window lives on layer 0. If the window server knows a
        // window, require that layer; windows it does not report are still
        // accepted because Accessibility can list them before the window server does.
        let allCG = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                               kCGNullWindowID) as? [[String: Any]] ?? []
        var layers: [CGWindowID: Int] = [:]
        for info in allCG {
            if let number = info[kCGWindowNumber as String] as? Int,
               let layer = info[kCGWindowLayer as String] as? Int {
                layers[CGWindowID(number)] = layer
            }
        }

        // Ask applications in parallel. Each gets its own AX timeout, so one
        // unresponsive program cannot multiply the delay across all of them.
        var perApp: [pid_t: [SwitchWindow]] = [:]
        let lock = NSLock()
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "Finer.switcher.enumerate", qos: .userInitiated, attributes: .concurrent)
        let gate = DispatchSemaphore(value: 6)
        for app in orderedApps {
            group.enter()
            queue.async {
                gate.wait()
                let found = windows(of: app, layers: layers)
                gate.signal()
                lock.lock()
                perApp[app.processIdentifier] = found
                lock.unlock()
                group.leave()
            }
        }
        group.wait()

        var result: [SwitchWindow] = []
        var usedIDs = Set<CGWindowID>()
        for app in orderedApps {
            for window in perApp[app.processIdentifier] ?? [] where usedIDs.insert(window.id).inserted {
                result.append(window)
            }
        }
        return result
    }

    private static func windows(of app: NSRunningApplication, layers: [CGWindowID: Int]) -> [SwitchWindow] {
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.16)
        guard let raw = attribute(appElement, kAXWindowsAttribute as CFString) as? [AXUIElement] else { return [] }
        let appName = SwitchText.singleLine(app.localizedName ?? app.bundleIdentifier ?? L10n.t(.applicationFallback),
                                            fallback: L10n.t(.applicationFallback))
        var result: [SwitchWindow] = []
        for element in raw {
            guard let id = windowID(of: element), let info = windowAttributes(element),
                  info.role == kAXWindowRole else { continue }
            if let layer = layers[id], layer != 0 { continue }
            if !info.minimized && (info.size.width < 80 || info.size.height < 40) { continue }
            result.append(SwitchWindow(id: id, pid: pid, appName: appName,
                                       title: SwitchText.singleLine(info.title ?? ""),
                                       minimized: info.minimized,
                                       frame: CGRect(origin: info.origin, size: info.size),
                                       bundleID: app.bundleIdentifier))
        }
        return result
    }

    /// Layer-0 windows that still exist anywhere in the window server: all
    /// Spaces, minimised and hidden. Used as the authority for keeping a
    /// cached window while Accessibility temporarily stops reporting it.
    static func livingWindowPIDs() -> [CGWindowID: pid_t] {
        let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
        var result: [CGWindowID: pid_t] = [:]
        for info in all {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32 else { continue }
            result[CGWindowID(number)] = pid
        }
        return result
    }

    // MARK: Activation

    /// Front one exact window, including a window of the already active app,
    /// a minimised window and a window on another Space. The public activation
    /// APIs (macOS 14+) can only ask an app to come forward and may pick a
    /// different window, so the WindowServer call names the target window and
    /// the synthetic record makes it the key window without clicking content.
    @discardableResult
    static func activate(_ window: SwitchWindow) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: window.pid), !app.isTerminated else { return false }
        if app.isHidden { _ = app.unhide() }

        // WindowServer's front-process call moves focus within the current
        // Space. A window on another Space (including a full-screen window's
        // Space) is invisible to Accessibility until its app is activated, so
        // first let LaunchServices bring that app's Space forward.
        if !window.minimized, !isOnScreen(window.id) {
            bringAppSpaceForward(app, window: window)
        }

        let appElement = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(appElement, 0.3)
        var target: AXUIElement?
        if let raw = attribute(appElement, kAXWindowsAttribute as CFString) as? [AXUIElement] {
            target = raw.first { windowID(of: $0) == window.id }
        }
        if window.minimized, let target {
            AXUIElementSetAttributeValue(target, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }

        var psn = ProcessSerialNumber()
        let hasTarget = getPSNFunction?(window.pid, &psn) == noErr
        if hasTarget, let setFront = setFrontFunction {
            _ = setFront(&psn, window.id, 0x200)  // userGenerated, with the target window
            sendRaiseRecord(&psn, window: window.id)
            sendMakeKeyRecords(&psn, window: window.id)
            if let target { _ = AXUIElementPerformAction(target, kAXRaiseAction as CFString) }
            return true
        }
        // Older systems without the private calls: public activation as a fallback.
        return app.activate(options: [.activateAllWindows])
    }

    private static func isOnScreen(_ id: CGWindowID) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowNumber as String] as? Int) == Int(id) }
    }

    private static func bringAppSpaceForward(_ app: NSRunningApplication, window: SwitchWindow) {
        if let url = app.bundleURL {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.addsToRecentItems = false
            let semaphore = DispatchSemaphore(value: 0)
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in
                semaphore.signal()
            }
            _ = semaphore.wait(timeout: .now() + 1.5)
        } else {
            _ = app.activate(options: [.activateAllWindows])
        }
        // Give the Space transition and the app's unhide a moment to expose
        // the target window to Accessibility and WindowServer.
        let deadline = Date().addingTimeInterval(0.9)
        while Date() < deadline {
            if isOnScreen(window.id) { break }
            usleep(25_000)
        }
        usleep(80_000)
    }

    /// If the app came forward but its key window is still a sibling, raise the
    /// requested window once more. Never takes focus from another application.
    static func raiseIfStillFocused(_ window: SwitchWindow) {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid else { return }
        guard focusedWindowID(pid: window.pid) != window.id else { return }
        let appElement = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(appElement, 0.2)
        guard let raw = attribute(appElement, kAXWindowsAttribute as CFString) as? [AXUIElement],
              let target = raw.first(where: { windowID(of: $0) == window.id }) else { return }
        _ = AXUIElementPerformAction(target, kAXRaiseAction as CFString)
    }

    private static func sendRaiseRecord(_ psn: inout ProcessSerialNumber, window: CGWindowID) {
        guard let postEvent = postEventFunction else { return }
        var bytes = eventRecord(type: 0x0D, flags: 0x80, window: window)
        bytes[0x20] = 0x02
        _ = bytes.withUnsafeMutableBufferPointer { postEvent(&psn, $0.baseAddress!) }
    }

    private static func sendMakeKeyRecords(_ psn: inout ProcessSerialNumber, window: CGWindowID) {
        guard let postEvent = postEventFunction else { return }
        let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
        for type: UInt8 in [0x01, 0x02] {
            var bytes = eventRecord(type: type, flags: 0x10, window: window)
            var point = CGPoint(x: 300_000, y: 300_000)  // outside the window and its resize edges
            withUnsafeBytes(of: &point) { raw in
                bytes.replaceSubrange(0x10..<0x20, with: raw)
                bytes.replaceSubrange(0x20..<0x30, with: raw)
            }
            bytes[0xC4] = pressed ? 1 : 0
            _ = bytes.withUnsafeMutableBufferPointer { postEvent(&psn, $0.baseAddress!) }
        }
    }

    private static func eventRecord(type: UInt8, flags: UInt8, window: CGWindowID) -> [UInt8] {
        // The declared record is 0xf8 bytes, but WindowServer may read the full
        // allocation. The trailing zeros keep that read in bounds.
        var bytes = [UInt8](repeating: 0, count: 0x100)
        bytes[0x04] = 0xF8
        bytes[0x08] = type
        bytes[0x3A] = flags
        withUnsafeBytes(of: window.littleEndian) { raw in
            bytes.replaceSubrange(0x3C..<0x40, with: raw)
        }
        return bytes
    }

    // MARK: Capturing window images

    private typealias CreateImageFunction = @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
    private static let createImageFunction: CreateImageFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: CreateImageFunction.self)
    }()

    /// Older systems only. Returns the full-resolution window image, or nil
    /// without the Screen Recording permission. The caller downscales it.
    static func captureWindow(_ id: CGWindowID) -> CGImage? {
        guard screenCaptureAllowed, let function = createImageFunction else { return nil }
        return function(.null, .optionIncludingWindow, id, [.boundsIgnoreFraming, .bestResolution])?.takeRetainedValue()
    }
}
