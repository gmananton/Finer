import AppKit
import CoreGraphics

func check(_ condition: Bool, _ why: String) {
    if !condition {
        print("FAIL • " + why)
        exit(1)
    }
}

func allTiles(in view: NSView) -> [SwitchTileView] {
    view.subviews.flatMap { child -> [SwitchTileView] in
        if let tile = child as? SwitchTileView { return [tile] }
        return allTiles(in: child)
    }
}

func allLabels(in view: NSView) -> [NSTextField] {
    view.subviews.flatMap { child -> [NSTextField] in
        if let label = child as? NSTextField { return [label] }
        return allLabels(in: child)
    }
}

func makeThumbnail(_ title: String, _ color: NSColor) -> NSImage {
    let image = NSImage(size: NSSize(width: 640, height: 400), flipped: false) { rect in
        let gradient = NSGradient(starting: color, ending: NSColor(calibratedWhite: 0.12, alpha: 1))
        gradient?.draw(in: rect, angle: -90)
        NSColor(calibratedWhite: 1, alpha: 0.10).setFill()
        NSBezierPath(roundedRect: NSRect(x: 30, y: 250, width: 580, height: 26), xRadius: 6, yRadius: 6).fill()
        NSBezierPath(roundedRect: NSRect(x: 30, y: 40, width: 580, height: 190), xRadius: 10, yRadius: 10).fill()
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 40, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.9)
        ])
        text.draw(at: NSPoint(x: 50, y: 180))
        return true
    }
    return image
}

func fixture(_ count: Int, pid: pid_t) -> [SwitchWindow] {
    (0..<count).map { index in
        let appNames = ["Finder", "Safari", "Заметки", "Telegram", "Visual Studio Code"]
        let titles = ["Документы — \(index)", "Страница \(index)", "Заметка №\(index)",
                      "Чат с командой \(index)", "проект-\(index).swift"]
        return SwitchWindow(id: CGWindowID(index + 1), pid: pid, appName: appNames[index % appNames.count],
                            title: titles[index % titles.count], minimized: index % 7 == 6,
                            frame: CGRect(x: 100 + index * 12, y: 100, width: 1000, height: 640),
                            bundleID: "test.app")
    }
}

