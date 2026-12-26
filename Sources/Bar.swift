import AppKit
import QuartzCore

private final class Backdrop: NSView {
    var appearanceChanged: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appearanceChanged?()
    }
}

private final class AddressField: NSTextField {
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let first = currentEditor() == nil
        super.mouseDown(with: event)
        if first, event.clickCount == 1, let editor = currentEditor(), editor.selectedRange.length == 0 {
            editor.selectAll(nil)
        }
    }
}

private final class SymbolButton: NSButton {
    private var area: NSTrackingArea?
    var symbolSize: CGFloat = 14
    init(_ symbol: String, _ label: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
        title = ""
        imagePosition = .imageOnly
        isBordered = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 8
        setAccessibilityLabel(label)
        toolTip = label
        setSymbol(symbol)
    }

    required init?(coder: NSCoder) { fatalError() }
    func setLabel(_ label: String) {
        setAccessibilityLabel(label)
        toolTip = label
    }
    func setSymbol(_ symbol: String) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?
            .withSymbolConfiguration(.init(pointSize: symbolSize, weight: .medium))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
        addTrackingArea(tracking)
        area = tracking
        layer?.backgroundColor = nil
    }
    override func mouseEntered(with event: NSEvent) {
        if isEnabled { layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.09).cgColor }
    }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }
}

