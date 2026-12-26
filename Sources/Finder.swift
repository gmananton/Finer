import AppKit
import Carbon

struct FinderLocation: Equatable {
    let id: Int32
    let path: String?
}

struct FinderSnapshot {
    let location: FinderLocation
    let chrome: FinderChrome
}

struct FinderFailure: LocalizedError {
    let code: Int32
    var accessDenied: Bool { code == -1743 || code == -1744 || code == -10004 }
    var errorDescription: String? {
        accessDenied ? "Нет разрешения на управление Finder." : "Ошибка Finder (\(code))."
    }
}

/// Run exchanges on background queues. Only the Finder bundle receives
/// messages. Paths are data, never script source.
enum Finder {
    static let bundleID = "com.apple.finder"
    private typealias Descriptor = NSAppleEventDescriptor

    static func access(prompt: Bool) -> OSStatus {
        let target = Descriptor(bundleIdentifier: bundleID)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, prompt)
    }

    private static func code(_ string: String) -> UInt32 {
        precondition(string.utf8.count == 4)
        return string.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    // Object codes are defined in Finder.app/Contents/Resources/Finder.sdef.
    private static func object(_ kind: String, _ form: String, _ key: Descriptor,
                               of parent: Descriptor = .null()) -> Descriptor {
        let spec = Descriptor.record()
        spec.setDescriptor(Descriptor(typeCode: code(kind)), forKeyword: code("want"))
        spec.setDescriptor(Descriptor(enumCode: code(form)), forKeyword: code("form"))
        spec.setDescriptor(key, forKeyword: code("seld"))
        spec.setDescriptor(parent, forKeyword: code("from"))
        return spec.coerce(toDescriptorType: code("obj "))!
    }

    private static func property(_ name: String, of parent: Descriptor) -> Descriptor {
        object("prop", "prop", Descriptor(typeCode: code(name)), of: parent)
    }

    private static func event(_ object: Descriptor, set value: Descriptor? = nil) throws -> Descriptor {
        let request = Descriptor(eventClass: code("core"), eventID: code(value == nil ? "getd" : "setd"),
                                 targetDescriptor: Descriptor(bundleIdentifier: bundleID),
                                 returnID: -1, transactionID: 0)
        request.setParam(object, forKeyword: code("----"))
        if let value { request.setParam(value, forKeyword: code("data")) }
        let reply: Descriptor
        do {
            reply = try request.sendEvent(options: [.waitForReply, .neverInteract],
                                          timeout: value == nil ? 1.5 : 6)
        } catch {
            throw FinderFailure(code: Int32((error as NSError).code))
        }
        let status = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value ?? 0
        guard status == 0 else { throw FinderFailure(code: status) }
        return reply.paramDescriptor(forKeyword: code("----")) ?? .null()
    }

    private static func target(_ id: Int32) -> Descriptor {
        property("fvtg", of: object("brow", "ID  ", Descriptor(int32: id)))
    }

    static func selectionObjects() throws -> NSAppleEventDescriptor {
        try event(property("sele", of: .null()))
    }

    static func snapshot(matching frame: FinderFrame, includePath: Bool) throws -> FinderSnapshot? {
        guard let location = try read(matching: frame, includePath: includePath) else { return nil }
        let window = object("brow", "ID  ", Descriptor(int32: location.id))
        let visible = includePath && ((try? event(property("tbvi", of: window)).booleanValue) ?? true)
        let measured = try? event(property("sbwi", of: window)).int32Value
        let domain = bundleID as CFString
        func rowVisible(_ key: String, preference: String) -> Bool {
            if let value = try? event(property(key, of: window)),
               value.descriptorType != code("null"), value.descriptorType != code("type") {
                return value.booleanValue
            }
            return (CFPreferencesCopyAppValue(preference as CFString, domain) as? NSNumber)?.boolValue ?? false
        }
        let paths = includePath && rowVisible("pbvi", preference: "ShowPathbar")
        let status = rowVisible("stvi", preference: "ShowStatusBar")
        let configuration = CFPreferencesCopyAppValue("NSToolbar Configuration Browser" as CFString,
                                                       domain) as? [String: Any]
        let mode = (configuration?["TB Display Mode"] as? NSNumber)?.intValue
        let sidebar: CGFloat
        if let measured, measured >= 0 {
            sidebar = CGFloat(measured)
        } else {
            let saved = CFPreferencesCopyAppValue("SidebarWidth2" as CFString, domain) as? NSNumber
            sidebar = CGFloat(saved?.intValue ?? 192)
        }
        return FinderSnapshot(location: location, chrome: FinderChrome(
            sidebar: sidebar, hasToolbar: visible, hasCaptions: mode == nil || mode == 1,
            hasPathBar: paths, hasStatusBar: status))
    }

    // A Finder tab's scripting ID and Quartz's visible window number may
    // differ. Compare the left, right and bottom edges in that case, since
    // Finder may omit the title bar from its own bounds.
    private static func matches(_ window: Descriptor, frame: FinderFrame) throws -> Bool {
        let value = try event(property("pbnd", of: window))
        let bounds: [Int]
        if value.descriptorType == code("qdrt"), value.data.count == 8 {
            let raw = value.data.withUnsafeBytes { bytes in
                (0..<4).map { Int(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) }
            }
            bounds = [raw[1], raw[0], raw[3], raw[2]]
        } else if value.numberOfItems == 4 {
            bounds = (1...4).map { Int(value.atIndex($0)?.int32Value ?? 0) }
        } else {
            return false
        }
        return abs(CGFloat(bounds[0]) - frame.rect.minX) <= 3 &&
               abs(CGFloat(bounds[2]) - frame.rect.maxX) <= 3 &&
               abs(CGFloat(bounds[3]) - frame.quartzBottom) <= 3 &&
               abs(CGFloat(bounds[3] - bounds[1]) - frame.rect.height) <= 110
    }

    static func read(matching frame: FinderFrame? = nil, includePath: Bool = true) throws -> FinderLocation? {
        let front = object("brow", "indx", Descriptor(int32: 1))
        let id: Int32
        do {
            id = try event(property("ID  ", of: front)).int32Value
        } catch let error as FinderFailure where [-1728, -1719].contains(error.code) {
            return nil
        }
        guard id > 0 else { return nil }
        if let frame, frame.number != id, try !matches(front, frame: frame) { return nil }
        guard includePath else { return FinderLocation(id: id, path: nil) }
        let path: String?
        do {
            let result = try event(property("pURL", of: target(id)))
            if let text = result.stringValue, let url = URL(string: text), url.isFileURL,
               url.path.hasPrefix("/") {
                path = url.path
            } else {
                path = nil
            }
        } catch let error as FinderFailure where [-1728, -1700, -1708, -10000].contains(error.code) {
            // Some Finder versions require the target to be resolved first.
            // Virtual locations like "Computer" may have no filesystem URL.
            if let item = try? event(target(id)),
               let text = try? event(property("pURL", of: item)).stringValue,
               let url = URL(string: text), url.isFileURL, url.path.hasPrefix("/") {
                path = url.path
            } else {
                path = nil
            }
        }
        return FinderLocation(id: id, path: path)
    }

    static func navigate(to url: URL, from source: FinderLocation) throws {
        guard try read() == source else { throw PathError.changed }
        let file = Descriptor(fileURL: url)
        // This is the descriptor corresponding to “as alias” in AppleScript.
        let alias = file.coerce(toDescriptorType: code("alis")) ?? file
        do {
            _ = try event(target(source.id), set: alias)
        } catch let error as FinderFailure where [-1700, -10006].contains(error.code) {
            _ = try event(target(source.id), set: file)
        }
    }
}