@main
struct SwitchPanelTests {
    @MainActor static func main() {
        L10n.current = .ru
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            guard let screen = NSScreen.screens.first else { print("SKIP • no screen"); exit(0) }
            let panel = SwitcherPanel()
            let pid = NSWorkspace.shared.runningApplications.first?.processIdentifier ?? ProcessInfo.processInfo.processIdentifier
            let available = screen.visibleFrame.size

            // 20 windows: one page, five columns, a fresh switcher shows the
            // next window selected rather than the front window.
            let twenty = fixture(20, pid: pid)
            let arrangement = SwitchLayout.arrange(count: twenty.count, available: available)!
            var images: [CGWindowID: NSImage] = [:]
            for (index, item) in twenty.enumerated() where index % 3 != 1 {
                let colors: [NSColor] = [.systemBlue, .systemTeal, .systemIndigo, .systemOrange]
                images[item.id] = makeThumbnail(item.displayTitle, colors[index % colors.count])
            }
            var chosen: [Int] = []
            panel.onChoose = { chosen.append($0) }
            panel.show(items: twenty, selected: 1, arrangement: arrangement,
                       images: images, screen: screen)
            check(panel.isVisible, "panel visible after show")
            check(!panel.isKeyWindow, "switcher does not become the key window")
            check(!NSApp.isActive, "switcher does not activate Finer")
            check(panel.level == .popUpMenu, "switcher level is above normal windows")
            let expected = NSRect(x: (screen.visibleFrame.midX - arrangement.grid.panelSize.width / 2).rounded(),
                                  y: (screen.visibleFrame.midY - arrangement.grid.panelSize.height / 2).rounded(),
                                  width: arrangement.grid.panelSize.width,
                                  height: arrangement.grid.panelSize.height)
            check(panel.frame == expected, "panel is centred in the visible frame")
            check(screen.visibleFrame.contains(panel.frame), "panel fits the visible frame")

            var tiles = allTiles(in: panel.contentView!)
            check(tiles.count == 20, "twenty tiles are on the page")
            check(tiles.filter(\.isSelected).map(\.index) == [1], "the next window is highlighted")
            let frames = arrangement.grid.frames(count: 20)
            for tile in tiles {
                check(tile.frame == frames[tile.index], "tile \(tile.index) uses the layout frame")
                check(tile.thumbnail != nil || tile.item.id % 3 == 2, "preloaded thumbnail is shown")
            }
            check(tiles[0].accessibilityLabel()?.contains("Finder") == true, "tile exposes an accessible label")
            check(tiles[0].accessibilityValue() as? String == nil, "unselected tile is not marked selected")
            check(tiles[1].accessibilityValue() as? String == "Выбрано", "selected tile is marked selected")
            check(panel.selectedWindow?.id == twenty[1].id, "selected window accessor")
            check(panel.pageIndex == 0, "first page")

            // Clicking a tile is wired to the global index.
            tiles[4].onChoose?(tiles[4].index)
            check(chosen == [4], "clicking a tile reports its global index")

            // Selection can move without rebuilding the page.
            panel.select(7)
            tiles = allTiles(in: panel.contentView!)
            check(tiles.filter(\.isSelected).map(\.index) == [7], "select highlights exactly one tile")
            check(panel.selectedWindow?.id == twenty[7].id, "select updates the selected window")
            panel.select(19)
            check(allTiles(in: panel.contentView!).filter(\.isSelected).map(\.index) == [19], "last tile selectable")
            panel.select(0)
            check(allTiles(in: panel.contentView!).filter(\.isSelected).map(\.index) == [0], "first tile selectable")
            check(allLabels(in: panel.contentView!).count == 1, "one footer label exists")

            // A thumbnail that arrives later replaces the placeholder.
            let late = makeThumbnail("Позднее превью", .systemPink)
            panel.setImage(late, for: twenty[1].id)
            let lateTile = allTiles(in: panel.contentView!).first { $0.index == 1 }!
            check(lateTile.thumbnail === late, "late thumbnail reaches the visible tile")

            if let folder = ProcessInfo.processInfo.environment["FINER_PREVIEW"] {
                panel.select(1)
                panel.displayIfNeeded()
                if let view = panel.contentView {
                    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let url = URL(fileURLWithPath: folder).appendingPathComponent("switcher-20.png")
                    try! rep.representation(using: .png, properties: [:])!.write(to: url)
                }
            }

            // Paging: 60 windows at this screen size need two pages. The page
            // is rebuilt with the right global slice and a page counter.
            let sixty = fixture(60, pid: pid)
            let paged = SwitchLayout.arrange(count: sixty.count, available: available)!
            check(paged.pages > 1, "sixty windows page")
            panel.show(items: sixty, selected: paged.grid.pageSize + 3, arrangement: paged,
                       images: [:], screen: screen)
            tiles = allTiles(in: panel.contentView!)
            let pageSize = paged.grid.pageSize
            check(panel.pageIndex == 1, "selected window opens its page")
            check(tiles.count == sixty.count - pageSize, "last page has the remaining tiles")
            check(tiles.first?.item.id == sixty[pageSize].id, "page starts at the right global index")
            check(tiles.first?.frame == paged.grid.frames(count: sixty.count - pageSize).first,
                  "last page is centred")
            check(allLabels(in: panel.contentView!).first?.stringValue.hasPrefix("2 /") == true,
                  "page counter names the current page")
            panel.select(0)
            tiles = allTiles(in: panel.contentView!)
            check(panel.pageIndex == 0 && tiles.count == pageSize, "moving back rebuilds the first page")
            check(tiles.allSatisfy { $0.thumbnail == nil }, "missing previews show placeholders")

            if let folder = ProcessInfo.processInfo.environment["FINER_PREVIEW"] {
                panel.select(pageSize + 3)
                panel.displayIfNeeded()
                if let view = panel.contentView {
                    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let url = URL(fileURLWithPath: folder).appendingPathComponent("switcher-60-page2.png")
                    try! rep.representation(using: .png, properties: [:])!.write(to: url)
                }
            }

            // Without Screen Recording the arrangement reserves a footer line
            // with the permission hint and still fits the visible frame.
            let hinted = SwitchLayout.arrange(count: 20, available: available, hint: SwitchLayout.previewHint)!
            panel.show(items: twenty, selected: 1, arrangement: hinted, images: [:], screen: screen)
            check(allLabels(in: panel.contentView!).first?.stringValue == SwitchLayout.previewHint,
                  "preview permission hint is shown")
            check(screen.visibleFrame.contains(panel.frame), "hinted panel fits the visible frame")
            if let folder = ProcessInfo.processInfo.environment["FINER_PREVIEW"] {
                panel.displayIfNeeded()
                if let view = panel.contentView {
                    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let url = URL(fileURLWithPath: folder).appendingPathComponent("switcher-hint.png")
                    try! rep.representation(using: .png, properties: [:])!.write(to: url)
                }
            }
            panel.dismiss()
            check(!panel.isVisible, "dismiss hides the panel")
            print("OK • Switcher panel layout, selection, paging, thumbnails and permission hint")
            exit(0)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            print("FAIL • timeout")
            exit(1)
        }
        app.run()
    }
}
