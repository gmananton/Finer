import Foundation
import CoreGraphics

/// One selectable window. Only plain data is kept here so ordering, layout and
/// selection can be checked without WindowServer or Accessibility.
struct SwitchWindow: Equatable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let minimized: Bool
    let frame: CGRect  // AX / Quartz coordinates, top-left origin
    let bundleID: String?

    var displayTitle: String { title.isEmpty ? appName : title }
}

enum SwitchOrder {
    /// Keep known windows in MRU order and append the rest in the order the
    /// window server / Accessibility reported them. Duplicate IDs are ignored.
    static func ordered(_ windows: [SwitchWindow], mru: [CGWindowID]) -> [SwitchWindow] {
        var byID: [CGWindowID: SwitchWindow] = [:]
        for window in windows where byID[window.id] == nil {
            byID[window.id] = window
        }
        var result: [SwitchWindow] = []
        var seen = Set<CGWindowID>()
        for id in mru where seen.insert(id).inserted {
            if let window = byID[id] { result.append(window) }
        }
        for window in windows where seen.insert(window.id).inserted {
            result.append(window)
        }
        return result
    }

    /// Add newly seen windows at the end and drop the ones that are gone.
    static func merge(mru: [CGWindowID], with windows: [SwitchWindow]) -> [CGWindowID] {
        var seen = Set(mru)
        var result = mru
        for window in windows where seen.insert(window.id).inserted {
            result.append(window.id)
        }
        let alive = Set(windows.map(\.id))
        return result.filter { alive.contains($0) }
    }

    static func touch(_ id: CGWindowID, in mru: [CGWindowID]) -> [CGWindowID] {
        var result = mru.filter { $0 != id }
        result.insert(id, at: 0)
        return result
    }
}

enum SwitchWindowCache {
    /// Keep previously known windows that still exist in the window server but
    /// are temporarily invisible to Accessibility, for example the windows of
    /// other Spaces while a full-screen application is active.
    static func merge(known: [SwitchWindow], fresh: [SwitchWindow], alive: [CGWindowID: pid_t]) -> [SwitchWindow] {
        var result = fresh
        var seen = Set(fresh.map(\.id))
        for window in known where !seen.contains(window.id) {
            guard alive[window.id] == window.pid else { continue }
            result.append(window)
            seen.insert(window.id)
        }
        return result
    }
}

enum SwitchSelection {
    /// The first Cmd+Tab moves away from the front window; without a known
    /// front window the most recent other window (or the oldest one when
    /// reversing) is the first candidate.
    static func initial(count: Int, current: Int?, reverse: Bool) -> Int {
        guard count > 0 else { return 0 }
        if let current, (0..<count).contains(current) {
            guard count > 1 else { return 0 }
            return reverse ? (current - 1 + count) % count : (current + 1) % count
        }
        return reverse ? count - 1 : 0
    }

    static func step(_ index: Int, by delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((index + delta) % count + count) % count
    }
}

enum SwitchText {
    /// Window titles can contain newlines and runs of whitespace. The tiles
    /// show one line, so make the same normalised string everywhere.
    static func singleLine(_ text: String, fallback: String = "") -> String {
        let joined = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return joined.isEmpty ? fallback : joined
    }
}

struct SwitchGrid: Equatable {
    let columns: Int
    let rows: Int
    let tileWidth: CGFloat
    let previewHeight: CGFloat
    let footerHeight: CGFloat
    let gap: CGFloat
    let padding: CGFloat
    let footer: CGFloat
    let pageSize: Int

    var tileHeight: CGFloat { previewHeight + footerHeight }

    var panelSize: CGSize {
        let width = padding * 2 + CGFloat(columns) * tileWidth + CGFloat(columns - 1) * gap
        let gridHeight = CGFloat(rows) * tileHeight + CGFloat(rows - 1) * gap
        let footerPart = footer > 0 ? SwitchLayout.footerGap + footer : 0
        return CGSize(width: ceil(width), height: ceil(padding * 2 + gridHeight + footerPart))
    }