final class PathPanel: NSPanel, NSTextFieldDelegate {
    private let up = SymbolButton("arrow.up", L10n.t(.pathUp))
    private let copyPath = SymbolButton("doc.on.doc", L10n.t(.pathCopyAll))
    private let go = SymbolButton("arrow.right.circle.fill", L10n.t(.pathGo))
    private let address = AddressField()
    private let box = NSView()
    private let icon = NSImageView()
    private let background = Backdrop()
    private var compact = false
    private var drag: WindowMotion.Drag?
    private var dragTarget: CGRect?
    private let pasteboard: NSPasteboard
    private var original: String?
    private var message: NSPanel?
    var messageAbove = false
    private var resetCopy: DispatchWorkItem?
    private var closingEditor = false
    var onSubmit: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var editing: Bool { isKeyWindow && address.currentEditor() != nil }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // Do not pin the strip to the screen while the user moves Finder across displays.
        frameRect
    }

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        let frame = NSRect(x: 0, y: 0, width: 680, height: Layout.height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "Finer"
        level = .floating
        becomesKeyOnlyIfNeeded = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        animationBehavior = .none
        isMovable = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        background.frame = frame
        background.wantsLayer = true
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        contentView = background
        background.appearanceChanged = { [weak self] in self?.updateStyle() }

        up.target = self
        up.action = #selector(parentFolder)
        background.addSubview(up)

        box.wantsLayer = true
        box.layer?.cornerCurve = .continuous
        background.addSubview(box)
        icon.image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)
        icon.contentTintColor = .controlAccentColor
        box.addSubview(icon)

        address.isBordered = false
        address.isBezeled = false
        address.drawsBackground = false
        address.isEditable = true
        address.isSelectable = true
        address.usesSingleLineMode = true
        address.cell?.isScrollable = true
        address.lineBreakMode = .byTruncatingMiddle
        address.focusRingType = .none
        address.setAccessibilityLabel(L10n.t(.pathAccessibility))
        address.placeholderString = L10n.t(.pathPlaceholder)
        address.delegate = self
        box.addSubview(address)
        initialFirstResponder = background

        go.contentTintColor = .controlAccentColor
        go.target = self
        go.action = #selector(submit)
        box.addSubview(go)

        copyPath.target = self
        copyPath.action = #selector(copyEntirePath)
        background.addSubview(copyPath)
        configureControls()
        updateStyle()
    }

    func place(_ rect: CGRect, inline: Bool, dragging host: (number: Int32, rect: CGRect)? = nil) {
        if let host, inline, compact, isVisible, !editing, message == nil,
           alphaValue > 0, frame.size == rect.size {
            if drag == nil {
                drag = WindowMotion.Drag(number: host.number, window: host.rect, panel: self, target: rect)
            }
            if drag?.follow(number: host.number, window: host.rect, panel: self, target: rect) == true {
                dragTarget = rect
                return
            }
        }
        let finishing = drag != nil
        stopDrag()
        if compact == inline && frame.size == rect.size {
            WindowMotion.movePanel(self, to: rect.origin, force: finishing)
            return
        }
        compact = inline
        setFrame(rect, display: false, animate: false)
        configureControls()
        updateStyle()
    }

    private func stopDrag() {
        drag?.stop()
        drag = nil
        dragTarget = nil
    }

    func finishDrag() {
        if let dragTarget { place(dragTarget, inline: true) }
    }

    private func configureControls() {
        hasShadow = !compact
        background.layer?.cornerRadius = compact ? 0 : 15
        background.layer?.borderWidth = compact ? 0 : 0.5
        let w = frame.width
        let h = frame.height
        let side: CGFloat = compact ? min(24, h) : 30
        let padding: CGFloat = compact ? 2 : 5
        up.frame = NSRect(x: padding, y: (h - side) / 2, width: side, height: side)
        copyPath.frame = NSRect(x: w - side - padding, y: up.frame.minY, width: side, height: side)
        let left: CGFloat = compact ? 27 : 39
        let vertical: CGFloat = compact ? max(0.5, (h - 23) / 2) : 5
        box.frame = NSRect(x: left, y: vertical, width: w - 2 * left, height: h - 2 * vertical)
        box.layer?.cornerRadius = compact ? box.frame.height / 2 : 10
        let iconSide: CGFloat = compact ? 14 : 18
        icon.frame = NSRect(x: compact ? 8 : 9, y: (box.frame.height - iconSide) / 2,
                            width: iconSide, height: iconSide)
        let goSize: CGFloat = compact ? 20 : 30
        go.frame = NSRect(x: box.frame.width - goSize - 2, y: (box.frame.height - goSize) / 2,
                          width: goSize, height: goSize)
        address.font = .systemFont(ofSize: compact ? (h >= 24 ? 13 : 12.5) : 14)
        let start = icon.frame.maxX + (compact ? 3 : 5)
        let textHeight = ceil(address.cell?.cellSize.height ?? 17)
        address.frame = NSRect(x: start, y: (box.frame.height - textHeight) / 2,
                               width: max(1, go.frame.minX - start - 2), height: textHeight)
        for button in [up, go, copyPath] { button.symbolSize = compact ? 12 : 14 }
        up.setSymbol("arrow.up")
        copyPath.setSymbol("doc.on.doc")
        go.setSymbol("arrow.right.circle.fill")
    }

    private var text: String { address.currentEditor()?.string ?? address.stringValue }

    private func updateStyle(error: Bool = false) {
        background.effectiveAppearance.performAsCurrentDrawingAppearance {
            let active = editing && !closingEditor
            let dark = background.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            background.layer?.backgroundColor = (compact ? NSColor.textBackgroundColor : .windowBackgroundColor).cgColor
            background.layer?.borderColor = NSColor.separatorColor.cgColor
            let fill = NSColor.labelColor.withAlphaComponent(dark ? 0.095 : 0.045)
            box.layer?.backgroundColor = (compact && !active ? fill : NSColor.textBackgroundColor).cgColor
            box.layer?.borderWidth = active || error ? 1.5 : 0.5
            box.layer?.borderColor = (error ? NSColor.systemRed :
                                      (active ? NSColor.controlAccentColor :
                                       NSColor.labelColor.withAlphaComponent(dark ? 0.19 : 0.14))).cgColor
        }
        go.isEnabled = !text.isEmpty
        copyPath.isEnabled = !text.isEmpty
    }

    func display(path: String?) {
        original = path
        address.toolTip = path
        up.isEnabled = path != nil && path != "/"
        if !editing {
            address.stringValue = path ?? ""
            updateStyle()
        }
    }

    func focusAddress() {
        finishDrag()
        makeKeyAndOrderFront(nil)
        makeFirstResponder(address)
        address.selectText(nil)
        address.currentEditor()?.selectAll(nil)
        updateStyle()
    }

    func dismiss() {
        finishDrag()
        closingEditor = true
        removeMessage()
        address.abortEditing()
        makeFirstResponder(contentView)
        orderOut(nil)
        address.stringValue = original ?? ""
        updateStyle()
        closingEditor = false
    }

    override func resignKey() {
        super.resignKey()
        if !closingEditor {
            address.abortEditing()
            address.stringValue = original ?? ""
            removeMessage()
            updateStyle()
            onCancel?()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = address.currentEditor() as? NSTextView {
            // Physical keys also work on Russian keyboard layouts.
            let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if mods == .command {
                switch event.keyCode {
                case 0: editor.selectAll(nil)
                case 6: editor.undoManager?.undo()
                case 7: editor.cut(nil)
                case 8: editor.copy(nil)
                case 9: editor.pasteAsPlainText(nil)
                default: return super.performKeyEquivalent(with: event)
                }
                return true
            }
            if mods == [.command, .shift] && event.keyCode == 6 {
                editor.undoManager?.redo()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        if let editor = address.currentEditor() as? NSTextView {
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isContinuousSpellCheckingEnabled = false
        }
        updateStyle()
    }

    /// Update labels after the interface language changes without rebuilding the panel.
    func updateLocalization() {
        up.setLabel(L10n.t(.pathUp))
        copyPath.setLabel(L10n.t(.pathCopyAll))
        go.setLabel(L10n.t(.pathGo))
        address.setAccessibilityLabel(L10n.t(.pathAccessibility))
        address.placeholderString = L10n.t(.pathPlaceholder)
    }

    func controlTextDidChange(_ obj: Notification) {
        removeMessage()
        updateStyle()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            submit()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onCancel?()
            return true
        default: return false
        }
    }

    @objc private func parentFolder() { onSubmit?("..") }
    @objc private func submit() { onSubmit?(text) }
    @objc private func copyEntirePath() {
        guard !text.isEmpty else { return }
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { return }
        copyPath.setSymbol("checkmark")
        copyPath.contentTintColor = .systemGreen
        resetCopy?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            self?.copyPath.setSymbol("doc.on.doc")
            self?.copyPath.contentTintColor = nil
        }
        resetCopy = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: reset)
    }

    private func removeMessage() {
        guard let message else { return }
        removeChildWindow(message)
        message.orderOut(nil)
        self.message = nil
    }

    func showError(_ text: String) {
        removeMessage()
        updateStyle(error: true)
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 24, height: 30)
        let above = messageAbove || frame.minY - 36 < (screen?.visibleFrame.minY ?? 0)
        let rect = NSRect(x: frame.midX - size.width / 2, y: above ? frame.maxY + 6 : frame.minY - 36,
                          width: size.width, height: size.height)
        let note = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        note.isOpaque = false
        note.backgroundColor = .clear
        note.hidesOnDeactivate = false
        note.ignoresMouseEvents = true
        note.contentView?.wantsLayer = true
        note.contentView?.layer?.cornerRadius = 10
        note.contentView?.layer?.backgroundColor = NSColor(calibratedWhite: 0.14, alpha: 0.95).cgColor
        label.frame.origin = NSPoint(x: 12, y: 7)
        note.contentView?.addSubview(label)
        message = note
        addChildWindow(note, ordered: .above)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self, weak note] in
            guard let self, self.message === note else { return }
            self.removeMessage()
            self.updateStyle()
        }
    }
}
