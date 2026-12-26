import AppKit
import ApplicationServices
import Carbon

/// The two alternative button labels in Finder's conflict dialog, in the
/// language Finder is currently using. Finer displays these same labels over
/// the native alternative button, regardless of the app interface language.
struct ConflictLabels: Equatable {
    let keep: String
    let skip: String
}

/// Only the two non-replacing choices have a programmatic action.
enum ConflictChoice: Int, CaseIterable {
    case keep, skip
    var title: String { self == .keep ? L10n.t(.conflictKeepBoth) : L10n.t(.conflictSkip) }
    var other: Self { self == .keep ? .skip : .keep }
    init?(title: String) {
        guard let choice = ConflictTitles.choice(title) else { return nil }
        self = choice
    }
}

/// Finder button titles in every supported system language. The first set is
/// also used by the synthetic tests. Stop/Replace/Merge are matched so that
/// generic alerts and folder merges never get Finer's extra buttons.
private enum ConflictTitles {
    struct LanguageSet {
        let keep: Set<String>
        let skip: Set<String>
        let labels: ConflictLabels
    }

    static let languages: [LanguageSet] = [
        LanguageSet(keep: ["Оставить оба", "Сохранить оба"], skip: ["Пропустить"],
                    labels: ConflictLabels(keep: "Оставить оба", skip: "Пропустить")),
        LanguageSet(keep: ["Keep Both"], skip: ["Skip"],
                    labels: ConflictLabels(keep: "Keep Both", skip: "Skip")),
        LanguageSet(keep: ["Beide behalten"], skip: ["Überspringen"],
                    labels: ConflictLabels(keep: "Beide behalten", skip: "Überspringen")),
        LanguageSet(keep: ["Garder les deux", "Conserver les deux"], skip: ["Ignorer"],
                    labels: ConflictLabels(keep: "Garder les deux", skip: "Ignorer")),
        LanguageSet(keep: ["Guardar ambos"], skip: ["Omitir"],
                    labels: ConflictLabels(keep: "Guardar ambos", skip: "Omitir")),
        LanguageSet(keep: ["Manter Ambos"], skip: ["Ignorar"],
                    labels: ConflictLabels(keep: "Manter Ambos", skip: "Ignorar")),
        LanguageSet(keep: ["Manter ambos"], skip: ["Ignorar"],
                    labels: ConflictLabels(keep: "Manter ambos", skip: "Ignorar")),
        LanguageSet(keep: ["両方とも残す"], skip: ["スキップ"],
                    labels: ConflictLabels(keep: "両方とも残す", skip: "スキップ")),
        LanguageSet(keep: ["保留两者"], skip: ["跳过"],
                    labels: ConflictLabels(keep: "保留两者", skip: "跳过")),
        LanguageSet(keep: ["兩者皆保留"], skip: ["略過"],
                    labels: ConflictLabels(keep: "兩者皆保留", skip: "略過"))
    ]

    static let stop: Set<String> = ["Остановить", "Stop", "Stoppen", "Arrêter", "Detener",
                                   "Parar", "中止", "停止"]
    static let replace: Set<String> = ["Заменить", "Replace", "Ersetzen", "Remplacer",
                                       "Reemplazar", "Substituir", "置き換える", "替换", "取代"]
    static let merge: Set<String> = ["Объединить", "Merge", "Zusammenführen", "Fusionner",
                                     "Fusionar", "Combinar", "結合", "合并", "合併"]

    static func choice(_ title: String) -> ConflictChoice? {
        if languages.contains(where: { $0.keep.contains(title) }) { return .keep }
        if languages.contains(where: { $0.skip.contains(title) }) { return .skip }
        return nil
    }

    static func labels(for title: String) -> ConflictLabels? {
        languages.first(where: { $0.keep.contains(title) || $0.skip.contains(title) })?.labels
    }
}

struct ConflictControl {
    let title: String
    let frame: CGRect // Quartz, top-left
}

