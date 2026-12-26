import AppKit

/// Follow real window moves, including drags during Finder's modal event loop.
/// Mouse events and a short-lived timer also cover missing notifications.
final class WindowFollower {
    private var monitor: Any?
    private var timer: Timer?
    private var pid: pid_t = 0
    private var number: Int32 = 0
    private var lastMouse: NSPoint?
    private var lastWindow: FinderFrame?
    private let isMouseDown: () -> Bool
    private let mouseLocation: () -> NSPoint
    private var lastChange: TimeInterval = 0
    private var releasedAt: TimeInterval?
    var onBegin: ((NSPoint) -> Void)?
    var onFrame: ((FinderFrame) -> Void)?
    var onRelease: (() -> Void)?
    var onEnd: (() -> Void)?
    var isTracking: Bool { timer != nil }
    var isDragging: Bool { isTracking && releasedAt == nil }

    init(isMouseDown: @escaping () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 },
         mouseLocation: @escaping () -> NSPoint = { NSEvent.mouseLocation }) {
        self.isMouseDown = isMouseDown
        self.mouseLocation = mouseLocation
    }

    func attach(pid: pid_t, number: Int32) {
        if self.pid != pid || self.number != number {
            detach()
            self.pid = pid
            self.number = number
            WindowMotion.observe(self, number: number) { [weak self] in
                self?.readFrame()
            }
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
                [weak self] event in
                guard let self else { return }
                if event.type == .leftMouseUp || self.isTracking { self.sample() }
                else { self.start() }
            }
        }
        // Also catches a drag that activated Finder or started before attach().
        if isMouseDown() { start() }
    }

    private func start() {
        guard timer == nil, number > 0 else { return }
        let clock = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            self?.sample()
        }
        RunLoop.main.add(clock, forMode: .common)
        timer = clock
        onBegin?(mouseLocation())
        sample()
    }

    private func readFrame() {
        guard let current = FinderFrame.front(pid: pid, only: number), current.number == number,
              current != lastWindow else { return }
        lastChange = ProcessInfo.processInfo.systemUptime
        lastWindow = current
        onFrame?(current)
    }

    private func sample() {
        guard timer != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let mouse = mouseLocation()
        let down = isMouseDown()
        let justReleased = !down && releasedAt == nil
        if down { releasedAt = nil }
        else if justReleased { releasedAt = now }
        if mouse != lastMouse {
            lastChange = now
            lastMouse = mouse
        }
        // Keep a few frames after release for macOS window snapping.
        if !down || now - lastChange < 0.075 { readFrame() }
        if justReleased { onRelease?() }
        if !down, let releasedAt, now - releasedAt >= 0.09 {
            stop()
            onEnd?()
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        lastMouse = nil
        lastWindow = nil
        releasedAt = nil
    }

    func detach() {
        WindowMotion.remove(self)
        stop()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pid = 0
        number = 0
    }

    deinit { detach() }
}
