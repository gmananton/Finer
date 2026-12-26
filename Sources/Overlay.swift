import AppKit
import QuartzCore

private final class Readout: NSView {
    var string = NSAttributedString()
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        let size = string.size()
        let scale = window?.backingScaleFactor ?? 1
        let baseline = ((bounds.height - size.height) * scale / 2).rounded() / scale
        string.draw(at: CGPoint(x: 1, y: baseline))
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

final class SizeOverlay {
    private let panel: NSPanel
    private let view = Readout()
    private var lastWindow: Int32?
    private var labels: [NSAttributedString] = []
    private let modern = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        // Finder reorders its key window on clicks. Keep the readout above that window
        // until the workspace notification hides it on app or Space changes.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = view
    }

    private func styled(_ text: String, size: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
    }

    @discardableResult
    func present(_ window: SizeWindow, text: String, compact: String) -> Bool {
        labels = [styled(SizeText.label(text), size: 11), styled(SizeText.label(compact), size: 10)]
        return reposition(window)
    }

    /// Moving a label reuses its existing text and backing store.
    @discardableResult
    func reposition(_ window: SizeWindow) -> Bool {
        for string in labels {
            guard let frame = Layout.sizeLabel(window: window,
                                           labelWidth: string.size().width, modern: modern),
                  NSScreen.screens.contains(where: { $0.frame.contains(frame) }) else { continue }
            let moving = panel.isVisible && panel.frame != frame
            if panel.frame.size != frame.size {
                panel.setFrame(frame, display: false, animate: false)
            } else if panel.frame.origin != frame.origin {
                panel.setFrameOrigin(frame.origin)
            }
            if view.string !== string {
                view.string = string
                view.needsDisplay = true
            }
            if lastWindow != window.id || !panel.isVisible {
                panel.orderFrontRegardless()
                lastWindow = window.id
            }
            // Commit this panel's move before the next WindowServer sample.
            if moving { CATransaction.flush() }
            return true
        }
        hide()
        return false
    }

    func hide() {
        if panel.isVisible { panel.orderOut(nil) }
        lastWindow = nil
    }
}
