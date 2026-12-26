import AppKit
import Carbon.HIToolbox
import FinderSync

@main
struct FileActionsTest {
    static func main() throws {
        for key in [kVK_Delete, kVK_ForwardDelete] {
            for raw in 0..<16 {
                let flags: [CGEventFlags] = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
                let modifiers = flags.enumerated().reduce(CGEventFlags()) {
                    $0.union(raw & (1 << $1.offset) == 0 ? [] : $1.element)
                }
                let command = FinderDelete.command(key: Int64(key), flags: modifiers)
                guard raw == 0 || raw == 8 else { precondition(command == nil); continue }
                precondition(command == (raw == 0 ? .trash : .immediately))
                let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: true)!
                event.flags = modifiers.union(.maskAlphaShift)
                command!.apply(to: event)
                precondition(event.flags == (raw == 0 ? [.maskCommand] : [.maskCommand, .maskAlternate]))
                precondition(!event.flags.contains(.maskShift))
                precondition(event.getIntegerValueField(.keyboardEventKeycode) == kVK_Delete)
            }
        }
        precondition(FinderDelete.command(key: Int64(kVK_Return), flags: []) == nil)
        precondition(FinderDelete.command(key: Int64(kVK_ForwardDelete), flags: .maskSecondaryFn) == .trash)
        for role in ["AXTextField", "AXTextArea", "AXSearchField", "AXButton", "AXSheet", "AXMenu"] {
            precondition(!FinderSelectionFocus.accepts(role: role, identifier: nil, subrole: nil, inColumns: true))
        }
        for (role, id) in [("AXOutline","ListView"), ("AXList","GalleryView"), ("AXList","IconView")] {
            precondition(FinderSelectionFocus.accepts(role: role, identifier: id, subrole: nil, inColumns: false))
        }
        precondition(!FinderSelectionFocus.accepts(role: "AXOutline", identifier: "Sidebar", subrole: nil, inColumns: false))
        precondition(FinderSelectionFocus.accepts(role: "AXList", identifier: nil, subrole: nil, inColumns: true))
        precondition(FinderSelectionFocus.accepts(role: "AXGroup", identifier: nil, subrole: "AXDesktop", inColumns: false))
        print("OK • Both Delete keys, exact modifiers, Finder views and text controls")

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("Finer #? +%& Ä 📎 " + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let folder = CreateRequest(kind: .folder, directory: dir)!
        let file = CreateRequest(kind: .file, directory: dir)!
        for r in [folder, file] {
            precondition(CreateRequest(url: r.url) == r)
            for name in ["", " ", ".", "..", "/absolute", "a/b", "../outside", "a:b", "a\0b", "a\nb"] {
                precondition((try? r.create(name: name)) == nil)
            }
        }
        for url in ["file:///tmp", "finer-create://erase?directory=/tmp", "finer-create://file?directory=relative",
                    "finer-create://folder?directory=/tmp&name=ignored", "finer-create://folder?directory=/a/../tmp",
                    "finer-create://file?directory=/%00", "finer-create://file?directory=/Users/demo/.Trash"] {
            precondition(CreateRequest(url: URL(string: url)!) == nil, url)
        }
        let sub = try folder.create(name: "Папка 📂")
        let path = try file.create(name: "Тест #1.md")
        let contents = try Data(contentsOf: path)
        precondition(contents.isEmpty)
        let sentinel = Data("Do not overwrite".utf8)
        try sentinel.write(to: path)
        let link = dir.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: path)
        for name in ["Папка 📂", "Тест #1.md", "link"] {
            precondition((try? file.create(name: name)) == nil)
            precondition((try? folder.create(name: name)) == nil)
        }
        let kept = try Data(contentsOf: path)
        precondition(kept == sentinel)
        precondition(CreateRequest.destination(container: dir, items: nil) == dir)
        precondition(CreateRequest.destination(container: nil, items: [sub]) == sub)
        precondition(CreateRequest.destination(container: nil, items: [path]) == dir)
        precondition(CreateRequest.destination(container: nil, items: [path, sub]) == dir)
        precondition(CreateRequest.destination(container: nil, items: [path, sub.appendingPathComponent("x")]) == nil)
        print("OK • Create destination, URL round trip, new file and folder, invalid names, collisions and symlinks")

        if CommandLine.arguments.contains("--ui") {
            _ = NSApplication.shared
            let target = NSObject()
            for lang in AppLanguage.allCases {
                L10n.current = lang
                for kind in [FIMenuKind.contextualMenuForContainer, .contextualMenuForItems] {
                    let menu = FinerCreateExtension.createMenu(for: kind, target: target)
                    let parent = menu.items.first!
                    precondition(parent.title == L10n.t(.create))
                    let items = parent.submenu!.items
                    precondition(items.map(\.title) == [L10n.t(.createFolder), L10n.t(.createFile)])
                    precondition(items.allSatisfy { $0.action != nil && $0.tag == Int(kind.rawValue) })
                }
            }
            print("OK • Finder Sync Create submenu for selections and backgrounds in 8 languages")
        }
    }
}
