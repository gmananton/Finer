import Foundation
import CoreGraphics

enum Edge: Int {
    case inside, above, below, pathBar

    var inWindow: Bool { self == .pathBar || self == .inside }
}

/// All dimensions are logical points. Finder's sidebar width is per window.
/// The right hand pane begins at the divider, not at the traffic lights.
struct FinderChrome: Equatable {
    let sidebar: CGFloat
    let hasToolbar: Bool
    let hasCaptions: Bool
    var hasPathBar = true
    var hasStatusBar = true

    static let standard = FinderChrome(sidebar: 192, hasToolbar: true, hasCaptions: true)
}

enum Layout {
    static let height: CGFloat = 42
    static let captionHeight: CGFloat = 22
    static let inlineHeight: CGFloat = 27
    static let statusHeight: CGFloat = 28
    static let inset: CGFloat = 8
    static let gap: CGFloat = 5

    static func cocoaFrame(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// NSWindow coordinates start at the bottom. The native path row and
    /// the status row below it can be toggled independently for each window.
    static func inline(window: CGRect, chrome: FinderChrome, modern: Bool,
                       edge: Edge = .pathBar) -> CGRect? {
        let left = window.minX + max(0, chrome.sidebar.rounded(.up)) + inset
        let width = window.maxX - inset - left
        guard width >= 176, window.height >= 90 else { return nil }
        switch edge {
        case .pathBar:
            guard chrome.hasPathBar else { return nil }
            // Preserve the original separators. Leave clearance for Finder's
            // rounded corners if its path bar is the bottommost row.
            let status = chrome.hasStatusBar ? (modern ? statusHeight : 23) : 0
            let pad: CGFloat = chrome.hasStatusBar ? 0 : 3
            let height = (modern ? inlineHeight : 22) - pad
            return CGRect(x: left, y: window.minY + status + pad, width: width, height: height)
        case .inside:
            guard chrome.hasToolbar, chrome.hasCaptions else { return nil }
            let top: CGFloat = modern ? 45 : 37
            return CGRect(x: left, y: window.maxY - top - captionHeight, width: width, height: captionHeight)
        case .above, .below:
            return nil
        }
    }

    static func position(window: CGRect, screen: CGRect, edge: Edge, chrome: FinderChrome = .standard) -> CGRect {
        let width = min(screen.width, max(280, min(window.width - 16, 1040)))
        let left = min(max(screen.minX, window.midX - width / 2), screen.maxX - width)
        let above = window.maxY + gap
        let below = window.minY - height - gap
        let fitsAbove = above + height <= screen.maxY
        let fitsBelow = below >= screen.minY
        let y: CGFloat
        if fitsAbove && ((edge != .below && edge != .pathBar) || !fitsBelow) {
            y = above
        } else if fitsBelow {
            y = below
        } else {
            let bottom = (chrome.hasStatusBar ? statusHeight : 0) + (chrome.hasPathBar ? inlineHeight : 0)
            y = window.minY + bottom + 8
            if edge.inWindow {
                let minLeft = max(screen.minX, window.minX + chrome.sidebar + inset)
                let maxRight = min(screen.maxX, window.maxX - inset)
                if maxRight - minLeft >= 176 {
                    let span = min(maxRight - minLeft, width)
                    return CGRect(x: minLeft + (maxRight - minLeft - span) / 2,
                                  y: min(max(y, screen.minY), screen.maxY - height),
                                  width: span, height: height)
                }
            }
        }
        return CGRect(x: left.rounded(), y: max(screen.minY, min(y, screen.maxY - height)).rounded(),
                      width: width.rounded(), height: height)
    }
}

struct SizeWindow: Equatable {
    let id: Int32
    let bounds: CGRect  // AppKit global coordinates, shared with the path panel
    let sidebar: CGFloat
    let statusVisible: Bool
}

extension Layout {
    /// Keep the centre available for Finder's own localized count and free space.
    static func sizeLabel(window: SizeWindow, labelWidth: CGFloat, modern: Bool) -> CGRect? {
        let rect = window.bounds
        guard window.statusVisible, rect.height > 64, rect.width > 0 else { return nil }
        let inset = modern ? 15.0 : 11.0
        let sidebar = max(0, window.sidebar)
        let content = rect.width - sidebar
        let width = ceil(labelWidth) + 2
        let clearance: CGFloat = min(135, max(106, content * 0.225))
        guard inset + width + clearance < content / 2 else { return nil }
        let centre = modern ? 13.5 : 11.5
        return CGRect(x: rect.minX + sidebar + inset, y: rect.minY + centre - 9.5,
                      width: width, height: 19)
    }
}
