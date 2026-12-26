import AppKit
import OSAKit
import Carbon

/// Owned by one serial queue. Cache the cheap Finder specifier list so that
/// resolving a large selection into aliases only happens when it changes.
final class SelectionReader {
    private lazy var engine = OSALanguageInstance(language: OSALanguage(forName: "AppleScript")!)
    private var script: OSAScript?
    private var previous: (id: Int32, signature: Data, selection: Selection)?

    func reset() { previous = nil }

    private func resolve() throws -> NSAppleEventDescriptor {
        if script == nil {
            guard let url = Bundle.main.url(forResource: "Selection", withExtension: "applescript") else {
                throw FinderFailure(code: -43)
            }
            script = OSAScript(source: try String(contentsOf: url, encoding: .utf8), from: url,
                               languageInstance: engine, using: [])
        }
        var error: NSDictionary?
        let reply = script?.executeAndReturnError(&error)
        guard error == nil, let reply else {
            let code = (error?[OSAScriptErrorNumberKey] as? NSNumber)?.int32Value ?? -1
            if code == -600 || code == -609 { script = nil }
            throw FinderFailure(code: code)
        }
        return reply
    }

    func read(id: Int32) throws -> Selection? {
        guard try Finder.read(includePath: false)?.id == id else { reset(); return nil }
        let specifiers = try Finder.selectionObjects()
        let count = specifiers.descriptorType == typeAEList ? specifiers.numberOfItems : nil
        if count == 0 { reset(); return Selection(urls: []) }
        let signature = specifiers.data
        if let old = previous, !signature.isEmpty, old.id == id, old.signature == signature {
            return old.selection
        }
        let selected = Self.parseSelection(try resolve())
        guard count == nil || selected.count == count,
              try Finder.read(includePath: false)?.id == id,
              try Finder.selectionObjects().data == signature else {
            reset()
            return nil
        }
        previous = (id, signature, selected)
        return selected
    }

    static func parseSelection(_ list: NSAppleEventDescriptor) -> Selection {
        let count = list.numberOfItems
        var urls: [URL] = []
        urls.reserveCapacity(count)
        for i in 0..<count {
            autoreleasepool {
                guard let item = list.atIndex(i + 1) else { return }
                let url: URL?
                if item.descriptorType == typeAlias || item.descriptorType == typeFileURL {
                    url = item.fileURLValue
                } else {
                    url = item.stringValue.flatMap { URL(string: $0) }
                }
                if let url, url.isFileURL, !url.path.isEmpty { urls.append(url) }
            }
        }
        return Selection(urls: urls, missing: count - urls.count)
    }
}
