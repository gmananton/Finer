import AppKit
import ApplicationServices
import CoreGraphics

final class TestTarget: NSObject {
    let win = NSWindow(contentRect: NSRect(x: 130, y: 180, width: 404, height: 79),
                       styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let body = NSView(frame: NSRect(x: 0, y: 0, width: 404, height: 79))
    let pair = ConflictPanel()
    let button = NSButton()
    let label = NSTextField(labelWithString: "Тестовое окно без операций с файлами")
    var activated: [String] = []
    var monitor: Any?
    var choices: [ConflictChoice] = []

    @objc func pressed(_ sender: NSButton) {
        activated.append(sender.title)
        // Simulate Finder advancing to the next conflicting name in the same window.
        label.stringValue = "Тестовый объект №\(activated.count + 1)"
    }

    func setup() {
        win.title = "Finer · Тест"
        win.isReleasedWhenClosed = false
        // Finder's 404 × 111 pt conflict window exposes both its prompt and
        // buttons under AXScrollArea even when the content fits the window.
        let scroll = NSScrollView(frame: win.contentView!.bounds)
        scroll.borderType = .noBorder
        scroll.documentView = body
        win.contentView!.addSubview(scroll)
        label.frame.origin = NSPoint(x: 22, y: 50)
        body.addSubview(label)
        for (i, title) in ["Оставить оба","Остановить","Заменить"].enumerated() {
            let item = i == 0 ? button : NSButton()
            item.title = title
            item.bezelStyle = .rounded
            item.controlSize = .small
            item.frame = CGRect(x: [110.5, 212, 306][i], y: 12, width: i == 0 ? 93.5 : 86, height: 20)
            item.target = self
            item.action = #selector(pressed(_:))
            body.addSubview(item)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.button.title = event.modifierFlags.contains(.option) ? "Пропустить" : "Оставить оба"
            return event
        }
        win.alphaValue = 0.1
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func checkPanel(_ dialog: ConflictDialog) {
        precondition(!dialog.row.extraOnly)
        pair.onChoice = { [weak self] choice in self?.choices.append(choice) }
        pair.display(dialog)
        let buttons = pair.contentView!.subviews.compactMap { $0 as? NSButton }
        precondition(buttons.map(\.title) == ["Оставить оба","Пропустить"])
        for item in buttons {
            let standard = NSButton(title: item.title, target: nil, action: nil)
            standard.controlSize = .small
            let text = NSAttributedString(string: item.title, attributes: [.font: item.font!])
            precondition(abs(text.size().width - standard.attributedTitle.size().width) < 0.1)
            precondition(item.font == NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small)))
        }
        print("OK • Both labels match the small AppKit button font and title width")
        precondition(!buttons[0].frame.intersects(buttons[1].frame))
        precondition(pair.frame.maxX < win.frame.minX + 210)
        if let folder = ProcessInfo.processInfo.environment["FINER_PREVIEW"], let view = pair.contentView {
            pair.appearance = NSAppearance(named: .darkAqua)
            pair.displayIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = URL(fileURLWithPath: folder).appendingPathComponent("choices.png")
            try! rep.representation(using: .png, properties: [:])!.write(to: url)
            if let data = MenuIcon.make().tiffRepresentation,
               let rep = NSBitmapImageRep(data: data) {
                try! rep.representation(using: .png, properties: [:])!.write(to: url.deletingLastPathComponent().appendingPathComponent("tray.png"))
            }
        }
        buttons[0].performClick(nil)
        buttons[1].performClick(nil)
        precondition(choices == [.keep, .skip])
        pair.orderOut(nil)
        print("OK • Both Finer buttons leave the two native controls unobstructed")
    }