    /// Frames in panel coordinates (AppKit origin at the bottom left). Rows
    /// are centred horizontally and a partial page is centred vertically.
    func frames(count: Int) -> [CGRect] {
        let count = min(max(0, count), pageSize)
        guard count > 0, columns > 0, rows > 0 else { return [] }
        let gridWidth = CGFloat(columns) * tileWidth + CGFloat(columns - 1) * gap
        let gridHeight = CGFloat(rows) * tileHeight + CGFloat(rows - 1) * gap
        let usedRows = Int(ceil(Double(count) / Double(columns)))
        let blockHeight = CGFloat(usedRows) * tileHeight + CGFloat(usedRows - 1) * gap
        let bottom = padding + (footer > 0 ? SwitchLayout.footerGap + footer : 0)
        let top = bottom + gridHeight - (gridHeight - blockHeight) / 2
        var result: [CGRect] = []
        result.reserveCapacity(count)
        for row in 0..<usedRows {
            let inRow = min(columns, count - row * columns)
            let rowWidth = CGFloat(inRow) * tileWidth + CGFloat(inRow - 1) * gap
            let left = padding + (gridWidth - rowWidth) / 2
            let rowTop = top - CGFloat(row) * (tileHeight + gap)
            for column in 0..<inRow {
                result.append(CGRect(x: left + CGFloat(column) * (tileWidth + gap),
                                     y: rowTop - tileHeight,
                                     width: tileWidth, height: tileHeight))
            }
        }
        return result
    }
}

struct SwitchArrangement: Equatable {
    let grid: SwitchGrid
    let pages: Int
    let hint: String?

    var needsFooter: Bool { pages > 1 || hint != nil }

    func footer(page: Int) -> String? {
        var parts: [String] = []
        if pages > 1 {
            parts.append("\(min(max(page, 0), pages - 1) + 1) / \(pages)")
        }
        if let hint { parts.append(hint) }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
}

enum SwitchLayout {
    static let gap: CGFloat = 14
    static let padding: CGFloat = 18
    static let footerHeight: CGFloat = 40
    static let previewRatio: CGFloat = 0.625
    static let footerGap: CGFloat = 10
    static let footerTextHeight: CGFloat = 22
    static let maxColumns = 7
    static let maxRows = 6
    static let minTileWidth: CGFloat = 160
    static let maxTileWidth: CGFloat = 300
    static let maxGridWidth: CGFloat = 1520
    static let screenMargin: CGFloat = 20
    static let previewHint = "Превью окон — разрешите Finer запись экрана"

    /// Choose a grid for the screen. If all windows cannot fit at a readable
    /// size, the largest fitting grid becomes one page and Cmd+Tab pages
    /// through the rest.
    static func arrange(count: Int, available: CGSize, hint: String? = nil) -> SwitchArrangement? {
        guard count > 0, available.width > 0, available.height > 0 else { return nil }
        let base = grid(count: count, available: available, reserveFooter: false)
        if hint == nil, count <= base.pageSize {
            return SwitchArrangement(grid: base, pages: 1, hint: nil)
        }
        let reserved = grid(count: count, available: available, reserveFooter: true)
        let pages = max(1, Int(ceil(Double(count) / Double(max(1, reserved.pageSize)))))
        return SwitchArrangement(grid: reserved, pages: pages, hint: hint)
    }

