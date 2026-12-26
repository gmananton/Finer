import AppKit
import ApplicationServices
import QuartzCore

private final class ChoiceButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let tone: CGFloat = dark ? 0.20 : 0.91
        let fill = isHighlighted ? NSColor.controlAccentColor :
            NSColor(srgbRed: tone, green: tone, blue: tone, alpha: 1)
        fill.setFill()
        // AppKit includes a one-point accessibility inset in its 22 pt frames.
        let bezel = bounds.height == 22 ? bounds.insetBy(dx: 1, dy: 1) : bounds
        NSBezierPath(roundedRect: bezel, xRadius: 5, yRadius: 5).fill()
        let color: NSColor = isHighlighted ? .white : .labelColor
        let labelFont = font ?? .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        let text = NSAttributedString(string: title, attributes: [.font: labelFont, .foregroundColor: color])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

/// The native Stop and Replace buttons always remain visible and clickable.
final class ConflictPanel: NSPanel {
    private let keep = ChoiceButton()
    private let skip = ChoiceButton()
    var onChoice: ((ConflictChoice) -> Void)?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // Stay attached even across display boundaries or near the Dock.
        frameRect
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = L10n.t(.conflictPanelTitle)
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        hasShadow = false
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        for (button, choice) in [(keep, ConflictChoice.keep), (skip, .skip)] {
            button.title = choice.title
            button.setAccessibilityLabel(choice.title)
            button.tag = choice.rawValue
            button.isBordered = false
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .regular)
            button.target = self
            button.action = #selector(chosen(_:))
            contentView?.addSubview(button)
        }
    }

    func follow(_ origin: CGPoint) {
        guard isVisible, frame.origin != origin else { return }
        setFrameOrigin(origin)
        CATransaction.flush()
    }

    @objc private func chosen(_ sender: NSButton) {
        guard let choice = ConflictChoice(rawValue: sender.tag) else { return }
        onChoice?(choice)
    }

    func display(_ dialog: ConflictDialog) {
        guard let screen = NSScreen.screens.first else { return }
        let row = dialog.row
        title = L10n.t(.conflictPanelTitle)
        let labels = row.labels ?? ConflictLabels(keep: L10n.t(.conflictKeepBoth), skip: L10n.t(.conflictSkip))
        keep.title = labels.keep
        skip.title = labels.skip
        keep.setAccessibilityLabel(labels.keep)
        skip.setAccessibilityLabel(labels.skip)
        var rect = Layout.cocoaFrame(row.frame, primaryHeight: screen.frame.height)
        if row.extraOnly, let host = NSScreen.screens.first(where: { $0.frame.intersects(rect) }),
           rect.minY < host.visibleFrame.minY {
            rect.origin.y = screen.frame.height - dialog.dialogBounds.minY + 4
        }
        let area = NSRect(origin: .zero, size: rect.size)
        if frame != rect { setFrame(rect, display: false, animate: false) }
        hasShadow = row.extraOnly
        if row.extraOnly {
            keep.isHidden = row.current == .keep
            skip.isHidden = row.current == .skip
            keep.frame = area
            skip.frame = area
        } else {
            keep.isHidden = false
            skip.isHidden = false
            let right = dialog.originalWidth
            keep.frame = CGRect(x: 0, y: 0, width: rect.width - right - row.gap, height: rect.height)
            skip.frame = CGRect(x: rect.width - right, y: 0, width: right, height: rect.height)
        }
        if !isVisible { orderFrontRegardless() }
    }
}

final class ConflictController {
    private let queue = DispatchQueue(label: "Finer.conflicts", qos: .userInitiated)
    private let panel = ConflictPanel()
    private let follower: WindowFollower
    private var host: FinderFrame?
    private var offset = CGPoint.zero
    private var dialog: ConflictDialog?
    private var inFlight = false
    private var epoch = 0
    private var job: ScanToken?
    private var nextRead = 0.0
    private var suspendedPrompt: ConflictDialog?
    private var escape: ConflictEscapeTap?
    var visible: Bool { panel.isVisible }