    // Test layout and prompt identity independently of WindowServer's AX focus.
    // A locked login session cannot give the test application keyboard focus.
    func checkPromptChange() {
        let height = NSScreen.screens.first!.frame.height
        let bounds = Layout.cocoaFrame(win.frame, primaryHeight: height)
        let controls = body.subviews.compactMap { view -> ConflictControl? in
            guard let item = view as? NSButton else { return nil }
            let rect = win.convertToScreen(body.convert(item.frame, to: nil))
            return ConflictControl(title: item.title, frame: Layout.cocoaFrame(rect, primaryHeight: height))
        }
        let row = ConflictRow.match(dialog: bounds, buttons: controls, reserved: [])!
        let ownProcess = AXUIElementCreateApplication(getpid())
        func prompt(_ name: String) -> ConflictDialog {
            ConflictDialog(pid: getpid(), root: ownProcess, button: ownProcess, row: row,
                           message: [name], dialogBounds: bounds, originalWidth: controls[row.index].frame.width, stopButton: nil)
        }
        let first = prompt("Файл 1.png")
        precondition(first.samePrompt(as: prompt("Файл 1.png")))
        precondition(!first.samePrompt(as: prompt("Файл 2.png")))
        precondition(!first.choose(.keep, cancelled: { true }))
        print("OK • Different file name in the same window invalidates the first prompt")
        checkPanel(first)
    }