struct ConflictRow: Equatable {
    let current: ConflictChoice
    let index: Int
    let frame: CGRect
    let gap: CGFloat
    let extraOnly: Bool
    let labels: ConflictLabels?

    /// Do not confuse an overwrite alert with a folder merge or a generic alert.
    static func match(dialog: CGRect, buttons: [ConflictControl], reserved: [CGRect]) -> Self? {
        let options = buttons.indices.filter { ConflictChoice(title: buttons[$0].title) != nil }
        guard options.count == 1, let i = options.first, let current = ConflictChoice(title: buttons[i].title),
              let stop = buttons.first(where: { ConflictTitles.stop.contains($0.title) })?.frame,
              let replace = buttons.first(where: { ConflictTitles.replace.contains($0.title) })?.frame,
              !buttons.contains(where: { ConflictTitles.merge.contains($0.title) }) else { return nil }
        let alt = buttons[i].frame
        guard [alt, stop, replace].allSatisfy({ dialog.insetBy(dx: -2, dy: -2).contains($0)
                && $0.width >= 42 && $0.height >= 15 && $0.height <= 44 && abs($0.midY - alt.midY) <= 3 }),
              alt.maxX <= stop.minX + 1, stop.maxX <= replace.minX + 1,
              dialog.maxY - alt.maxY < 65 else { return nil }
        let gap = max(4, min(10, (stop.minX - alt.maxX).rounded()))
        let width = min(max(alt.width, 90), floor(alt.minX - gap - dialog.minX - 6))
        let extra = CGRect(x: alt.minX - gap - width, y: alt.minY, width: width, height: alt.height)
        let blocked = reserved + buttons.enumerated().filter { $0.offset != i }.map { $0.element.frame }
        if width < 79 || alt.width < 72 || blocked.contains(where: { $0.intersects(extra) }) {
            // A checkbox or a narrow dialog may already use the free space.
            let separate = CGRect(x: alt.minX, y: dialog.maxY + 4, width: max(112, alt.width), height: 26)
            return Self(current: current, index: i, frame: separate, gap: 0, extraOnly: true,
                        labels: ConflictTitles.labels(for: buttons[i].title))
        }
        return Self(current: current, index: i, frame: extra.union(alt), gap: gap, extraOnly: false,
                    labels: ConflictTitles.labels(for: buttons[i].title))
    }
}

private enum AX {
    static func get(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
        return value
    }
    static func text(_ item: AXUIElement, _ key: String) -> String {
        (get(item, key) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func title(_ item: AXUIElement) -> String {
        let name = text(item, kAXTitleAttribute)
        let label = name.isEmpty ? text(item, kAXDescriptionAttribute) : name
        return label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    static func frame(_ item: AXUIElement) -> CGRect? {
        guard let pos = get(item, kAXPositionAttribute), let size = get(item, kAXSizeAttribute),
              CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        var s = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &p),
              AXValueGetValue(size as! AXValue, .cgSize, &s), s.width > 0, s.height > 0 else { return nil }
        return CGRect(origin: p, size: s)
    }
    static func children(_ item: AXUIElement) -> [AXUIElement] {
        get(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    static func enabled(_ item: AXUIElement) -> Bool {
        (get(item, kAXEnabledAttribute) as? Bool) == true
    }
}

struct ConflictDialog {
    let pid: pid_t
    let root: AXUIElement
    let button: AXUIElement
    let row: ConflictRow
    let message: [String]
    let dialogBounds: CGRect
    let originalWidth: CGFloat
    /// Native Stop button, used by the Escape shortcut.
    let stopButton: AXUIElement?

    func samePrompt(as other: Self) -> Bool {
        pid == other.pid && CFEqual(root, other.root) && message == other.message
    }

    // Finder can report the browser as focused while a separate modal window
    // is in front. Only consider an alternative that matches the front window
    // from WindowServer, never a dialog belonging to a background operation.
    private static func frontDialogBounds(pid: pid_t) -> CGRect? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String:Any]] else { return nil }
        for window in windows where window[kCGWindowOwnerPID as String] as? Int32 == pid &&
                                    window[kCGWindowLayer as String] as? Int == 0 {
            guard let raw = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: raw),
                  frame.width >= 250, frame.height >= 65 else { continue }
            return frame.width <= 1250 && frame.height <= 520 ? frame : nil
        }
        return nil
    }