    static func grid(count: Int, available: CGSize, reserveFooter: Bool) -> SwitchGrid {
        let usableWidth = max(0, available.width - screenMargin * 2)
        let usableHeight = max(0, available.height - screenMargin * 2)
        let footerArea = reserveFooter ? footerGap + footerTextHeight : 0
        let maxGridWidth = max(0, min(maxGridWidth, usableWidth - padding * 2))
        let maxGridHeight = max(0, usableHeight - padding * 2 - footerArea)
        let limit = max(1, min(maxColumns, count))

        var best: (columns: Int, rows: Int, width: CGFloat)?
        for columns in 1...limit {
            let rows = Int(ceil(Double(count) / Double(columns)))
            guard rows >= 1, rows <= maxRows else { continue }
            let widthFit = (maxGridWidth - gap * CGFloat(columns - 1)) / CGFloat(columns)
            let heightFit = ((maxGridHeight - gap * CGFloat(rows - 1)) / CGFloat(rows) - footerHeight) / previewRatio
            let tileWidth = min(maxTileWidth, widthFit, heightFit)
            guard tileWidth >= minTileWidth else { continue }
            guard let current = best else {
                best = (columns, rows, tileWidth)
                continue
            }
            if tileWidth > current.width + 0.01 {
                best = (columns, rows, tileWidth)
            } else if abs(tileWidth - current.width) <= 0.01 {
                let waste = columns * rows - count
                let currentWaste = current.columns * current.rows - count
                if waste < currentWaste { best = (columns, rows, tileWidth) }
                else if waste == currentWaste {
                    let landscape = columns >= rows
                    let currentLandscape = current.columns >= current.rows
                    if landscape != currentLandscape {
                        if landscape { best = (columns, rows, tileWidth) }
                    } else {
                        let ratio = gridAspect(columns: columns, rows: rows, tileWidth: tileWidth)
                        let currentRatio = gridAspect(columns: current.columns, rows: current.rows, tileWidth: current.width)
                        if abs(ratio - 1.6) < abs(currentRatio - 1.6) {
                            best = (columns, rows, tileWidth)
                        }
                    }
                }
            }
        }
        if let best {
            return makeGrid(columns: best.columns, rows: best.rows, tileWidth: best.width,
                            footer: reserveFooter ? footerTextHeight : 0,
                            pageSize: best.columns * best.rows)
        }

        // Paging: use the largest grid that still fits a readable tile.
        for columns in stride(from: min(maxColumns, max(1, count)), through: 1, by: -1) {
            for rows in stride(from: maxRows, through: 1, by: -1) {
                let widthFit = (maxGridWidth - gap * CGFloat(columns - 1)) / CGFloat(columns)
                let heightFit = ((maxGridHeight - gap * CGFloat(rows - 1)) / CGFloat(rows) - footerHeight) / previewRatio
                let tileWidth = min(maxTileWidth, widthFit, heightFit)
                guard tileWidth >= minTileWidth else { continue }
                return makeGrid(columns: columns, rows: rows, tileWidth: tileWidth,
                                footer: reserveFooter ? footerTextHeight : 0,
                                pageSize: columns * rows)
            }
        }

        // A very small screen: keep one readable tile instead of returning nil.
        let width = min(maxTileWidth, max(120, maxGridWidth))
        let tileWidth = max(120, width)
        return makeGrid(columns: 1, rows: 1, tileWidth: tileWidth,
                        footer: reserveFooter ? footerTextHeight : 0, pageSize: 1)
    }

    private static func gridAspect(columns: Int, rows: Int, tileWidth: CGFloat) -> CGFloat {
        let tileHeight = tileWidth * previewRatio + footerHeight
        let width = CGFloat(columns) * tileWidth + CGFloat(columns - 1) * gap
        let height = CGFloat(rows) * tileHeight + CGFloat(rows - 1) * gap
        return width / max(1, height)
    }

    private static func makeGrid(columns: Int, rows: Int, tileWidth: CGFloat,
                                 footer: CGFloat, pageSize: Int) -> SwitchGrid {
        SwitchGrid(columns: columns, rows: rows, tileWidth: tileWidth,
                   previewHeight: tileWidth * previewRatio, footerHeight: footerHeight,
                   gap: gap, padding: padding, footer: footer, pageSize: max(1, pageSize))
    }
}
