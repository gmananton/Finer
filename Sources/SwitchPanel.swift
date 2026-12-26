import AppKit
import CoreGraphics

private final class SwitcherBackdropView: NSVisualEffectView {
    override func draw(_ dirtyRect: NSRect) {
        // A dark fallback also covers the bitmap render used by tests, where
        // the behind-window material is not available.
        NSColor(calibratedWhite: 0.085, alpha: 0.84).setFill()
        bounds.fill(using: .sourceOver)
    }
}

final class SwitchTileView: NSView {
    let item: SwitchWindow
    let index: Int
    var thumbnail: NSImage? {
        didSet { if thumbnail !== oldValue { needsDisplay = true } }
    }
    var isSelected = false {
        didSet {
            if isSelected != oldValue {
                needsDisplay = true
                setAccessibilityValue(isSelected ? L10n.t(.switchSelected) : nil)
            }
        }
    }
    var onChoose: ((Int) -> Void)?
    private let appIcon: NSImage
    private static let imageHints: [NSImageRep.HintKey: Any] = [.interpolation: NSImageInterpolation.high.rawValue]
    private var mouseInside = false
    private var tracking: NSTrackingArea?

    init(window: SwitchWindow, index: Int, icon: NSImage) {
        self.item = window
        self.index = index
        self.appIcon = icon
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(item.displayTitle) — \(item.appName)")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        mouseInside = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        mouseInside = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onChoose?(index)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds
        let radius: CGFloat = 12
        let outer = bounds.insetBy(dx: 1, dy: 1)
        let selected = isSelected
        let fill: NSColor
        if selected {
            fill = NSColor.controlAccentColor.withAlphaComponent(0.30)
        } else if mouseInside {
            fill = NSColor(calibratedWhite: 1, alpha: 0.12)
        } else {
            fill = NSColor(calibratedWhite: 1, alpha: 0.06)
        }
        fill.setFill()
        NSBezierPath(roundedRect: outer, xRadius: radius, yRadius: radius).fill()

        let footer = SwitchLayout.footerHeight
        let preview = CGRect(x: 6, y: 6, width: bounds.width - 12,
                             height: max(0, bounds.height - footer - 12))
        if preview.width > 0, preview.height > 0 {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: preview, xRadius: 8, yRadius: 8).addClip()
            NSColor(calibratedWhite: 0, alpha: 0.45).setFill()
            preview.fill()
            if let thumbnail {
                drawAspect(thumbnail, in: preview)
            } else {
                let side = min(54, preview.height * 0.5)
                let iconRect = CGRect(x: preview.midX - side / 2, y: preview.midY - side / 2,
                                      width: side, height: side)
                appIcon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1,
                             respectFlipped: true, hints: Self.imageHints)
            }
            NSGraphicsContext.restoreGraphicsState()
        }

        let footerTop = bounds.height - footer
        let iconSide: CGFloat = 22
        let iconRect = CGRect(x: 12, y: footerTop + (footer - iconSide) / 2, width: iconSide, height: iconSide)
        appIcon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1,
                     respectFlipped: true, hints: Self.imageHints)

        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let textX = iconRect.maxX + 8
        let textWidth = max(0, bounds.width - textX - 12)
        let titleText = NSAttributedString(string: item.displayTitle, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.96),
            .paragraphStyle: style
        ])
        let showApp = !item.appName.isEmpty && item.appName != item.displayTitle
        let titleHeight: CGFloat = 18
        let titleY: CGFloat
        if showApp {
            let appText = NSAttributedString(string: item.appName, attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .regular),
                .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.62),
                .paragraphStyle: style
            ])
            titleY = footerTop + 4
            titleText.draw(with: CGRect(x: textX, y: titleY, width: textWidth, height: titleHeight),
                           options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            appText.draw(with: CGRect(x: textX, y: titleY + 16, width: textWidth, height: 14),
                         options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        } else {
            titleY = footerTop + (footer - titleHeight) / 2
            titleText.draw(with: CGRect(x: textX, y: titleY, width: textWidth, height: titleHeight),
                           options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }

        if selected {
            let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25),
                                      xRadius: radius - 0.25, yRadius: radius - 0.25)
            border.lineWidth = 2.5
            NSColor.controlAccentColor.setStroke()
            border.stroke()
        }
    }

    private func drawAspect(_ image: NSImage, in rect: CGRect) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        let target = CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: Self.imageHints)
    }
}

final class SwitcherPanel: NSPanel {
    private let backdrop = SwitcherBackdropView()
    private let gridView = NSView()
    private let footerLabel = NSTextField(labelWithString: "")
    private var tiles: [SwitchTileView] = []
    private var items: [SwitchWindow] = []
    private var arrangement: SwitchArrangement?
    private var selectedIndex = 0
    private var images: [CGWindowID: NSImage] = [:]
    private var icons: [pid_t: NSImage] = [:]
    var onChoose: ((Int) -> Void)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "Finer"
        isOpaque = false
        backgroundColor = .clear
        isFloatingPanel = true
        animationBehavior = .none
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        isMovable = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        appearance = NSAppearance(named: .darkAqua)
        setAccessibilityLabel(L10n.t(.switchPanelLabel))