    init(follower: WindowFollower = WindowFollower()) {
        self.follower = follower
        panel.onChoice = { [weak self] value in self?.choose(value) }
        follower.onBegin = { [weak self] _ in
            // Discard AX results that still contain pre-drag coordinates.
            self?.epoch += 1
        }
        follower.onFrame = { [weak self] frame in
            guard let self, let host = self.host, host.number == frame.number,
                  host.rect.size == frame.rect.size else { return }
            self.panel.follow(CGPoint(x: frame.rect.minX + self.offset.x,
                                      y: frame.rect.minY + self.offset.y))
        }
        follower.onEnd = { [weak self] in
            guard let self, let pid = self.dialog?.pid, self.visible else { return }
            self.nextRead = 0
            self.poll(pid: pid)
        }
    }

    static var trusted: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func stop() {
        epoch += 1
        detach()
        job?.cancel()
        job = nil
        dialog = nil
        suspendedPrompt = nil
        nextRead = 0
        stopEscape()
        if panel.isVisible { panel.orderOut(nil) }
    }

    private func armEscape() {
        #if !FINER_TEST
        guard escape == nil else { return }
        let tap = ConflictEscapeTap { [weak self] in self?.cancelByEscape() }
        if tap.start() { escape = tap }
        #endif
    }

    private func stopEscape() {
        escape?.stop()
        escape = nil
    }

    private func detach() {
        follower.detach()
        host = nil
    }

    // AX identifies the choices. WindowServer supplies only the translation
    // of this exact Finder window, without blocking on the modal event loop.
    func present(_ result: ConflictDialog) {
        guard !follower.isTracking else { return }
        dialog = result
        armEscape()
        panel.display(result)
        guard let current = FinderFrame.front(pid: result.pid),
              ConflictDialog.matchesFront(current.quartzRect, result.dialogBounds) else {
            detach()
            return
        }
        offset = CGPoint(x: panel.frame.minX - current.rect.minX, y: panel.frame.minY - current.rect.minY)
        host = current
        follower.attach(pid: result.pid, number: current.number)
    }

    func poll(pid: pid_t) {
        let now = ProcessInfo.processInfo.systemUptime
        guard job == nil else { return }
        if let host { follower.attach(pid: pid, number: host.number) }
        guard !follower.isTracking, !inFlight, now >= nextRead else { return }
        guard Self.trusted else {
            if visible { stop() }
            nextRead = now + 1
            return
        }
        let current = epoch
        inFlight = true
        queue.async {
            let result = autoreleasepool { ConflictDialog.focused(pid: pid) }
            DispatchQueue.main.async {
                self.inFlight = false
                guard current == self.epoch, self.job == nil else { return }
                guard let result, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                    self.stop()
                    return
                }
                if let hidden = self.suspendedPrompt, hidden.samePrompt(as: result) { return }
                self.suspendedPrompt = nil
                self.present(result)
            }
        }
    }

    private func choose(_ wanted: ConflictChoice) {
        guard let dialog, job == nil, NSWorkspace.shared.frontmostApplication?.processIdentifier == dialog.pid else { return }
        epoch += 1
        detach()
        let token = ScanToken()
        job = token
        queue.async {
            let ok = dialog.choose(wanted, cancelled: { token.cancelled })
            DispatchQueue.main.async {
                guard self.job === token else { return }
                self.job = nil
                self.dialog = nil
                self.panel.orderOut(nil)
                self.stopEscape()
                self.nextRead = ProcessInfo.processInfo.systemUptime + 0.12
                if !ok {
                    // Show the unobstructed native dialog if alternate activation was unsupported.
                    self.suspendedPrompt = dialog
                    NSSound.beep()
                }
            }
        }
    }

    /// Escape on a recognised copy/move prompt presses Finder's native Stop.
    private func cancelByEscape() {
        guard let dialog, job == nil,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == dialog.pid else { return }
        epoch += 1
        detach()
        let token = ScanToken()
        job = token
        queue.async {
            let ok = dialog.cancelCopy(cancelled: { token.cancelled })
            DispatchQueue.main.async {
                guard self.job === token else { return }
                self.job = nil
                self.dialog = nil
                self.panel.orderOut(nil)
                self.stopEscape()
                self.nextRead = ProcessInfo.processInfo.systemUptime + 0.12
                if !ok {
                    // Keep Esc harmless if the prompt changed underneath us.
                    self.suspendedPrompt = dialog
                }
            }
        }
    }
}