    static func matchesFront(_ frame: CGRect, _ front: CGRect) -> Bool {
        abs(frame.minX - front.minX) <= 2 && abs(frame.minY - front.minY) <= 2 &&
            abs(frame.maxX - front.maxX) <= 2 && abs(frame.maxY - front.maxY) <= 2
    }

    /// Examine only the active Finder dialog, never the contents of file lists.
    static func focused(pid: pid_t) -> Self? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.20)
        var focusedFrame: CGRect?
        if let raw = AX.get(app, kAXFocusedWindowAttribute),
           CFGetTypeID(raw) == AXUIElementGetTypeID() {
            let top = raw as! AXUIElement
            for sheet in AX.children(top) where AX.text(sheet, kAXRoleAttribute) == kAXSheetRole {
                if let dialog = inspect(sheet, pid: pid) { return dialog }
            }
            if let dialog = inspect(top, pid: pid) { return dialog }
            focusedFrame = AX.frame(top)
        }
        guard let front = frontDialogBounds(pid: pid),
              focusedFrame.map({ !matchesFront($0, front) }) ?? true,
              let windows = AX.get(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        for window in windows {
            guard let frame = AX.frame(window), matchesFront(frame, front) else { continue }
            return inspect(window, pid: pid)
        }
        return nil
    }

    static func inspect(_ root: AXUIElement, pid: pid_t) -> Self? {
        guard let bounds = AX.frame(root), bounds.width >= 250, bounds.width <= 1250,
              bounds.height >= 65, bounds.height <= 520 else { return nil }
        // The browser and the conflict dialog can both be AXStandardWindow.
        // Only the latter should be searched for controls in a scroll area.
        if AX.text(root, kAXIdentifierAttribute) == "FinderWindow" { return nil }
        if bounds.height > 365 && AX.text(root, kAXSubroleAttribute) == kAXStandardWindowSubrole
            && (AX.get(root, kAXModalAttribute) as? Bool) != true { return nil }
        let children = AX.children(root)
        var actions: [AXUIElement] = []
        var controls: [ConflictControl] = []
        var message: [String] = []
        var reserved: [CGRect] = []
        var remaining = 70
        func visit(_ elements: [AXUIElement], _ depth: Int) {
            guard depth <= 4 else { return }
            for item in elements {
                remaining -= 1
                if remaining < 0 { return }
                let role = AX.text(item, kAXRoleAttribute)
                switch role {
                case kAXButtonRole:
                    let title = AX.title(item)
                    guard !title.isEmpty, let rect = AX.frame(item) else { continue }
                    actions.append(item)
                    controls.append(ConflictControl(title: title, frame: rect))
                case kAXStaticTextRole:
                    let value = AX.text(item, kAXValueAttribute)
                    if !value.isEmpty { message.append(value) }
                case kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole:
                    if let rect = AX.frame(item) { reserved.append(rect) }
                case kAXScrollAreaRole:
                    // Finder places the prompt and all three buttons directly
                    // inside AXWindow → AXScrollArea, even without scrollbars.
                    // Never descend into tables, outlines or lists of files.
                    visit(AX.children(item), depth + 1)
                case kAXGroupRole, kAXLayoutAreaRole, kAXSplitGroupRole:
                    visit(AX.children(item), depth + 1)
                default: continue
                }
            }
        }
        visit(children, 0)
        guard let row = ConflictRow.match(dialog: bounds, buttons: controls, reserved: reserved),
              AX.enabled(actions[row.index]),
              let stopIndex = controls.firstIndex(where: { ConflictTitles.stop.contains($0.title) })
        else { return nil }
        return Self(pid: pid, root: root, button: actions[row.index], row: row, message: message,
                    dialogBounds: bounds, originalWidth: controls[row.index].frame.width,
                    stopButton: actions[stopIndex])
    }

    private func sendModifier(_ event: CGEvent) {
        #if FINER_TEST
        // Unit tests deliver flags inside their own NSApplication. No Finder
        // interaction, global modifier changes or Accessibility grant needed.
        guard pid == getpid() else { return }
        DispatchQueue.main.sync {
            if let local = NSEvent(cgEvent: event) { NSApp.postEvent(local, atStart: true) }
        }
        #else
        event.postToPid(pid)
        #endif
    }

    private func isActive(cancelled: () -> Bool) -> Bool {
        guard !cancelled() else { return false }
        #if FINER_TEST
        return pid == getpid()
        #else
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == Finder.bundleID
            && NSRunningApplication(processIdentifier: pid)?.isActive == true
        #endif
    }

    /// The modifier is sent to Finder alone, and only on a deliberate click.
    /// No coordinate clicks, default-button activation or automatic retries.
    func choose(_ wanted: ConflictChoice, cancelled: () -> Bool) -> Bool {
        func stillActive() -> Bool { isActive(cancelled: cancelled) }
        guard stillActive(), let fresh = Self.focused(pid: pid), samePrompt(as: fresh) else { return false }
        let needsOption = fresh.row.current != wanted
        let key = CGKeyCode(kVK_Option)
        let flags = CGEventSource.flagsState(.combinedSessionState)
        guard flags.intersection([.maskCommand, .maskControl, .maskShift, .maskAlternate]).isEmpty else {
            return false
        }
        var release: CGEvent?
        defer {
            if let release {
                release.flags = CGEventSource.flagsState(.hidSystemState)
                sendModifier(release)
            }
        }
        if needsOption {
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false) else { return false }
            down.type = .flagsChanged
            down.flags = flags.union(.maskAlternate)
            up.type = .flagsChanged
            release = up
            sendModifier(down)
            // Wait for the alternate title, not a fixed delay. No action if Finder did not switch.
            for _ in 0..<18 {
                Thread.sleep(forTimeInterval: 0.015)
                guard stillActive() else { return false }
                if ConflictChoice(title: AX.title(fresh.button)) == wanted { break }
            }
        }
        guard stillActive(), let confirmed = Self.focused(pid: pid), samePrompt(as: confirmed),
              confirmed.row.current == wanted, AX.enabled(confirmed.button),
              ConflictChoice(title: AX.title(confirmed.button)) == wanted, stillActive() else { return false }
        AXUIElementSetMessagingTimeout(confirmed.button, 0.65)
        let status = AXUIElementPerformAction(confirmed.button, kAXPressAction as CFString)
        // Modal actions can close the target before its reply reaches us.
        // Never press again, even if the original Finder window has gone.
        if status == .success { return true }
        guard stillActive(), let remaining = Self.focused(pid: pid) else { return true }
        return !samePrompt(as: remaining)
    }

    /// Press Finder's native Stop button, cancelling the whole copy or move.
    /// Used for the Escape shortcut only while this exact prompt is in front.
    func cancelCopy(cancelled: () -> Bool) -> Bool {
        guard isActive(cancelled: cancelled), let fresh = Self.focused(pid: pid), samePrompt(as: fresh),
              let stop = fresh.stopButton, AX.enabled(stop),
              ConflictTitles.stop.contains(AX.title(stop)) else { return false }
        AXUIElementSetMessagingTimeout(stop, 0.65)
        let status = AXUIElementPerformAction(stop, kAXPressAction as CFString)
        // As with the alternative buttons, a modal action can close the target
        // before its reply reaches us. Never press a second time.
        if status == .success { return true }
        guard isActive(cancelled: cancelled), let remaining = Self.focused(pid: pid) else { return true }
        return !samePrompt(as: remaining)
    }
}
