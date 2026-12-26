import AppKit
import CoreGraphics
import ServiceManagement

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let tagline = "Make Finder finer."
    private let queue = DispatchQueue(label: "Finer.Finder", qos: .userInitiated)
    private let defaults: UserDefaults
    private let features: Features
    private let conflicts = ConflictController()
    private let switcher = Switcher()
    private let sizes = SizeController()
    private let panel = PathPanel()
    private let follower = WindowFollower()
    private let shortcut = Shortcut()
    private lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var frame: FinderFrame?
    private var chrome: FinderChrome?
    private var isInline = false
    private var movingDivider = false
    private var optionHeldAt: TimeInterval?
    private let modern = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
    private var location: FinderLocation?
    private var inFlight = false
    private var navigating = false
    private var allowed = false
    private var checking = false
    private var focusRequested = false
    private var suspended = false
    private var systemInactive = false
    private var generation = 0
    private var lastRead = TimeInterval.zero
    private var feedback = "Подключение к Finder…"
    private lazy var edge = (defaults.object(forKey: "placementV3") as? Int)
        .flatMap(Edge.init(rawValue:)) ?? .pathBar
    private var shortcutOnly: Bool { defaults.bool(forKey: "shortcutOnly") }
    private var finder: NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front?.bundleIdentifier == Finder.bundleID ? front : nil
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.features = Features(store: defaults)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = MenuIcon.make()
        status.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        status.button?.toolTip = "Finer"
        sizes.onStatus = { [weak self] value, description in
            guard let button = self?.status.button else { return }
            button.imagePosition = value.isEmpty ? .imageOnly : .imageLeading
            button.title = value.isEmpty ? "" : " " + value
            button.toolTip = description.isEmpty ? "Finer" : "Finer  ·  " + description
        }
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        status.menu = menu

        panel.onSubmit = { [weak self] value in self?.open(value) }
        panel.onCancel = { [weak self] in self?.cancel() }
        follower.onBegin = { [weak self] mouse in
            // Finder only reports the new sidebar width after releasing its divider.
            guard let self, let rect = self.frame?.rect, let chrome = self.chrome,
                  chrome.sidebar > 0, rect.contains(mouse),
                  abs(mouse.x - rect.minX - chrome.sidebar) <= 6 else { return }
            self.movingDivider = true
            if self.features.size { self.sizes.stop() }
            self.revealFinderIfNeeded()
        }
        follower.onFrame = { [weak self] current in
            guard let self, self.frame?.number == current.number, self.frame != current else { return }
            self.frame = current
            self.position()
        }
        follower.onEnd = { [weak self] in
            self?.lastRead = 0
            self?.tick()
        }
        shortcut.onPress = { [weak self] in self?.edit() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            center.addObserver(self, selector: #selector(contextChanged), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(systemWake), name: name, object: nil)
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(systemSleep), name: name, object: nil)
        }
        requestAccessPermissionIfNeeded()
        if features.switcher { requestScreenPermissionIfNeeded() }
        applySwitcherState()
        if features.needsAutomation {
            if features.conflicts { contextChanged() }
            checkPermission()
        }
        else if features.conflicts { contextChanged() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !features.everything { status.button?.performClick(nil) }
        else if allowed || !features.needsAutomation { showFinder() } else { checkPermission() }
        return false
    }

    @objc private func checkPermission() {
        guard !checking else { return }
        checking = true
        feedback = "Подключение к Finder…"
        queue.async {
            let code = Finder.access(prompt: true)
            DispatchQueue.main.async {
                self.checking = false
                self.allowed = code == 0
                self.feedback = self.allowed ? "Откройте окно Finder" : "Нет доступа к Finder (\(code))"
                guard self.features.any else { return }
                self.contextChanged()
                if !self.allowed && self.features.needsAutomation { self.explainPermission() }
            }
        }
    }

    private func buildStamp() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let modified = try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey])
        let stamp = modified?.contentModificationDate?.timeIntervalSince1970 ?? 0
        return "\(version)-\(stamp)"
    }

    private func requestAccessPermissionIfNeeded(explicit: Bool = false) {
        #if !FINER_TEST
        guard features.needsAccessibility else { return }
        switch features.accessPrompt(trusted: ConflictController.trusted,
                                     build: buildStamp(), explicit: explicit) {
        case .none: break
        case .firstRun: ConflictController.requestAccess()
        case .reconnect: explainAccessibility()
        }
        #endif
    }

    @objc private func explainAccessibility() {
        guard features.needsAccessibility, !ConflictController.trusted else { return }
        let alert = NSAlert()
        if features.switcher && features.conflicts {
            alert.messageText = "Для переключения окон и кнопок нужен универсальный доступ"
        } else if features.switcher {
            alert.messageText = "Для переключения окон нужен универсальный доступ"
        } else {
            alert.messageText = "Для четырёх кнопок нужен универсальный доступ"
        }
        let modern = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
        if modern {
            alert.informativeText = """
            macOS не разрешает этой копии Finer управлять окнами и кнопками других программ. Откройте «Конфиденциальность и безопасность» → «Управление устройством и доступ к данным» и включите переключатель Finer.

            После обновления Finer в списке может остаться разрешение прежней сборки. Если включённый переключатель не действует, выберите строку Finer и нажмите «Удалить». Затем снова откройте этот пункт меню Finer и нажмите «Открыть настройки»: macOS запросит доступ заново — включите Finer в списке.
            """
        } else {
            alert.informativeText = """
            macOS не разрешает этой копии Finer управлять окнами и кнопками других программ. Включите Finer в разделе «Конфиденциальность и безопасность» → «Универсальный доступ».

            Если доступ уже включён, удалите старую запись Finer или Findelier кнопкой «−» и добавьте текущую копию через «+». Чтобы найти её, скопируйте путь кнопкой ниже. В окне выбора нажмите ⇧⌘G, затем ⌘V и Return.
            """
        }
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Скопировать путь и открыть настройки")
        alert.addButton(withTitle: "Позже")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: accessSettings()
        case .alertSecondButtonReturn:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Bundle.main.bundlePath, forType: .string)
            accessSettings()
        default: break
        }
    }

    @objc private func accessSettings() {
        ConflictController.requestAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func requestScreenPermissionIfNeeded(explicit: Bool = false) {
        #if !FINER_TEST
        guard features.switcher else { return }
        guard features.shouldRequestScreenAccess(trusted: CGPreflightScreenCaptureAccess(),
                                                 build: buildStamp(), explicit: explicit) else { return }
        _ = SystemWindows.requestScreenCapture()
        #endif
    }

    @objc private func explainScreenAccess() {
        guard features.switcher, !CGPreflightScreenCaptureAccess() else { return }
        let alert = NSAlert()
        alert.messageText = "Для превью окон нужно разрешение на запись экрана"
        alert.informativeText = """
        Finer показывает миниатюры окон в переключателе по ⌘Tab. Для этого включите Finer в разделе «Конфиденциальность и безопасность» → «Запись экрана и системного звука». Если macOS попросит завершить Finer после включения, согласитесь и откройте его снова.

        После обновления Finer в списке может остаться запись прежней сборки. Если превью не появляются, выберите строку Finer и нажмите «Удалить», затем перезапустите Finer и разрешите запись экрана заново.
        """
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Позже")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func explainPermission() {
        let alert = NSAlert()
        alert.messageText = "Разрешите Finer управлять Finder"
        alert.informativeText = "В разделе «Конфиденциальность и безопасность» → «Автоматизация» включите Finder для Finer. Затем нажмите на значок с улыбкой-ползунком в строке меню и выберите «Подключить Finder»."
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Позже")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showFinder() {
        suspended = false
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: Finder.bundleID).first,
           FinderFrame.front(pid: app.processIdentifier) != nil {
            app.activate(options: [])
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true))
        }
        contextChanged()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.finder != nil, self.location == nil, !self.inFlight else { return }
            self.contextChanged()
        }
    }

    @objc private func stop() {
        timer?.invalidate()
        timer = nil
        conflicts.stop()
        reset()
    }

    @objc private func systemSleep() {
        systemInactive = true
        applySwitcherState()
        stop()
    }

    @objc private func systemWake() {
        systemInactive = false
        applySwitcherState()
        contextChanged()
    }

    private func applySwitcherState() {
        #if FINER_TEST
        return // Never install an event tap or prompt during the menu test.
        #else
        switcher.setEnabled(features.switcher && !suspended && !systemInactive)
        #endif
    }

    @objc private func contextChanged() {
        stop()
        guard !suspended, features.conflicts || (allowed && features.needsAutomation) else { return }
        guard finder != nil else {
            // During cold launch, the activation notification can precede
            // NSWorkspace's update of frontmostApplication.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.timer == nil, self.finder != nil else { return }
                self.contextChanged()
            }
            return
        }
        let poll = Timer(timeInterval: 0.13, target: self, selector: #selector(tick),
                         userInfo: nil, repeats: true)
        poll.tolerance = 0.015
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
        tick()
    }

    private func reset() {
        generation += 1
        sizes.stop()
        follower.detach()
        shortcut.setEnabled(false)
        panel.dismiss()
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        optionHeldAt = nil
        isInline = false
        movingDivider = false
        chrome = nil
        frame = nil
        location = nil
        focusRequested = false
        lastRead = 0
    }

    @objc private func tick() {
        guard let app = finder, !suspended, features.any else {
            stop()
            return
        }
        if features.conflicts { conflicts.poll(pid: app.processIdentifier) }
        guard allowed, features.needsAutomation, !conflicts.visible else {
            if frame != nil { reset() }
            return
        }
        guard let current = FinderFrame.front(pid: app.processIdentifier) else {
            if frame != nil { reset() }
            feedback = "Откройте окно Finder"
            return
        }
        if current.number != frame?.number {
            reset()
        }
        if frame != current {
            frame = current
            position()
        }
        follower.attach(pid: app.processIdentifier, number: current.number)
        revealFinderIfNeeded()
        let now = ProcessInfo.processInfo.systemUptime
        guard !follower.isTracking || focusRequested else { return }
        guard !navigating, !inFlight, now - lastRead >= 0.25 || focusRequested else { return }
        lastRead = now
        let token = generation
        let includePath = features.path
        inFlight = true
        queue.async {
            let result = Result { try Finder.snapshot(matching: current, includePath: includePath) }
            DispatchQueue.main.async {
                self.inFlight = false
                guard token == self.generation, self.finder != nil, !self.navigating else { return }
                guard !self.follower.isTracking || self.focusRequested else { return }
                self.accept(result)
            }
        }
    }

    private func accept(_ result: Result<FinderSnapshot?, Error>) {
        switch result {
        case .success(let snapshot):
            guard let snapshot else {
                feedback = "Выберите окно папки в Finder"
                location = nil
                focusRequested = false
                shortcut.setEnabled(false)
                if panel.isVisible { panel.dismiss() }
                sizes.stop()
                return
            }
            let value = snapshot.location
            let changed = value != location
            location = value
            movingDivider = false
            if chrome != snapshot.chrome {
                chrome = snapshot.chrome
                position()
            }
            if features.size, let target = sizeWindow {
                sizes.poll(target)
            }
            feedback = "Подключено к Finder"
            guard features.path else { return }
            revealFinderIfNeeded()
            if changed {
                if panel.editing { panel.dismiss() }
                panel.display(path: value.path)
            }
            if edge == .pathBar && !snapshot.chrome.hasPathBar {
                feedback = "В Finder включите строку пути (⌥⌘P)"
            } else {
                feedback = edge.inWindow && !isInline ? "Недостаточно места в окне" : "Подключено к Finder"
            }
            shortcut.setEnabled(!defaults.bool(forKey: "disableShortcut"))
            if focusRequested {
                revealFinderIfNeeded()
                focusRequested = false
                panel.focusAddress()
            } else if !panel.isVisible && (!shortcutOnly || !shortcut.enabled) {
                panel.orderFrontRegardless()
            }
        case .failure(let error):
            feedback = error.localizedDescription
            if (error as? FinderFailure)?.accessDenied == true {
                allowed = false
                contextChanged()
            } else {
                shortcut.setEnabled(false)
                panel.dismiss()
                sizes.stop()
                location = nil
            }
        }
    }

    private var sizeWindow: SizeWindow? {
        guard let rect = frame?.rect, let chrome, let location else { return nil }
        return SizeWindow(id: location.id, bounds: rect, sidebar: chrome.sidebar,
                          statusVisible: chrome.hasStatusBar)
    }

    private func position() {
        guard let rect = frame?.rect, let chrome else { return }
        if features.size, !movingDivider, let target = sizeWindow { sizes.move(to: target) }
        guard features.path else { return }
        if let target = Layout.inline(window: rect, chrome: chrome, modern: modern, edge: edge) {
            isInline = true
            panel.messageAbove = edge == .pathBar
            panel.place(target, inline: true)
            return
        }
        isInline = false
        panel.messageAbove = false
        guard let screen = NSScreen.screens.max(by: {
            $0.frame.intersection(rect).area < $1.frame.intersection(rect).area
        }) else { return }
        let target = Layout.position(window: rect, screen: screen.visibleFrame, edge: edge, chrome: chrome)
        panel.place(target, inline: false)
    }

    // Holding Option briefly restores Finder's path bar or captions without
    // switching modes. A quick Option-D never flashes the address field.
    private func revealFinderIfNeeded() {
        let now = ProcessInfo.processInfo.systemUptime
        if isInline && !panel.editing && !focusRequested && NSEvent.modifierFlags.contains(.option) {
            if optionHeldAt == nil { optionHeldAt = now }
        } else {
            optionHeldAt = nil
        }
        let reveal = movingDivider || (optionHeldAt.map { now - $0 >= 0.32 } ?? false)
        if panel.ignoresMouseEvents != reveal {
            panel.ignoresMouseEvents = reveal
            panel.alphaValue = reveal ? 0 : 1
        }
    }

    private func edit() {
        guard features.path, finder != nil, !suspended, allowed else { return }
        focusRequested = true
        tick()
    }

    private func cancel() {
        focusRequested = false
        // Ordering out a non-activating panel returns keyboard focus to Finder.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.panel.dismiss()
            if self.features.path && self.location != nil && (!self.shortcutOnly || !self.shortcut.enabled) && self.finder != nil {
                self.panel.orderFrontRegardless()
            }
        }
    }

    private func open(_ input: String) {
        guard features.path, !navigating, let source = location, finder != nil else { return }
        let token = generation
        navigating = true
        queue.async {
            let result = Result {
                let url = try FolderPath.directory(input, relativeTo: source.path)
                try Finder.navigate(to: url, from: source)
            }
            DispatchQueue.main.async {
                self.navigating = false
                guard token == self.generation, self.finder != nil else { return }
                switch result {
                case .success:
                    self.panel.dismiss()
                    self.sizes.stop()
                    self.location = nil
                case .failure(let error):
                    self.panel.showError(error.localizedDescription)
                }
                self.lastRead = 0
                self.tick()
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        @discardableResult
        func item(_ title: String, _ action: Selector? = nil, checked: Bool = false,
                  in parent: NSMenu? = nil) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.isEnabled = action != nil
            entry.state = checked ? .on : .off
            (parent ?? menu).addItem(entry)
            return entry
        }
        let heading = item("Finer")
        if let source = NSApp.applicationIconImage?.copy() as? NSImage {
            source.size = NSSize(width: 26, height: 26)
            heading.image = source
        }
        let title = NSMutableAttributedString(string: "Finer", attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.labelColor
        ])
        title.append(NSAttributedString(string: "   " + Self.tagline, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor
        ]))
        heading.attributedTitle = title
        menu.addItem(.separator())
        item("Строка пути", #selector(togglePath), checked: features.path)
        item("Размер выделенных файлов", #selector(toggleSize), checked: features.size)
        let choices = item("Четыре кнопки при совпадении", #selector(toggleChoices), checked: features.conflicts)
        if features.conflicts && !ConflictController.trusted {
            choices.state = .mixed
            let access = item("Нет доступа к кнопкам Finder…", #selector(explainAccessibility))
            access.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        }
        let switching = item("Переключение окон по ⌘Tab", #selector(toggleSwitcher), checked: features.switcher)
        if features.switcher {
            if !ConflictController.trusted {
                switching.state = .mixed
                let access = item("Нет доступа к переключению окон…", #selector(explainAccessibility))
                access.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            } else if !CGPreflightScreenCaptureAccess() {
                let access = item("Нет доступа к превью окон…", #selector(explainScreenAccess))
                access.image = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: nil)
            }
        }
        if features.needsAutomation && !allowed {
            item(checking ? "Подключение к Finder…" : "Подключить Finder", #selector(checkPermission)).isEnabled = !checking
        }
        menu.addItem(.separator())
        if features.size && sizes.count > 0 {
            item(sizes.title)
            item(sizes.detail)
            item("Скопировать размер в байтах", #selector(copyBytes)).isEnabled = sizes.exactBytes != nil
            item("Пересчитать", #selector(refreshSize))
            menu.addItem(.separator())
        }
        if features.path {
            let settings = NSMenu()
            settings.autoenablesItems = false
            let parent = item("Настройки строки пути")
            parent.isEnabled = true
            parent.submenu = settings
            for (name, value) in [("Над строкой состояния", Edge.pathBar), ("Вместо подписей кнопок", .inside),
                                  ("Над окном", .above), ("Под окном", .below)] {
                item(name, #selector(chooseEdge(_:)), checked: edge == value && !shortcutOnly, in: settings).tag = value.rawValue
            }
            item("Показывать только по ⌥D", #selector(onlyOnDemand), checked: shortcutOnly, in: settings)
            settings.addItem(.separator())
            item("Выделять путь по ⌥D", #selector(toggleKey), checked: !defaults.bool(forKey: "disableShortcut"), in: settings)
            if allowed && finder != nil && feedback != "Подключено к Finder" {
                item(feedback, in: settings)
            }
        }
        item("Открыть Finder", #selector(showFinder))
        item(suspended ? "Возобновить" : "Приостановить", #selector(pause)).isEnabled = features.everything || suspended
        let login = SMAppService.mainApp.status
        item("Запускать при входе", #selector(toggleLogin)).state = login == .enabled ? .on : (login == .requiresApproval ? .mixed : .off)
        menu.addItem(.separator())
        item("Как пользоваться…", #selector(help))
        item("Завершить Finer", #selector(quit)).keyEquivalent = "q"
    }

    private func updateMonitoring() {
        #if FINER_TEST
        return // Never request permissions or interact with Finder during the menu test.
        #else
        lastRead = 0
        if !features.any { stop(); return }
        if features.needsAutomation && !allowed && !checking { checkPermission() }
        if !features.needsAutomation { reset() }
        if timer == nil { contextChanged() } else { tick() }
        #endif
    }

    private func updatePath() {
        generation += 1
        shortcut.setEnabled(false)
        panel.dismiss()
        panel.ignoresMouseEvents = false
        panel.alphaValue = 1
        optionHeldAt = nil
        isInline = false
        focusRequested = false
        location = nil
        chrome = nil
        updateMonitoring()
    }

    @objc private func togglePath() {
        features.path.toggle()
        updatePath()
    }

    @objc private func toggleSize() {
        features.size.toggle()
        if !features.size { sizes.stop() }
        updateMonitoring()
    }

    @objc private func toggleChoices() {
        features.conflicts.toggle()
        if features.conflicts { requestAccessPermissionIfNeeded(explicit: true) }
        else { conflicts.stop() }
        updateMonitoring()
    }

    @objc private func toggleSwitcher() {
        features.switcher.toggle()
        if features.switcher {
            requestAccessPermissionIfNeeded(explicit: true)
            requestScreenPermissionIfNeeded(explicit: true)
        }
        applySwitcherState()
    }

    @objc private func copyBytes() {
        guard features.size, let bytes = sizes.exactBytes else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(bytes), forType: .string)
    }

    @objc private func refreshSize() { sizes.refresh() }

    @objc private func chooseEdge(_ sender: NSMenuItem) {
        edge = Edge(rawValue: sender.tag) ?? .pathBar
        defaults.set(sender.tag, forKey: "placementV3")
        defaults.set(false, forKey: "shortcutOnly")
        updatePath()
    }

    @objc private func onlyOnDemand() {
        defaults.set(true, forKey: "shortcutOnly")
        defaults.set(false, forKey: "disableShortcut")
        updatePath()
    }

    @objc private func toggleKey() {
        defaults.set(!defaults.bool(forKey: "disableShortcut"), forKey: "disableShortcut")
        defaults.set(false, forKey: "shortcutOnly")
        updatePath()
    }

    @objc private func pause() {
        suspended.toggle()
        applySwitcherState()
        contextChanged()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Не удалось изменить автозапуск"
            alert.informativeText = "Переместите Finer в «Программы» и откройте его оттуда. Автозапуск можно настроить в разделе «Основные» → «Объекты входа и расширения»."
            alert.runModal()
        }
    }

    @objc private func help() {
        let alert = NSAlert()
        alert.messageText = "Finer · \(Self.tagline)"
        alert.informativeText = """
        Строка пути
        Клик или ⌥D выделяет адрес. ⌘C копирует выделенный текст, Enter открывает папку, Esc отменяет ввод. Удерживайте ⌥ вне поля, чтобы увидеть исходный путь Finder.

        Размер выделения
        Выделите объекты в Finder. Общая сумма появится внизу, а в узком окне — рядом со значком Finer. Точное число байтов и пересчёт доступны в меню. Знак ≥ означает, что часть объектов недоступна.

        Совпадение имён
        В диалогах копирования и перемещения Finer разделяет действия «Оставить оба» и «Пропустить». Для этого включите Finer в разделе «Универсальный доступ» в настройках конфиденциальности. Кнопки «Остановить» и «Заменить» остаются штатными. Esc в таком диалоге нажимает «Остановить» и отменяет операцию целиком.

        Переключение окон
        ⌘Tab открывает все окна всех программ, в том числе несколько окон одного приложения. Удерживайте ⌘ и нажимайте Tab, чтобы двигаться вперёд, Shift+Tab — назад, стрелки тоже работают. Отпустите ⌘, чтобы перейти к выбранному окну, Esc отменяет. Для миниатюр разрешите Finer запись экрана.
        """
        alert.addButton(withTitle: "Понятно")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        switcher.shutdown()
        stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
