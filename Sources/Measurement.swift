import Foundation
import Darwin

struct Measurement: Equatable {
    var bytes: Int64 = 0
    var skipped = 0
    var items = 0
    var hasFolders = false

    mutating func add(_ size: Int64) {
        let (sum, overflow) = bytes.addingReportingOverflow(size)
        if overflow || size < 0 { skipped += 1 }
        else { bytes = sum; items += 1 }
    }
    var available: Bool { skipped == 0 || items > 0 }
}

struct Selection: Equatable {
    let urls: [URL]
    var missing: Int = 0
    var count: Int { urls.count + missing }
}

enum SizeText {
    static func label(_ value: String) -> String { "Общий размер: " + value }

    static func format(_ bytes: Int64, compact: Bool = false) -> String {
        let units = ["Б", "КБ", "МБ", "ГБ", "ТБ", "ПБ", "ЭБ"]
        var unit = 0
        var value = Double(bytes)
        while value >= 1000 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let digits = unit == 0 ? 0 : (compact ? (value < 10 ? 1 : 0) : (value < 10 ? 2 : 1))
        let scale = pow(10.0, Double(digits))
        if (value * scale).rounded() >= 1000 * scale, unit + 1 < units.count {
            value = 1
            unit += 1
        }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = digits
        formatter.roundingMode = .halfUp
        let text = formatter.string(from: NSNumber(value: value)) ?? String(bytes)
        return text + "\u{202F}" + units[unit]
    }
    static func exact(_ bytes: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: bytes)) ?? String(bytes)
    }
}

/// All filesystem work runs on a utility queue. The only shared state is cancellation.
final class ScanToken: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func cancel() { lock.withLock { stopped = true } }
    var cancelled: Bool { lock.withLock { stopped } }
}

enum SizeScanner {
    // Drop descendants of selected folders, even if Finder returned children first
    // (expanded list view and search results). Never standardize by resolving links.
    static func roots(_ urls: [URL], token: ScanToken) -> [URL] {
        let selected = Set(urls.map { $0.path })
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            if token.cancelled { return [] }
            let path = url.path
            guard seen.insert(path).inserted else { continue }
            var parent = (path as NSString).deletingLastPathComponent
            while !parent.isEmpty && parent != "/" && !selected.contains(parent) {
                parent = (parent as NSString).deletingLastPathComponent
            }
            if parent == path || !selected.contains(parent) { result.append(url) }
        }
        return result
    }

    static func measure(_ selection: Selection, token: ScanToken,
                        progress: (Measurement) -> Void = { _ in }) -> Measurement? {
        var result = Measurement(skipped: selection.missing)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .totalFileSizeKey]
        var lastUpdate = ProcessInfo.processInfo.systemUptime
        var visited = 0
        func report() {
            visited += 1
            if visited % 64 == 0 {
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastUpdate > 0.25 { progress(result); lastUpdate = now }
            }
        }
        // Finder shows logical size, not the number of blocks occupied on disk.
        func inspect(_ url: URL) -> Bool {
            do {
                let values = try url.resourceValues(forKeys: keys)
                if values.isSymbolicLink == true {
                    var info = stat()
                    if url.withUnsafeFileSystemRepresentation({ lstat($0!, &info) }) == 0 {
                        result.add(info.st_size)
                    } else { result.skipped += 1 }
                } else if values.isDirectory == true {
                    return true
                } else if let size = values.totalFileSize ?? values.fileSize {
                    result.add(Int64(size))
                } else { result.skipped += 1 }
            } catch { result.skipped += 1 }
            return false
        }

        for url in roots(selection.urls, token: token) {
            if token.cancelled { return nil }
            report()
            // Avoid reusing cached size values when a selected file is growing.
            let root = URL(fileURLWithPath: url.path, isDirectory: false)
            guard autoreleasepool(invoking: { inspect(root) }) else { continue }
            result.hasFolders = true
            guard let walker = FileManager.default.enumerator(at: root,
                includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in
                    result.skipped += 1
                    return !token.cancelled
                }) else {
                result.skipped += 1
                continue
            }
            // The Foundation URL enumerator does not follow symbolic links.
            while !token.cancelled {
                let advanced = autoreleasepool { () -> Bool in
                    guard let next = walker.nextObject() as? URL else { return false }
                    _ = inspect(next)
                    return true
                }
                if !advanced { break }
                report()
            }
        }
        return token.cancelled ? nil : result
    }
}
