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
            let follower = WindowFollower(isMouseDown: { down })
            let choices = ConflictController(follower: WindowFollower(isMouseDown: { down }))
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
            let now = { ProcessInfo.processInfo.systemUptime }
            follower.onFrame = { frame in
                guard let target = Layout.inline(window: frame.rect, chrome: .standard, modern: true) else { exit(2) }
                strip.place(target, inline: true)
                guard counter.reposition(SizeWindow(id: 1, bounds: frame.rect, sidebar: 0, statusVisible: true))
                    else { print("FAIL • missing status"); exit(1) }
                guard strip.frame == target else { print("FAIL • detached"); exit(1) }
                let index = Int(frame.rect.minX - origin.minX)
                if let time = started[index] { latency.append((now() - time) * 1000) }
            }
            follower.onEnd = {
                let expected = initial.offsetBy(dx: test.frame.minX - origin.minX, dy: test.frame.minY - origin.minY)
                guard positions.count >= 15, pair.frame == expected else {
                    print("FAIL • dialog buttons \(positions.count) positions \(pair.frame), expected \(expected)")
                    exit(3)
                }
                choices.stop()
                print("OK • Dialog tracked \(positions.count) horizontal positions and ended exactly aligned")
                guard strip.frame == Layout.inline(window: test.frame, chrome: .standard, modern: true),
                      latency.count >= 20 else {
                    print("FAIL • \(latency.count) updates, last strip \(strip.frame), parent \(test.frame)")
                    exit(1)
                }
                latency.sort()
                let p50 = latency[latency.count / 2]
                let p95 = latency[Int(Double(latency.count) * 0.95)]
                print(String(format: "OK • %d/%d positions • measured median %.1f ms, p95 %.1f ms • final alignment correct",
                             latency.count, count, p50, p95))
                strip.dismiss()
                counter.hide()
                test.close()
                exit(0)
            }
            follower.attach(pid: getpid(), number: Int32(test.windowNumber))
            let run = Timer(timeInterval: 1.0 / 60, repeats: true) { clock in
                positions.insert(pair.frame.minX)
                // Simulate an obsolete AX snapshot finishing during a drag.
                if count == 18 { choices.present(dialog) }
                if count == 42 {
                    clock.invalidate()
                    down = false
                    return
                }
                count += 1
                started[count] = now()
                test.setFrameOrigin(NSPoint(x: origin.minX + CGFloat(count), y: origin.minY + CGFloat(count % 8)))
                CATransaction.flush()
            }
            RunLoop.main.add(run, forMode: .common)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { print("FAIL • timer stalled"); exit(1) }
            withExtendedLifetime(follower) { RunLoop.main.run(until: Date().addingTimeInterval(4)) }
        }
        app.run()
    }
}
