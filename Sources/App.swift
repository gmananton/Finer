import AppKit
import CoreGraphics
import FinderSync
import ServiceManagement

/// Finder connection state. The text is rendered from the current interface
/// language whenever it is shown, so switching languages updates it at once.
private enum FinderFeedback: Equatable {
    case connecting
    case openWindow
    case noAccess(Int32)
    case selectFolderWindow
    case connected
    case enablePathBar
    case noRoom
    case error(String)

    var text: String {
        switch self {
        case .connecting: return L10n.t(.feedbackConnecting)
        case .openWindow: return L10n.t(.feedbackOpenFinderWindow)
        case .noAccess(let code): return L10n.format(.feedbackNoFinderAccess, code)
        case .selectFolderWindow: return L10n.t(.feedbackSelectFolderWindow)
        case .connected: return L10n.t(.feedbackConnected)
        case .enablePathBar: return L10n.t(.feedbackEnablePathBar)
        case .noRoom: return L10n.t(.feedbackNoRoom)
        case .error(let message): return message
        }
    }
}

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
    private let deleteShortcut = DeleteShortcut()
    private var creatingItem = false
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
    private var feedback: FinderFeedback = .connecting
    private lazy var edge = (defaults.object(forKey: "placementV3") as? Int)
        .flatMap(Edge.init(rawValue:)) ?? .pathBar
    private var shortcutOnly: Bool { defaults.bool(forKey: "shortcutOnly") }
    private var finder: NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front?.bundleIdentifier == Finder.bundleID ? front : nil
    }

    init(defaults: UserDefaults = .standard) {
        L10n.current = L10n.stored(in: defaults)
        self.defaults = defaults
        self.features = Features(store: defaults)
        super.init()
        panel.updateLocalization()
    }

    private var preferredLanguage: AppLanguage? {
        defaults.string(forKey: "language").flatMap(AppLanguage.init(rawValue:))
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
            guard let self, let rect = self.frame?.rect, let chrome = self.chrome,
                  rect.contains(mouse) else { return }
            // Arm the path panel on title-bar press, before the first large
            // displacement. Do not start a fast poll for clicks in the file list.
            if self.features.path, self.isInline, mouse.y >= rect.maxY - 44 {
                self.positionPath(in: rect, chrome: chrome)
                return
            }
            // Finder only reports the new sidebar width after releasing its divider.
            guard chrome.sidebar > 0, abs(mouse.x - rect.minX - chrome.sidebar) <= 6 else { return }
            self.movingDivider = true
            if self.features.size { self.sizes.stop() }
            self.revealFinderIfNeeded()
        }
        follower.onFrame = { [weak self] current in
            guard let self, self.frame?.number == current.number, self.frame != current else { return }
            self.frame = current
            self.position()
        }
        follower.onRelease = { [weak self] in self?.panel.finishDrag() }
        follower.onEnd = { [weak self] in
            self?.lastRead = 0
            self?.tick()
        }
        shortcut.onPress = { [weak self] in self?.edit() }
        deleteShortcut.canHandle = { [weak self] in
            guard let self else { return false }
            return self.finder != nil && self.features.deleteShortcuts && !self.suspended &&
                !self.systemInactive && !self.conflicts.visible && !self.panel.editing &&
                !self.focusRequested && !self.creatingItem && NSApp.modalWindow == nil
        }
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
            if features.conflicts || features.deleteShortcuts { contextChanged() }
            checkPermission()
        }
        else if features.any { contextChanged() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.count == 1, let request = CreateRequest(url: urls[0]), !creatingItem else { return }
        creatingItem = true
        DispatchQueue.main.async {
            defer { self.creatingItem = false }
            request.prompt()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !features.everything { status.button?.performClick(nil) }
        else if allowed || !features.needsAutomation { showFinder() } else { checkPermission() }
        return false
    }

    @objc private func checkPermission() {
        guard !checking else { return }
        checking = true
        feedback = .connecting
        queue.async {
            let code = Finder.access(prompt: true)
            DispatchQueue.main.async {
                self.checking = false
                self.allowed = code == 0
                self.feedback = self.allowed ? .openWindow : .noAccess(code)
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
        if features.deleteShortcuts {
            alert.messageText = L10n.t(.accessibilityTitleFiles)
        } else if features.switcher && features.conflicts {
            alert.messageText = L10n.t(.accessibilityTitleBoth)
        } else if features.switcher {
            alert.messageText = L10n.t(.accessibilityTitleSwitcher)
        } else {
            alert.messageText = L10n.t(.accessibilityTitleButtons)
        }
        let modern = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
        alert.informativeText = L10n.t(modern ? .accessibilityBodyModern : .accessibilityBodyLegacy)
        alert.addButton(withTitle: L10n.t(.openSettings))
        alert.addButton(withTitle: L10n.t(.copyPathAndOpenSettings))
        alert.addButton(withTitle: L10n.t(.later))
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
        alert.messageText = L10n.t(.screenAccessTitle)
        alert.informativeText = L10n.t(.screenAccessBody)
        alert.addButton(withTitle: L10n.t(.openSettings))
        alert.addButton(withTitle: L10n.t(.later))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func explainPermission() {
        let alert = NSAlert()
        alert.messageText = L10n.t(.automationTitle)
        alert.informativeText = L10n.t(.automationBody)
        alert.addButton(withTitle: L10n.t(.openSettings))
        alert.addButton(withTitle: L10n.t(.later))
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
        deleteShortcut.stop()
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
        guard !suspended, !systemInactive,
              features.conflicts || features.deleteShortcuts || (allowed && features.needsAutomation) else { return }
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
        #if !FINER_TEST
        if features.deleteShortcuts && ConflictController.trusted {
            deleteShortcut.attach(to: app.processIdentifier)
        } else { deleteShortcut.stop() }
        #endif
        if features.conflicts { conflicts.poll(pid: app.processIdentifier) }
        guard allowed, features.needsAutomation, !conflicts.visible else {
            if frame != nil { reset() }
            return
        }
        guard let current = FinderFrame.front(pid: app.processIdentifier) else {
            if frame != nil { reset() }
            feedback = .openWindow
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
                feedback = .selectFolderWindow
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
            feedback = .connected
            guard features.path else { return }
            revealFinderIfNeeded()
            if changed {
                if panel.editing { panel.dismiss() }
                panel.display(path: value.path)
            }
            if edge == .pathBar && !snapshot.chrome.hasPathBar {
                feedback = .enablePathBar
            } else {
                feedback = edge.inWindow && !isInline ? .noRoom : .connected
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
            feedback = .error(error.localizedDescription)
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
        // Move the editor before measuring or redrawing the selection label.
        if features.path { positionPath(in: rect, chrome: chrome) }
        if features.size, !movingDivider, let target = sizeWindow { sizes.move(to: target) }
    }

    private func positionPath(in rect: CGRect, chrome: FinderChrome) {
        if let target = Layout.inline(window: rect, chrome: chrome, modern: modern, edge: edge) {
            isInline = true
            panel.messageAbove = edge == .pathBar
            let host = follower.isDragging && !movingDivider && !focusRequested
                ? frame.map { (number: $0.number, rect: $0.rect) } : nil
            panel.place(target, inline: true, dragging: host)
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
        item(L10n.t(.menuPath), #selector(togglePath), checked: features.path)
        item(L10n.t(.menuSize), #selector(toggleSize), checked: features.size)
        let choices = item(L10n.t(.menuConflicts), #selector(toggleChoices), checked: features.conflicts)
        if features.conflicts && !ConflictController.trusted {
            choices.state = .mixed
            let access = item(L10n.t(.menuNoAccessButtons), #selector(explainAccessibility))
            access.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        }
        let switching = item(L10n.t(.menuSwitcher), #selector(toggleSwitcher), checked: features.switcher)
        if features.switcher {
            if !ConflictController.trusted {
                switching.state = .mixed
                let access = item(L10n.t(.menuNoAccessSwitcher), #selector(explainAccessibility))
                access.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            } else if !CGPreflightScreenCaptureAccess() {
                let access = item(L10n.t(.menuNoAccessPreviews), #selector(explainScreenAccess))
                access.image = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: nil)
            }
        }
        let deletion = item(L10n.t(.menuDelete), #selector(toggleDelete), checked: features.deleteShortcuts)
        if features.deleteShortcuts && !ConflictController.trusted {
            deletion.state = .mixed
            item(L10n.t(.menuNoAccessDelete), #selector(explainAccessibility)).image =
                NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        }
        let creation = item(L10n.t(.manageCreate), #selector(manageCreate))
        #if !FINER_TEST
        creation.state = FIFinderSyncController.isExtensionEnabled ? .on : .off
        #else
        creation.state = .off
        #endif
        if features.needsAutomation && !allowed {
            item(checking ? L10n.t(.feedbackConnecting) : L10n.t(.menuConnectFinder), #selector(checkPermission)).isEnabled = !checking
        }
        menu.addItem(.separator())
        if features.size && sizes.count > 0 {
            item(sizes.title)
            item(sizes.detail)
            item(L10n.t(.menuCopySizeBytes), #selector(copyBytes)).isEnabled = sizes.exactBytes != nil
            item(L10n.t(.menuRecount), #selector(refreshSize))
            menu.addItem(.separator())
        }
        if features.path {
            let settings = NSMenu()
            settings.autoenablesItems = false
            let parent = item(L10n.t(.menuPathSettings))
            parent.isEnabled = true
            parent.submenu = settings
            for (name, value) in [(L10n.t(.placementAboveStatusBar), Edge.pathBar),
                                  (L10n.t(.placementInsteadOfCaptions), .inside),
                                  (L10n.t(.placementAboveWindow), .above),
                                  (L10n.t(.placementBelowWindow), .below)] {
                item(name, #selector(chooseEdge(_:)), checked: edge == value && !shortcutOnly, in: settings).tag = value.rawValue
            }
            item(L10n.t(.menuOnlyWithOptionD), #selector(onlyOnDemand), checked: shortcutOnly, in: settings)
            settings.addItem(.separator())
            item(L10n.t(.menuSelectPathWithOptionD), #selector(toggleKey), checked: !defaults.bool(forKey: "disableShortcut"), in: settings)
            if allowed && finder != nil && feedback != .connected {
                item(feedback.text, in: settings)
            }
        }
        item(L10n.t(.menuOpenFinder), #selector(showFinder))
        item(suspended ? L10n.t(.menuResume) : L10n.t(.menuPause), #selector(pause)).isEnabled = features.everything || suspended
        let login = SMAppService.mainApp.status
        item(L10n.t(.menuStartAtLogin), #selector(toggleLogin)).state = login == .enabled ? .on : (login == .requiresApproval ? .mixed : .off)
        menu.addItem(.separator())
        let languageMenu = NSMenu()
        languageMenu.autoenablesItems = false
        let system = item(L10n.t(.languageSystem), #selector(chooseLanguage(_:)), checked: preferredLanguage == nil, in: languageMenu)
        system.representedObject = nil
        languageMenu.addItem(.separator())
        for language in AppLanguage.allCases {
            let entry = item(language.endonym, #selector(chooseLanguage(_:)), checked: preferredLanguage == language,
                             in: languageMenu)
            entry.representedObject = language.rawValue
        }
        let language = item(L10n.t(.menuLanguage))
        language.isEnabled = true
        language.submenu = languageMenu
        item(L10n.t(.menuHowToUse), #selector(help))
        item(L10n.t(.menuQuit), #selector(quit)).keyEquivalent = "q"
    }

    @objc private func chooseLanguage(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let language = AppLanguage(rawValue: raw) {
            defaults.set(raw, forKey: "language")
            L10n.current = language
        } else {
            defaults.removeObject(forKey: "language")
            L10n.current = AppLanguage.system()
        }
        panel.updateLocalization()
        sizes.languageChanged()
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

    @objc private func toggleDelete() {
        features.deleteShortcuts.toggle()
        if features.deleteShortcuts { requestAccessPermissionIfNeeded(explicit: true) }
        else { deleteShortcut.stop() }
        updateMonitoring()
    }

    @objc private func manageCreate() {
        FIFinderSyncController.showExtensionManagementInterface()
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
            alert.messageText = L10n.t(.loginErrorTitle)
            alert.informativeText = L10n.t(.loginErrorBody)
            alert.addButton(withTitle: L10n.t(.alertOK))
            alert.runModal()
        }
    }

    @objc private func help() {
        let alert = NSAlert()
        alert.messageText = "Finer · \(Self.tagline)"
        alert.informativeText = [
            L10n.t(.helpPathTitle), L10n.t(.helpPathBody), "",
            L10n.t(.helpSizeTitle), L10n.t(.helpSizeBody), "",
            L10n.t(.helpConflictTitle), L10n.t(.helpConflictBody), "",
            L10n.t(.helpSwitcherTitle), L10n.t(.helpSwitcherBody), "",
            L10n.t(.menuDelete), L10n.t(.helpFiles)
        ].joined(separator: "\n")
        alert.addButton(withTitle: L10n.t(.gotIt))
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
