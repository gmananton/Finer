import AppKit

@main
struct PanelTest {
    @MainActor static func main() {
        L10n.current = .ru
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            let pasteboard = NSPasteboard.withUniqueName()
            let panel = PathPanel(pasteboard: pasteboard)
            let path = "/Users/demo/Документы/Проекты/Лето 2026"
            panel.place(NSRect(x: 200, y: 450, width: 574, height: Layout.height), inline: false)
            panel.display(path: path)
            panel.orderFrontRegardless()
            var submitted: String?
            var cancelled = false
            panel.onSubmit = { submitted = $0 }
            panel.onCancel = { cancelled = true }
            func snapshot(_ name: String) {
                guard let folder = ProcessInfo.processInfo.environment["FINER_PREVIEW"],
                      let view = panel.contentView else { return }
                panel.displayIfNeeded()
                let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: rep)
                let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
                try! rep.representation(using: .png, properties: [:])!.write(to: url)
            }
            func check(_ condition: Bool, _ why: String) {
                if !condition {
                    print("FAIL • " + why)
                    exit(1)
                }
            }
            snapshot("floating")
            let window = NSRect(x: 100, y: 100, width: 1021, height: 553)
            let target = Layout.inline(window: window, chrome: .standard, modern: true)!
            panel.place(target, inline: true)
            panel.appearance = NSAppearance(named: .aqua)
            snapshot("bar")
            panel.appearance = NSAppearance(named: .darkAqua)
            snapshot("dark")
            panel.appearance = NSAppearance(named: .aqua)
            check(!panel.hasShadow && panel.frame == target, "inline layout and shadow")
            for dx in stride(from: -100, through: 150, by: 5) {
                let next = target.offsetBy(dx: CGFloat(dx), dy: CGFloat(-dx))
                panel.place(next, inline: true)
                check(panel.frame == next, "no animation during drag")
            }
            panel.place(target, inline: true)
            check(!panel.isKeyWindow && !panel.editing, "display without grabbing keyboard focus")
            let buttons = panel.contentView!.subviews.compactMap { $0 as? NSButton }
            check(buttons.count == 2, "up and copy buttons")
            buttons[1].performClick(nil)
            check(pasteboard.string(forType: .string) == path, "copy full path to isolated pasteboard")
            buttons[0].performClick(nil)
            check(submitted == "..", "parent folder button")
            // focusAddress selects synchronously. Finish in the same run-loop
            // turn so physical keystrokes cannot replace the test selection.
            func checkEditor() {
                panel.focusAddress()
                guard let editor = panel.firstResponder as? NSTextView else {
                    print("FAIL • editor has no focus")
                    exit(1)
                }
                check(editor.string == path && editor.selectedRange.length == (path as NSString).length,
                      "selection on focus")
                snapshot("selected")
                check(editor.frame.height <= Layout.inlineHeight, "text fits inline height")
                editor.insertText("~/Downloads", replacementRange: editor.selectedRange())
                editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
                check(submitted == "~/Downloads", "Return submits edited address")
                panel.showError("Папка не найдена или нет доступа.")
                editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                check(cancelled, "Escape cancels")
                panel.dismiss()
                panel.orderFrontRegardless()
                panel.focusAddress()
                guard let again = panel.firstResponder as? NSTextView else { exit(1) }
                check(again.string == path, "restore after Escape")
                panel.dismiss()
                pasteboard.releaseGlobally()
                print("OK • AppKit buttons, isolated clipboard, focus, selection, editing, Return, Escape and restore")
                exit(0)
            }
            checkEditor()
        }
        app.run()
    }
}