/// Only numeric window metadata is used. Quartz's origin is the top left
/// of the main display, even on a secondary display with negative coordinates.
struct FinderFrame: Equatable {
    let number: Int32
    let rect: CGRect
    let quartzBottom: CGFloat
    var quartzRect: CGRect {
        CGRect(x: rect.minX, y: quartzBottom - rect.height, width: rect.width, height: rect.height)
    }

    static func front(pid: pid_t, only number: Int32? = nil) -> FinderFrame? {
        let options: CGWindowListOption = number == nil
            ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionIncludingWindow]
        guard let list = CGWindowListCopyWindowInfo(options, CGWindowID(bitPattern: number ?? 0)) as? [[String: Any]],
              let main = NSScreen.screens.first else { return nil }
        for item in list where item[kCGWindowOwnerPID as String] as? Int32 == pid &&
                                item[kCGWindowLayer as String] as? Int == 0 {
            if (item[kCGWindowIsOnscreen as String] as? Bool) == false { continue }
            guard let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  let number = item[kCGWindowNumber as String] as? Int32,
                  frame.width >= 240, frame.height >= 90 else { continue }
            return FinderFrame(number: number, rect: Layout.cocoaFrame(frame, primaryHeight: main.frame.height),
                               quartzBottom: frame.maxY)
        }
        return nil
    }
}