    func run() {
        let suite = "Finer.UI." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        store.set(true, forKey: "askedAX")
        store.set("ru", forKey: "language")
        let app = App(defaults: store)
        let menu = NSMenu()
        let icon = MenuIcon.make()
        precondition(icon.isTemplate && icon.accessibilityDescription == "Finer")
        precondition(icon.size == NSSize(width: 18, height: 18))
        app.menuNeedsUpdate(menu)
        precondition(menu.items.first?.attributedTitle?.string == "Finer   Make Finder finer.")
        precondition(menu.items.last?.title == "Завершить Finer")
        print("OK • Finer menu name, tagline and template icon")
        let names = ["Строка пути", "Размер выделенных файлов", "Четыре кнопки при совпадении",
                     "Переключение окон по ⌘Tab", "Удаление по Delete и ⇧Delete"]
        var current = 31
        // Gray code exercises one control at a time in every combination.
        let sequence = (0...32).map { 31 ^ (($0 % 32) ^ (($0 % 32) >> 1)) }
        let trusted = ConflictController.trusted
        let screenRecording = CGPreflightScreenCaptureAccess()
        for value in sequence {
            app.menuNeedsUpdate(menu)
            if current != value {
                let index = (current ^ value).trailingZeroBitCount
                let entry = menu.item(withTitle: names[index])!
                _ = app.perform(entry.action!, with: entry)
                current = value
                app.menuNeedsUpdate(menu)
            }
            for (i, name) in names.enumerated() {
                let entry = menu.item(withTitle: name)!
                let enabled = value & (1 << i) != 0
                let blocked = i >= 2 && enabled && !trusted
                let expected: NSControl.StateValue = blocked ? .mixed : (enabled ? .on : .off)
                precondition(entry.isEnabled && entry.state == expected)
                if i == 2 {
                    precondition((menu.item(withTitle: "Нет доступа к кнопкам Finder…") != nil) == blocked)
                }
                if i == 3 {
                    precondition((menu.item(withTitle: "Нет доступа к переключению окон…") != nil) == blocked)
                    let previewBlocked = enabled && trusted && !screenRecording
                    precondition((menu.item(withTitle: "Нет доступа к превью окон…") != nil) == previewBlocked)
                }
                if i == 4 {
                    precondition((menu.item(withTitle: "Нет доступа к удалению по клавише…") != nil) == blocked)
                    precondition(menu.item(withTitle: "Пункт «Создать» в Finder…")?.isEnabled == true)
                }
            }
        }
        app.menuNeedsUpdate(menu)
        let languageMenu = menu.item(withTitle: "Язык")?.submenu
        let languageNames = ["Русский", "English", "Deutsch", "Français", "Español", "Português", "日本語", "简体中文"]
        precondition(languageMenu != nil)
        precondition(languageMenu!.item(withTitle: "Как в системе") != nil)
        for name in languageNames {
            precondition(languageMenu!.item(withTitle: name) != nil)
        }
        precondition(languageMenu!.item(withTitle: "Русский")?.state == .on)
        let english = languageMenu!.item(withTitle: "English")!
        _ = app.perform(english.action!, with: english)
        app.menuNeedsUpdate(menu)
        precondition(menu.item(withTitle: "Path bar") != nil)
        precondition(menu.item(withTitle: "Delete and ⇧Delete in Finder") != nil)
        precondition(menu.item(withTitle: "Create menu in Finder…") != nil)
        precondition(menu.items.last?.title == "Quit Finer")
        precondition(store.string(forKey: "language") == "en")
        let englishMenu = menu.item(withTitle: "Language")!.submenu!
        precondition(englishMenu.item(withTitle: "English")?.state == .on)
        let russian = englishMenu.item(withTitle: "Русский")!
        _ = app.perform(russian.action!, with: russian)
        app.menuNeedsUpdate(menu)
        precondition(store.string(forKey: "language") == "ru")
        precondition(menu.item(withTitle: "Строка пути") != nil)
        print("OK • Language menu switches all menu labels and the language preference")
        store.removePersistentDomain(forName: suite)
        print("OK • All 32 combinations of the five menu checkmarks")
        setup()
        checkPromptChange()
        if (CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool == true {
            print("SKIP • AX integration requires an unlocked desktop, rerun --ui after unlocking")
            win.close()
            exit(0)
        }
        DispatchQueue.global().asyncAfter(deadline: .now()+0.25) {
            var ready: ConflictDialog?
            for _ in 0..<18 {
                if let value = ConflictDialog.focused(pid: getpid()) { ready = value; break }
                Thread.sleep(forTimeInterval: 0.06)
            }
            guard let dialog = ready else {
                print("FAIL • no local AX window")
                exit(1)
            }
            var raw: CFTypeRef?
            AXUIElementCopyAttributeValue(dialog.root, kAXChildrenAttribute as CFString, &raw)
            let roles = (raw as? [AXUIElement] ?? []).compactMap { item -> String? in
                var name: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXRoleAttribute as CFString, &name)
                return name as? String
            }
            precondition(roles.contains(kAXScrollAreaRole))
            precondition(dialog.message.contains("Тестовое окно без операций с файлами"))
            precondition(!dialog.row.extraOnly && dialog.row.current == .keep)
            precondition(dialog.stopButton != nil)
            print("OK • Found prompt and buttons inside Finder-style AXScrollArea")
            guard !dialog.cancelCopy(cancelled: { true }) else { exit(2) }
            let stop = dialog.cancelCopy(cancelled: { false })
            Thread.sleep(forTimeInterval: 0.15)
            guard !dialog.cancelCopy(cancelled: { false }),
                  let afterStop = ConflictDialog.focused(pid: getpid()) else { exit(3) }
            guard !afterStop.choose(.keep, cancelled: { true }) else { exit(2) }
            let keep = afterStop.choose(.keep, cancelled: { false })
            Thread.sleep(forTimeInterval: 0.15)
            guard !afterStop.choose(.keep, cancelled: { false }),
                  let next = ConflictDialog.focused(pid: getpid()) else { exit(3) }
            let skip = next.choose(.skip, cancelled: { false })
            DispatchQueue.main.asyncAfter(deadline: .now()+0.12) {
                print("AX test • stop", stop, "keep", keep, "skip", skip, "delivered actions", self.activated)
                self.win.close()
                exit(stop && keep && skip && self.activated == ["Остановить", "Оставить оба", "Пропустить"] ? 0 : 1)
            }
        }
    }
}

@main
struct InterfaceTest {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        L10n.current = .ru
        let test = TestTarget()
        DispatchQueue.main.async { test.run() }
        DispatchQueue.main.asyncAfter(deadline: .now()+6) { print("FAIL • timeout"); exit(1) }
        app.run()
    }
}