        backdrop.material = .hudWindow
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 18
        backdrop.layer?.masksToBounds = true
        backdrop.layer?.borderWidth = 1
        backdrop.layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.14).cgColor
        backdrop.autoresizingMask = [.width, .height]
        contentView = backdrop

        gridView.autoresizingMask = [.width, .height]
        backdrop.addSubview(gridView)

        footerLabel.alignment = .center
        footerLabel.font = .systemFont(ofSize: 11.5)
        footerLabel.textColor = NSColor(calibratedWhite: 1, alpha: 0.64)
        footerLabel.lineBreakMode = .byTruncatingTail
        footerLabel.maximumNumberOfLines = 1
        footerLabel.isSelectable = false
        footerLabel.isEditable = false
        footerLabel.drawsBackground = false
        footerLabel.isBordered = false
        backdrop.addSubview(footerLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var selectedWindow: SwitchWindow? {
        items.indices.contains(selectedIndex) ? items[selectedIndex] : nil
    }

    var pageIndex: Int {
        guard let arrangement else { return 0 }
        return selectedIndex / max(1, arrangement.grid.pageSize)
    }

    /// Show a fresh switcher session. Thumbnails already known are passed in;
    /// later ones arrive through setImage(_:for:).
    func show(items: [SwitchWindow], selected: Int, arrangement: SwitchArrangement,
              images: [CGWindowID: NSImage], screen: NSScreen) {
        self.items = items
        self.arrangement = arrangement
        self.images = images
        self.selectedIndex = max(0, min(selected, max(0, items.count - 1)))
        let size = arrangement.grid.panelSize
        let visible = screen.visibleFrame
        let origin = NSPoint(x: round(visible.midX - size.width / 2),
                             y: round(visible.midY - size.height / 2))
        let frame = NSRect(origin: origin, size: size)
        if self.frame != frame {
            setFrame(frame, display: false, animate: false)
            invalidateShadow()
        }
        layoutContents()
        rebuildTiles()
        setAccessibilityLabel(L10n.t(.switchPanelLabel))
        orderFrontRegardless()
    }

    private func layoutContents() {
        guard let arrangement else { return }
        let size = arrangement.grid.panelSize
        gridView.frame = CGRect(origin: .zero, size: size)
        footerLabel.isHidden = !arrangement.needsFooter
        if arrangement.needsFooter {
            let height = SwitchLayout.footerTextHeight
            footerLabel.frame = CGRect(x: arrangement.grid.padding, y: arrangement.grid.padding,
                                       width: max(0, size.width - arrangement.grid.padding * 2),
                                       height: height)
            footerLabel.stringValue = arrangement.footer(page: pageIndex) ?? ""
        } else {
            footerLabel.stringValue = ""
        }
    }

    private func rebuildTiles() {
        for tile in tiles { tile.removeFromSuperview() }
        tiles.removeAll()
        guard let arrangement, !items.isEmpty else { return }
        let grid = arrangement.grid
        let page = pageIndex
        let start = page * grid.pageSize
        let end = min(items.count, start + grid.pageSize)
        guard start < end else { return }
        let slice = Array(items[start..<end])
        let frames = grid.frames(count: slice.count)
        for (local, window) in slice.enumerated() where local < frames.count {
            let tile = SwitchTileView(window: window, index: local, icon: icon(for: window.pid))
            tile.frame = frames[local]
            tile.thumbnail = images[window.id]
            tile.isSelected = start + local == selectedIndex
            let globalIndex = start + local
            tile.onChoose = { [weak self] _ in self?.onChoose?(globalIndex) }
            gridView.addSubview(tile)
            tiles.append(tile)
        }
    }

    /// Move the highlight. A page change rebuilds the page's tiles; within the
    /// same page only the two affected tiles redraw.
    func select(_ index: Int) {
        guard let arrangement, !items.isEmpty else { return }
        let previous = selectedIndex
        selectedIndex = max(0, min(index, items.count - 1))
        guard selectedIndex != previous else { return }
        let pageSize = max(1, arrangement.grid.pageSize)
        if previous / pageSize != selectedIndex / pageSize {
            rebuildTiles()
            layoutContents()
        } else {
            let local = selectedIndex % pageSize
            for tile in tiles {
                tile.isSelected = tile.index == local
            }
            layoutContents()
        }
    }

    func setImage(_ image: NSImage, for id: CGWindowID) {
        images[id] = image
        if let tile = tiles.first(where: { $0.item.id == id }) {
            tile.thumbnail = image
        }
    }

    func dismiss() {
        if isVisible { orderOut(nil) }
    }

    private func icon(for pid: pid_t) -> NSImage {
        if let icon = icons[pid] { return icon }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
            ?? NSImage(named: NSImage.applicationIconName)
            ?? NSImage()
        icons[pid] = icon
        return icon
    }
}
