import AppKit
import CoreGraphics
import Carbon.HIToolbox

/// A head-insert HID tap is the only place early enough to swallow Cmd+Tab
/// before macOS's own application switcher sees it. The tap is active only
/// while the feature is enabled and Accessibility is granted; when it is
/// removed the system switcher works exactly as before. Events that are not
/// part of the switcher pass through untouched.
final class SwitcherTap {
    enum Event {
        case tab(reverse: Bool)
        case tabUp
        case step(Int)
        case escape
        case commandReleased
        case invalidated
    }

    private let lock = NSLock()
    private var sessionActive = false
    private var chordPending = false
    private var stopping = false
    private var swallowed = Set<Int64>()
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var runLoop: CFRunLoop?
    private var thread: Thread?
    var onEvent: ((Event) -> Void)?

    func beginSession() {
        lock.lock()
        sessionActive = true
        chordPending = false
        lock.unlock()
    }

    func endSession() {
        lock.lock()
        sessionActive = false
        chordPending = false
        lock.unlock()
    }

    private func markChordPending() {
        lock.lock()
        chordPending = true
        lock.unlock()
    }

    private func needsCommandRelease() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessionActive || chordPending
    }

    private func isSessionActive() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessionActive
    }

    private func sessionOrPending() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessionActive || chordPending
    }

    private func isStopping() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopping
    }

    private func dispatch(_ event: Event) {
        DispatchQueue.main.async { [weak self] in
            self?.onEvent?(event)
        }
    }

    func start() -> Bool {
        let mask: CGEventMask = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
            (CGEventMask(1) << CGEventType.keyUp.rawValue) |
            (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: SwitcherTap.callback,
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
        thread.name = "Finer.switcher.tap"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        lock.lock()
        stopping = true
        lock.unlock()
        onEvent = nil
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
        let tap = Unmanaged<SwitcherTap>.fromOpaque(context).takeUnretainedValue()
        return tap.handle(type: type, event: event)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if isStopping() { return Unmanaged.passUnretained(event) }
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            dispatch(.invalidated)
            return Unmanaged.passUnretained(event)

        case .keyDown:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let command = flags.contains(.maskCommand)
            let option = flags.contains(.maskAlternate)
            let control = flags.contains(.maskControl)
            let shift = flags.contains(.maskShift)
            if key == Int64(kVK_Tab), command, !option, !control {
                swallowed.insert(key)
                markChordPending()
                // Auto-repeat keyDowns are swallowed but do not move the
                // selection: Switcher runs its own repeat timer so holding
                // Cmd+Tab cycles even though the chord never reaches an app.
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    dispatch(.tab(reverse: shift))
                }
                return nil
            }
            if key == Int64(kVK_Escape), sessionOrPending() {
                swallowed.insert(key)
                dispatch(.escape)
                return nil
            }
            if isSessionActive() {
                switch Int(key) {
                case kVK_LeftArrow, kVK_UpArrow:
                    swallowed.insert(key)
                    dispatch(.step(-1))
                    return nil
                case kVK_RightArrow, kVK_DownArrow:
                    swallowed.insert(key)
                    dispatch(.step(1))
                    return nil
                default:
                    break
                }
            }
            return Unmanaged.passUnretained(event)

        case .keyUp:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            if swallowed.remove(key) != nil {
                if key == Int64(kVK_Tab) { dispatch(.tabUp) }
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .flagsChanged:
            if !event.flags.contains(.maskCommand), needsCommandRelease() {
                dispatch(.commandReleased)
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}

final class Switcher {
    private struct Thumbnail {
        let image: NSImage
        let pid: pid_t
    }

    private let panel = SwitcherPanel()
    private let capture = SwitchCapture()
    private let inventoryQueue = DispatchQueue(label: "Finer.switcher.inventory", qos: .userInitiated)
    private let trackQueue = DispatchQueue(label: "Finer.switcher.track", qos: .userInitiated)
    private let activationQueue = DispatchQueue(label: "Finer.switcher.activate", qos: .userInitiated)

    // A preview is captured once at the largest tile size and reused at any
    // tile size, so a cached thumbnail is already ready when the panel opens.
    private static let previewBox = CGSize(width: SwitchLayout.maxTileWidth,
                                           height: SwitchLayout.maxTileWidth * SwitchLayout.previewRatio)
    private static let previewScale: CGFloat = 2

    private var enabled = false
    private var epoch = 0
    private var tap: SwitcherTap?
    private var heartbeatTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var mouseMonitor: Any?

    private var windows: [SwitchWindow] = []
    private var mru: [CGWindowID] = []
    private var ordered: [SwitchWindow] = []
    private var selected = 0
    private var arrangement: SwitchArrangement?
    private var thumbnails: [CGWindowID: Thumbnail] = [:]
    private var images: [CGWindowID: NSImage] = [:]
    private var requested = Set<CGWindowID>()
    private var attemptAt: [CGWindowID: TimeInterval] = [:]
    private var captureToken = 0
    private var active = false
    private var lastTracked: CGWindowID?
    private var repeatTimer: Timer?
    private var repeatReverse = false
    private var trackInFlight = false
    private var inventoryInFlight = false
    private var inventoryAgain = false
    private var lastInventoryAt: TimeInterval = 0

    // MARK: Lifecycle

    /// Called on the main thread when the feature is switched on or off, or
    /// while Finer is paused. Stopping removes the event tap, so Cmd+Tab goes
    /// straight back to macOS.
    func setEnabled(_ value: Bool) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.setEnabled(value) }
            return
        }
        guard value != enabled else { return }
        enabled = value
        if value { start() } else { stop() }
    }

    func shutdown() {
        setEnabled(false)
    }

    private func start() {
        epoch += 1
        captureToken = capture.begin()
        requested = []
        attemptAt = [:]
        thumbnails = [:]
        images = [:]
        heartbeat()
        observeWorkspace()
        let timer = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in self?.heartbeat() }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    private func stop() {
        epoch += 1
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        removeWorkspaceObservers()
        closeSession()
        stopTap()
        capture.cancel()
        windows = []
        mru = []
        ordered = []
        images = [:]
        thumbnails = [:]
        requested = []
        attemptAt = [:]
        lastTracked = nil
        trackInFlight = false
        inventoryInFlight = false
        inventoryAgain = false
        lastInventoryAt = 0
    }

    private func observeWorkspace() {
        removeWorkspaceObservers()
        let center = NSWorkspace.shared.notificationCenter
        let activation = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            self?.trackNow()
            self?.reloadInventory()
        }
        let launch = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                        object: nil, queue: .main) { [weak self] _ in
            self?.reloadInventory()
        }
        let terminate = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                           object: nil, queue: .main) { [weak self] _ in
            self?.reloadInventory()
        }
        observers = [activation, launch, terminate]
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
    }

    private func heartbeat() {
        guard enabled else { return }
        guard SystemWindows.accessibilityTrusted else {
            if tap != nil { stopTap() }
            if active { closeSession() }
            return
        }
        if tap == nil {
            startTap()
            if lastInventoryAt == 0 { reloadInventory() }
        }
        if active { return }
        let now = ProcessInfo.processInfo.systemUptime
        trackNow()
        if now - lastInventoryAt >= 2.0 { reloadInventory() }
        if SystemWindows.screenCaptureAllowed { prewarmThumbnails() }
    }

    private func startTap() {
        guard tap == nil else { return }
        let newTap = SwitcherTap()
        newTap.onEvent = { [weak self] event in self?.handle(event) }
        if newTap.start() { tap = newTap }
    }

    private func stopTap() {
        tap?.onEvent = nil
        tap?.stop()
        tap = nil
    }

    // MARK: Input events

    private func handle(_ event: SwitcherTap.Event) {
        guard enabled else { return }
        switch event {
        case .tab(let reverse):
            if active {
                step(reverse ? -1 : 1)
            } else {
                open(reverse: reverse)
            }
            armTabRepeat(reverse: reverse)
        case .tabUp:
            stopTabRepeat()
        case .step(let delta):
            step(delta)
        case .escape:
            cancel()
        case .commandReleased:
            stopTabRepeat()
            if active { commit(selected) } else { tap?.endSession() }
        case .invalidated:
            if active { closeSession() }
        }
    }

    // MARK: Session

    private func open(reverse: Bool) {
        guard SystemWindows.accessibilityTrusted, tap != nil else {
            tap?.endSession()
            return
        }
        if windows.isEmpty {
            windows = SystemWindows.enumerate()
            mru = SwitchOrder.merge(mru: mru, with: windows)
            lastInventoryAt = ProcessInfo.processInfo.systemUptime
        }
        let current = SystemWindows.frontWindowID()
        if let current { mru = SwitchOrder.touch(current, in: mru) }
        let list = SwitchOrder.ordered(windows, mru: mru)
        guard !list.isEmpty else {
            tap?.endSession()
            NSSound.beep()
            return
        }
        let hint = SystemWindows.screenCaptureAllowed ? nil : SwitchLayout.previewHint
        guard let screen = screenForSession(list, current: current),
              let layout = SwitchLayout.arrange(count: list.count,
                                                available: screen.visibleFrame.size,
                                                hint: hint) else {
            tap?.endSession()
            NSSound.beep()
            return
        }
        ordered = list
        arrangement = layout
        let currentIndex = current.flatMap { id in list.firstIndex { $0.id == id } }
        selected = SwitchSelection.initial(count: list.count, current: currentIndex, reverse: reverse)
        images = [:]
        if SystemWindows.screenCaptureAllowed {
            for window in list {
                if let thumb = thumbnails[window.id], thumb.pid == window.pid {
                    images[window.id] = thumb.image
                }
            }
        }
        active = true
        tap?.beginSession()
        panel.onChoose = { [weak self] index in self?.commit(index) }
        panel.show(items: ordered, selected: selected, arrangement: layout, images: images, screen: screen)
        installMouseMonitor()
        requestVisibleImages()
        reloadInventory()
    }

    private func armTabRepeat(reverse: Bool) {
        stopTabRepeat()
        guard active else { return }
        repeatReverse = reverse
        let delay = max(0.25, min(NSEvent.keyRepeatDelay, 0.65))
        let interval = max(0.035, min(NSEvent.keyRepeatInterval, 0.12))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, self.active else { return }
            self.step(self.repeatReverse ? -1 : 1)
        }
        timer.fireDate = Date().addingTimeInterval(delay)
        timer.tolerance = interval * 0.15
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func stopTabRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    private func step(_ delta: Int) {
        guard active, !ordered.isEmpty else { return }
        let pageSize = max(1, arrangement?.grid.pageSize ?? 1)
        let page = selected / pageSize
        selected = SwitchSelection.step(selected, by: delta, count: ordered.count)
        panel.select(selected)
        if selected / pageSize != page { requestVisibleImages() }
    }

    private func commit(_ index: Int) {
        guard active, ordered.indices.contains(index) else {
            if active { cancel() }
            return
        }
        let window = ordered[index]
        selected = index
        closeSession()
        mru = SwitchOrder.touch(window.id, in: mru)
        let epoch = self.epoch
        activationQueue.async { [weak self] in
            let ok = SystemWindows.activate(window)
            DispatchQueue.main.async {
                guard let self, self.enabled, self.epoch == epoch else { return }
                if !ok { NSSound.beep() }
                self.reloadInventory()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
                guard let self, self.enabled, self.epoch == epoch else { return }
                self.activationQueue.async {
                    SystemWindows.raiseIfStillFocused(window)
                    DispatchQueue.main.async {
                        guard self.enabled, self.epoch == epoch else { return }
                        self.trackNow()
                        self.reloadInventory()
                    }
                }
            }
        }
    }

    private func cancel() {
        guard active else { tap?.endSession(); return }
        closeSession()
    }

    private func closeSession() {
        stopTabRepeat()
        guard active || !ordered.isEmpty || panel.isVisible else {
            tap?.endSession()
            return
        }
        let page = visibleWindows()
        active = false
        tap?.endSession()
        removeMouseMonitor()
        panel.dismiss()
        ordered = []
        arrangement = nil
        images = [:]
        refreshThumbnails(page)
    }

    private func installMouseMonitor() {
        removeMouseMonitor()
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.cancel() }
        }
    }

    private func removeMouseMonitor() {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
    }

    // MARK: Thumbnails

    private func visibleWindows() -> [SwitchWindow] {
        guard let arrangement, !ordered.isEmpty else { return [] }
        let pageSize = max(1, arrangement.grid.pageSize)
        let start = (selected / pageSize) * pageSize
        let end = min(ordered.count, start + pageSize)
        guard start < end else { return [] }
        return Array(ordered[start..<end])
    }

    /// Only windows without a preview ask for a capture while the panel is
    /// open. Cached previews are shown as they are and are refreshed in the
    /// background after the session, so tiles never change under the cursor.
    private func requestVisibleImages() {
        guard active, SystemWindows.screenCaptureAllowed else { return }
        for window in visibleWindows() where images[window.id] == nil && !requested.contains(window.id) {
            requestThumbnail(window, force: false)
        }
    }

    /// Fill the previews of known windows in the background, most recently
    /// used first, so the next Cmd+Tab has a ready image for every tile.
    private func prewarmThumbnails() {
        guard enabled, !active, SystemWindows.screenCaptureAllowed else { return }
        let now = ProcessInfo.processInfo.systemUptime
        for window in SwitchOrder.ordered(windows, mru: mru) {
            if let thumb = thumbnails[window.id], thumb.pid == window.pid { continue }
            if requested.contains(window.id) { continue }
            if let last = attemptAt[window.id], now - last < 4.0 { continue }
            requestThumbnail(window, force: false)
        }
    }

    private func refreshThumbnails(_ windows: [SwitchWindow]) {
        guard enabled, SystemWindows.screenCaptureAllowed else { return }
        for window in windows where !requested.contains(window.id) {
            requestThumbnail(window, force: true)
        }
    }

    private func requestThumbnail(_ window: SwitchWindow, force: Bool) {
        guard enabled, SystemWindows.screenCaptureAllowed, !requested.contains(window.id) else { return }
        if !force, let thumb = thumbnails[window.id], thumb.pid == window.pid { return }
        requested.insert(window.id)
        attemptAt[window.id] = ProcessInfo.processInfo.systemUptime
        let token = captureToken
        let scale = Self.previewScale
        capture.request(window, box: Self.previewBox, scale: scale, token: token) { [weak self] image in
            DispatchQueue.main.async {
                guard let self, self.enabled, self.captureToken == token else { return }
                self.requested.remove(window.id)
                guard let image else { return }
                let known = self.windows.contains { $0.id == window.id && $0.pid == window.pid }
                    || self.ordered.contains { $0.id == window.id && $0.pid == window.pid }
                guard known else { return }
                let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
                let nsImage = NSImage(cgImage: image, size: size)
                self.thumbnails[window.id] = Thumbnail(image: nsImage, pid: window.pid)
                // A cached tile is intentionally left untouched for the whole
                // session; only a placeholder is filled when its capture lands.
                if self.active, self.images[window.id] == nil {
                    self.images[window.id] = nsImage
                    self.panel.setImage(nsImage, for: window.id)
                }
            }
        }
    }

    // MARK: Inventory and ordering

    private func reloadInventory() {
        guard enabled else { return }
        if inventoryInFlight {
            inventoryAgain = true
            return
        }
        inventoryInFlight = true
        let epoch = self.epoch
        inventoryQueue.async {
            let found = SystemWindows.enumerate()
            let alive = SystemWindows.livingWindowPIDs()
            DispatchQueue.main.async {
                guard self.epoch == epoch else { return }
                self.inventoryInFlight = false
                guard self.enabled else { return }
                let merged = SwitchWindowCache.merge(known: self.windows, fresh: found, alive: alive)
                self.windows = merged
                self.mru = SwitchOrder.merge(mru: self.mru, with: merged)
                let owners = Dictionary(merged.map { ($0.id, $0.pid) }, uniquingKeysWith: { first, _ in first })
                self.thumbnails = self.thumbnails.filter { owners[$0.key] == $0.value.pid }
                self.attemptAt = self.attemptAt.filter { owners[$0.key] != nil }
                self.lastInventoryAt = ProcessInfo.processInfo.systemUptime
                if !self.active { self.prewarmThumbnails() }
                if self.inventoryAgain {
                    self.inventoryAgain = false
                    self.reloadInventory()
                }
            }
        }
    }

    private func trackNow() {
        guard enabled, !trackInFlight else { return }
        trackInFlight = true
        let epoch = self.epoch
        trackQueue.async {
            let id = SystemWindows.frontWindowID()
            DispatchQueue.main.async {
                guard self.epoch == epoch else { return }
                self.trackInFlight = false
                guard self.enabled else { return }
                if let id, id != self.lastTracked {
                    self.lastTracked = id
                    self.mru = SwitchOrder.touch(id, in: self.mru)
                    if let window = self.windows.first(where: { $0.id == id }) {
                        self.requestThumbnail(window, force: true)
                    }
                }
            }
        }
    }

    private func screenForSession(_ list: [SwitchWindow], current: CGWindowID?) -> NSScreen? {
        guard let primary = NSScreen.screens.first else { return nil }
        let height = primary.frame.height
        if let current, let window = list.first(where: { $0.id == current }),
           window.frame.width > 0, window.frame.height > 0 {
            let rect = CGRect(x: window.frame.minX, y: height - window.frame.maxY,
                              width: window.frame.width, height: window.frame.height)
            let best = NSScreen.screens.max { first, second in
                first.frame.intersection(rect).switchArea < second.frame.intersection(rect).switchArea
            }
            if let best, best.frame.intersects(rect) { return best }
        }
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? primary
    }
}

private extension CGRect {
    var switchArea: CGFloat {
        isNull ? 0 : width * height
    }
}
