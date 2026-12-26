import AppKit

enum MenuIcon {
    // Match the split face and slider smile of Finer.icns using just the
    // template alpha channel, so AppKit can tint it for either menu bar.
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            defer {
                context.endTransparencyLayer()
                context.restoreGState()
            }
            NSColor.black.set()
            let face = NSBezierPath(roundedRect: NSRect(x: 1.25, y: 1.25, width: 15.5, height: 15.5),
                                    xRadius: 4.6, yRadius: 4.6)
            face.lineWidth = 1.35
            face.stroke()

            let left = NSBezierPath()
            left.move(to: NSPoint(x: 10.4, y: 18))
            left.curve(to: NSPoint(x: 7.45, y: 8.65), controlPoint1: NSPoint(x: 9, y: 15.5),
                       controlPoint2: NSPoint(x: 7.8, y: 11.6))
            left.line(to: NSPoint(x: 9.95, y: 8.65))
            left.line(to: NSPoint(x: 7.4, y: 0))
            left.line(to: .zero)
            left.line(to: NSPoint(x: 0, y: 18))
            left.close()
            context.saveGState()
            face.addClip()
            left.fill()
            context.restoreGState()

            let features = NSBezierPath()
            for x in [5.0, 11.5] {
                features.appendRoundedRect(NSRect(x: x, y: 10, width: 1.5, height: 2.8),
                                           xRadius: 0.75, yRadius: 0.75)
            }
            let smile = NSBezierPath()
            smile.move(to: NSPoint(x: 3.8, y: 6.7))
            smile.curve(to: NSPoint(x: 14.2, y: 6.7), controlPoint1: NSPoint(x: 6.0, y: 4.0),
                        controlPoint2: NSPoint(x: 12.0, y: 4.0))
            smile.lineWidth = 1.4
            smile.lineCapStyle = .round
            func drawFeatures() {
                features.fill()
                smile.stroke()
            }
            drawFeatures()
            context.saveGState()
            left.addClip()
            context.setBlendMode(.clear)
            drawFeatures()
            context.restoreGState()

            let knob = NSRect(x: 10.15, y: 3.75, width: 3.3, height: 3.3)
            context.setBlendMode(.clear)
            context.fillEllipse(in: knob.insetBy(dx: -0.5, dy: -0.5))
            context.setBlendMode(.normal)
            context.fillEllipse(in: knob)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Finer"
        return image
    }
}
