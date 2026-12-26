import AppKit
import FinderSync

@objc(FinerCreateExtension)
final class FinerCreateExtension: FIFinderSync {
    override init() {
        super.init()
        refreshVolumes()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            center.addObserver(self, selector: #selector(refreshVolumes), name: name, object: nil)
        }
    }

    @objc private func refreshVolumes() {
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                            options: .skipHiddenVolumes) ?? []
        FIFinderSyncController.default().directoryURLs = Set(volumes + [URL(fileURLWithPath: "/", isDirectory: true)])
    }

    private func directory(_ kind: FIMenuKind) -> URL? {
        let controller = FIFinderSyncController.default()
        switch kind {
        case .contextualMenuForContainer: return controller.targetedURL()
        case .contextualMenuForItems:
            return CreateRequest.destination(container: nil, items: controller.selectedItemURLs() ?? [])
        default: return nil
        }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard let dir = directory(menuKind), CreateRequest(kind: .file, directory: dir) != nil else { return nil }
        return Self.createMenu(for: menuKind, target: self)
    }

    static func createMenu(for kind: FIMenuKind, target: AnyObject) -> NSMenu {
        let menu = NSMenu()
        let title = L10n.t(.create)
        let parent = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        parent.submenu = submenu
        for (label, action) in [(LocalizationKey.createFolder, #selector(makeFolder(_:))),
                                 (.createFile, #selector(makeFile(_:)))] {
            let item = submenu.addItem(withTitle: L10n.t(label), action: action, keyEquivalent: "")
            item.target = target
            item.tag = Int(kind.rawValue)
        }
        return menu
    }

    @objc private func makeFile(_ sender: NSMenuItem) { open(.file, sender) }
    @objc private func makeFolder(_ sender: NSMenuItem) { open(.folder, sender) }

    private func open(_ kind: CreateRequest.Kind, _ sender: NSMenuItem) {
        guard let menu = FIMenuKind(rawValue: UInt(sender.tag)), let dir = directory(menu),
              let request = CreateRequest(kind: kind, directory: dir) else { return }
        // Open only the containing app. The extension has no file write entitlement.
        let host = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        NSWorkspace.shared.open([request.url], withApplicationAt: host, configuration: NSWorkspace.OpenConfiguration())
    }
}
