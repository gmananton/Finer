import Foundation
import CoreGraphics

@main
struct SwitchTests {
    static var checks = 0

    static func check(_ value: Bool, _ label: String) {
        guard value else { fatalError("Failed: \(label)") }
        checks += 1
    }

    static func window(_ id: CGWindowID, _ app: String = "App", _ title: String = "",
                       frame: CGRect = CGRect(x: 0, y: 0, width: 800, height: 500)) -> SwitchWindow {
        SwitchWindow(id: id, pid: 1, appName: app, title: title, minimized: false, frame: frame, bundleID: "test")
    }

    static func framesValid(_ arrangement: SwitchArrangement, pageCount: Int, label: String) {
        let grid = arrangement.grid
        let size = grid.panelSize
        let frames = grid.frames(count: pageCount)
        check(frames.count == pageCount, "\(label): frame count")
        for (i, frame) in frames.enumerated() {
            check(abs(frame.width - grid.tileWidth) < 0.01 && abs(frame.height - grid.tileHeight) < 0.01,
                  "\(label): tile \(i) size")
            check(frame.minX >= grid.padding - 0.01 && frame.maxX <= size.width - grid.padding + 0.01,
                  "\(label): tile \(i) horizontal bounds")
            check(frame.minY >= grid.padding + (grid.footer > 0 ? SwitchLayout.footerGap + grid.footer : 0) - 0.01,
                  "\(label): tile \(i) above footer")
            check(frame.maxY <= size.height - grid.padding + 0.01, "\(label): tile \(i) vertical bounds")
            for j in 0..<i {
                check(!frame.intersects(frames[j]), "\(label): tiles \(j) and \(i) do not overlap")
            }
        }
    }

