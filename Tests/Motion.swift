import AppKit
import QuartzCore
import ApplicationServices

/// Move a real test window through WindowServer, with an independent timer
/// driving the same follower as production. No input is sent to other apps.
@main
struct MotionTest {
    @MainActor static func main() {
        L10n.current = .ru
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            let origin = CGRect(x: 120, y: 120, width: 520, height: 140)
            let test = NSWindow(contentRect: origin, styleMask: [.borderless], backing: .buffered, defer: false)
            test.isReleasedWhenClosed = false
            test.animationBehavior = .none
            test.ignoresMouseEvents = true
            test.alphaValue = 0.05
            test.orderFrontRegardless()
            let strip = PathPanel(pasteboard: NSPasteboard.withUniqueName())
            let counter = SizeOverlay()
            let window = SizeWindow(id: 1, bounds: origin, sidebar: 0, statusVisible: true)
            counter.present(window, text: "123 Б", compact: "123 Б")
            strip.display(path: "/Users/demo")
            strip.alphaValue = 0.05
            strip.ignoresMouseEvents = true
            strip.orderFrontRegardless()
            var down = true
            // The test changes the host frame without moving the user's mouse.
            // Drive both components of the simulated drag. Otherwise the real
            // pointer can appear idle for 75 ms and disable fallback polling.
            var pointer = origin.origin
            let follower = WindowFollower(isMouseDown: { down }, mouseLocation: { pointer })
            let choices = ConflictController(follower: WindowFollower(isMouseDown: { down },
                                                                      mouseLocation: { pointer }))
            let h = NSScreen.screens.first!.frame.height
            let bounds = Layout.cocoaFrame(test.frame, primaryHeight: h)
            let row = ConflictRow(current: .keep, index: 0,
                                  frame: CGRect(x: bounds.minX + 8, y: bounds.maxY - 33, width: 197, height: 22),
                                  gap: 6, extraOnly: false,
                                  labels: ConflictLabels(keep: "Оставить оба", skip: "Пропустить"))
            let own = AXUIElementCreateApplication(getpid())
            let dialog = ConflictDialog(pid: getpid(), root: own, button: own, row: row,
                                         message: ["Test"], dialogBounds: bounds, originalWidth: 95.5, stopButton: nil)
            // Publish the window before querying its WindowServer number.
            CATransaction.flush()
            choices.present(dialog)
            let pair = NSApp.windows.compactMap { $0 as? ConflictPanel }.first(where: { $0.isVisible })!
            pair.ignoresMouseEvents = true
            pair.alphaValue = 0.05
            let initial = pair.frame
            var positions = Set<CGFloat>()
            var started: [Int: TimeInterval] = [:]
            var latency = [Double]()
            var count = 0
            var resized = false
            var reversed = false
            var detached = false
            var released = false
            var aligned = 0
            var observed = 0
            var lastX = origin.minX
            let now = { ProcessInfo.processInfo.systemUptime }
            func visibleFrame() -> CGRect? {
                let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(strip.windowNumber))
                    as? [[String: Any]]
                guard let info = list?.first, info[kCGWindowIsOnscreen as String] as? Bool == true,
                      (info[kCGWindowAlpha as String] as? Double ?? 0) > 0,
                      let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                      let actual = CGRect(dictionaryRepresentation: bounds) else { return nil }
                return Layout.cocoaFrame(actual, primaryHeight: h)
            }
            follower.onFrame = { [weak follower] frame in
                guard !detached else { print("FAIL • update after detach"); exit(1) }
                guard let target = Layout.inline(window: frame.rect, chrome: .standard, modern: true) else { exit(2) }
                let host = follower?.isDragging == true ? (frame.number, frame.rect) : nil
                strip.place(target, inline: true, dragging: host)
                if frame.rect.width != origin.width { resized = true }
                if frame.rect.minX < lastX { reversed = true }
                lastX = frame.rect.minX
                guard counter.reposition(SizeWindow(id: 1, bounds: frame.rect, sidebar: 0, statusVisible: true))
                    else { print("FAIL • missing status"); exit(1) }
                guard strip.isVisible, strip.alphaValue > 0 else { print("FAIL • hidden while dragging"); exit(1) }
                let index = Int(frame.rect.minX - origin.minX)
                if let time = started[index] { latency.append((now() - time) * 1000) }
            }
            follower.onRelease = {
                strip.finishDrag()
                released = true
            }
            follower.onEnd = { [weak follower] in
                let expected = initial.offsetBy(dx: test.frame.minX - origin.minX, dy: test.frame.minY - origin.minY)
                guard positions.count >= 15, pair.frame == expected else {
                    print("FAIL • dialog buttons \(positions.count) positions \(pair.frame), expected \(expected)")
                    exit(3)
                }
                choices.stop()
                print("OK • Dialog tracked \(positions.count) horizontal positions and ended exactly aligned")
                guard let follower, !follower.isTracking, reversed, resized, released,
                      aligned * 2 >= observed, observed >= 30,
                      strip.frame == Layout.inline(window: test.frame, chrome: .standard, modern: true),
                      latency.count >= 20 else {
                    print("FAIL • \(latency.count) updates, last strip \(strip.frame), parent \(test.frame)")
                    exit(1)
                }
                latency.sort()
                let p50 = latency[latency.count / 2]
                let p95 = latency[Int(Double(latency.count) * 0.95)]
                print(String(format: "OK • %d/%d positions • AppKit callback median %.1f ms, p95 %.1f ms • final alignment correct",
                             latency.count, count, p50, p95))
                print("OK • visible during fast reversals, \(aligned)/\(observed) aligned WindowServer samples")
                follower.detach()
                detached = true
                let finalFrame = strip.frame
                test.setFrameOrigin(origin.origin)
                CATransaction.flush()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    // Inspect the actual panel position, including the direct
                    // WindowServer move, independently of NSWindow.frame.
                    guard visibleFrame() == finalFrame else {
                        print("FAIL • final WindowServer position after detach")
                        exit(1)
                    }
                    print("OK • direction changes, resize, release, and detach")
                    strip.dismiss()
                    counter.hide()
                    test.close()
                    exit(0)
                }
            }
            follower.attach(pid: getpid(), number: Int32(test.windowNumber))
            let run = Timer(timeInterval: 1.0 / 60, repeats: true) { clock in
                positions.insert(pair.frame.minX)
                if count > 2 {
                    guard let actual = visibleFrame() else { print("FAIL • invisible path field"); exit(1) }
                    observed += 1
                    if let host = FinderFrame.front(pid: getpid(), only: Int32(test.windowNumber)),
                       actual == Layout.inline(window: host.rect, chrome: .standard, modern: true) {
                        aligned += 1
                    }
                }
                // Simulate an obsolete AX snapshot finishing during a drag.
                if count == 18 { choices.present(dialog) }
                if count == 60 {
                    clock.invalidate()
                    down = false
                    return
                }
                count += 1
                let step = count % 16
                let dx = (step <= 8 ? step : 16 - step) * 40 + count
                started[dx] = now()
                var next = origin.offsetBy(dx: CGFloat(dx), dy: CGFloat(count % 8) * 3)
                if (22...32).contains(count) { next.size.width += 80 }
                pointer = next.origin
                test.setFrame(next, display: false, animate: false)
                CATransaction.flush()
            }
            RunLoop.main.add(run, forMode: .common)
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { print("FAIL • timer stalled"); exit(1) }
            withExtendedLifetime(follower) { RunLoop.main.run(until: Date().addingTimeInterval(16)) }
        }
        app.run()
    }
}
