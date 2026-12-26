import AppKit

extension CreateRequest {
    /// Never replace an existing item or create missing parent directories.
    func create(name: String) throws -> URL {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != ".", name != "..", !name.contains("/"), !name.contains(":"),
              name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let target = directory.appendingPathComponent(name, isDirectory: kind == .folder)
        switch kind {
        case .file: try Data().write(to: target, options: .withoutOverwriting)
        case .folder: try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        }
        return target
    }

    @MainActor func prompt() {
        let alert = NSAlert()
        alert.messageText = L10n.t(kind == .folder ? .newFolder : .newFile)
        alert.informativeText = directory.path
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        input.stringValue = kind == .folder ? L10n.t(.newFolder) : L10n.t(.newFile) + ".txt"
        alert.accessoryView = input
        alert.addButton(withTitle: L10n.t(.create))
        alert.addButton(withTitle: L10n.t(.cancelCreation)).keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = input
        NSApp.activate(ignoringOtherApps: true)
        while true {
            alert.window.makeFirstResponder(input)
            input.selectText(nil)
            if kind == .file, let editor = input.currentEditor() {
                let stem = (input.stringValue as NSString).deletingPathExtension
                editor.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
            }
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            do {
                let item = try create(name: input.stringValue)
                NSWorkspace.shared.activateFileViewerSelecting([item])
                return
            } catch {
                alert.informativeText = directory.path + "\n\n" + error.localizedDescription
            }
        }
    }
}