    static func main() {
        L10n.current = .ru
        check(SwitchText.singleLine("  Hello \n world\tagain  ") == "Hello world again", "title whitespace")
        check(SwitchText.singleLine("", fallback: "App") == "App", "empty title fallback")
        check(window(1, "Finder", "Docs").displayTitle == "Docs", "window title")
        check(window(1, "Finder", "").displayTitle == "Finder", "title falls back to app")

        let a = window(10, "A", "A1")
        let b = window(20, "B", "B1")
        let c = window(30, "C", "C1")
        check(SwitchOrder.ordered([a, b, c], mru: [20, 30]).map(\.id) == [20, 30, 10], "MRU then unseen windows")
        check(SwitchOrder.ordered([a, b, c], mru: [30, 99, 30]).map(\.id) == [30, 10, 20], "unknown and duplicate MRU ids")
        check(SwitchOrder.ordered([a, a, b], mru: []).map(\.id) == [10, 20], "duplicate inventory entries")
        check(SwitchOrder.merge(mru: [20, 99], with: [a, b, c]) == [20, 10, 30], "merge keeps order and adds new")
        check(SwitchOrder.merge(mru: [20, 30], with: [a, b]) == [20, 10], "merge drops closed windows")
        check(SwitchOrder.touch(30, in: [10, 20, 30]) == [30, 10, 20], "touch moves to front")
        check(SwitchOrder.touch(40, in: [10, 20]) == [40, 10, 20], "touch inserts new")

        let dormant = SwitchWindowCache.merge(known: [a, b, c], fresh: [b, c], alive: [10: 1, 20: 1, 30: 1])
        check(dormant.map(\.id) == [20, 30, 10], "dormant windows survive a Space switch")
        check(SwitchWindowCache.merge(known: [a, b], fresh: [b], alive: [10: 99]).map(\.id) == [20],
              "cached window must keep its owner pid")
        check(SwitchWindowCache.merge(known: [a, b], fresh: [b], alive: [20: 1]).map(\.id) == [20],
              "closed windows are pruned")
        let freshNew = window(40, "D", "D1")
        check(SwitchWindowCache.merge(known: [a, b], fresh: [b, freshNew], alive: [10: 1, 20: 1, 40: 1]).map(\.id) == [20, 40, 10],
              "fresh windows come first and dormant windows follow")

        check(SwitchSelection.initial(count: 5, current: 0, reverse: false) == 1, "forward from current")
        check(SwitchSelection.initial(count: 5, current: 0, reverse: true) == 4, "reverse wraps to last")
        check(SwitchSelection.initial(count: 5, current: 3, reverse: false) == 4, "forward from middle")
        check(SwitchSelection.initial(count: 5, current: 3, reverse: true) == 2, "reverse from middle")
        check(SwitchSelection.initial(count: 5, current: nil, reverse: false) == 0, "no current forward")
        check(SwitchSelection.initial(count: 5, current: nil, reverse: true) == 4, "no current reverse")
        check(SwitchSelection.initial(count: 1, current: 0, reverse: true) == 0, "single window")
        check(SwitchSelection.initial(count: 0, current: nil, reverse: false) == 0, "empty selection")
        check(SwitchSelection.step(4, by: 1, count: 5) == 0, "step wraps forward")
        check(SwitchSelection.step(0, by: -1, count: 5) == 4, "step wraps backward")
        check(SwitchSelection.step(0, by: 0, count: 3) == 0, "step zero")

        let fullScreen = CGSize(width: 1920, height: 1050)
        let single = SwitchLayout.arrange(count: 1, available: fullScreen)!
        check(single.grid.columns == 1 && single.grid.rows == 1 && single.pages == 1, "one window grid")
        check(single.grid.tileWidth == 300, "one window uses the large tile")
        check(single.footer(page: 0) == nil, "no footer without a hint or pages")
        framesValid(single, pageCount: 1, label: "one window")

        let one = SwitchLayout.arrange(count: 1, available: fullScreen, hint: SwitchLayout.previewHint)!
        check(one.needsFooter && one.footer(page: 0) == SwitchLayout.previewHint, "preview hint footer")
        check(one.grid.panelSize.height <= fullScreen.height, "hint panel fits the screen")
        framesValid(one, pageCount: 1, label: "one window with hint")

        let twenty = SwitchLayout.arrange(count: 20, available: fullScreen)!
        check(twenty.grid.columns == 5 && twenty.grid.rows == 4 && twenty.pages == 1, "twenty windows grid")
        check(twenty.grid.tileWidth > SwitchLayout.minTileWidth, "twenty windows have a readable tile")
        check(twenty.grid.panelSize.width <= fullScreen.width - 2 * SwitchLayout.screenMargin + 0.01,
              "twenty windows panel width")
        check(twenty.grid.panelSize.height <= fullScreen.height - 2 * SwitchLayout.screenMargin + 0.01,
              "twenty windows panel height")
        framesValid(twenty, pageCount: 20, label: "twenty windows")

        let secondary = SwitchLayout.arrange(count: 20, available: CGSize(width: 1312, height: 823.5))!
        check(secondary.grid.columns == 5 && secondary.pages == 1
              && secondary.grid.tileWidth >= SwitchLayout.minTileWidth,
              "twenty windows on the second screen")
        check(secondary.grid.panelSize.width <= 1312 - 2 * SwitchLayout.screenMargin + 0.01,
              "second screen panel width")
        framesValid(secondary, pageCount: 20, label: "second screen")

        let small = SwitchLayout.arrange(count: 10, available: CGSize(width: 1024, height: 768))!
        check(small.grid.pageSize >= 10 && small.grid.tileWidth >= SwitchLayout.minTileWidth,
              "ten windows on a small screen")
        framesValid(small, pageCount: 10, label: "small screen")

        for count in 1...80 {
            let arrangement = SwitchLayout.arrange(count: count, available: fullScreen)!
            check(arrangement.grid.panelSize.width <= fullScreen.width, "count \(count): fits width")
            check(arrangement.grid.panelSize.height <= fullScreen.height, "count \(count): fits height")
            check(arrangement.pages == Int(ceil(Double(count) / Double(arrangement.grid.pageSize))),
                  "count \(count): page count")
            check(arrangement.grid.pageSize >= 1, "count \(count): page capacity")
            let shown = min(count, arrangement.grid.pageSize)
            framesValid(arrangement, pageCount: shown, label: "count \(count)")
            if arrangement.pages > 1 {
                check(arrangement.footer(page: 0)?.hasSuffix("/ \(arrangement.pages)") == true,
                      "count \(count): page footer")
            }
        }

        let firstPage = SwitchLayout.arrange(count: 60, available: fullScreen)!
        check(firstPage.pages > 1 && firstPage.footer(page: 0)?.hasPrefix("1 / \(firstPage.pages)") == true,
              "first page footer")
        check(firstPage.footer(page: firstPage.pages - 1)?.hasPrefix("\(firstPage.pages) / \(firstPage.pages)") == true,
              "last page footer")
        let firstFrames = firstPage.grid.frames(count: min(60, firstPage.grid.pageSize))
        check(firstFrames.count == min(60, firstPage.grid.pageSize), "page frame count")

        let every = SwitchLayout.arrange(count: 20, available: fullScreen, hint: SwitchLayout.previewHint)!
        check(every.grid.panelSize.height <= fullScreen.height - 2 * SwitchLayout.screenMargin + 0.01,
              "hint footer with twenty windows")
        check(every.needsFooter && every.footer(page: 0) == SwitchLayout.previewHint, "hint footer text")

        print("OK · \(checks) window order, selection, layout and paging checks")
    }
}
