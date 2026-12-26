import Foundation

enum PathError: LocalizedError {
    case empty
    case invalid
    case noBase
    case missing
    case file
    case changed
    case unavailable

    var errorDescription: String? {
        switch self {
        case .empty: return L10n.t(.pathErrorEmpty)
        case .invalid: return L10n.t(.pathErrorInvalid)
        case .noBase: return L10n.t(.pathErrorNoBase)
        case .missing: return L10n.t(.pathErrorMissing)
        case .file: return L10n.t(.pathErrorFile)
        case .changed: return L10n.t(.pathErrorChanged)
        case .unavailable: return L10n.t(.pathErrorUnavailable)
        }
    }
}

enum FolderPath {
    static func parse(_ text: String, relativeTo base: String?) throws -> String {
        var path = text.trimmingCharacters(in: .newlines)
        if path.first != "/" && path.first != "~" {
            path = path.trimmingCharacters(in: .whitespaces)
        }
        if path.count >= 2, let first = path.first, first == path.last,
           first == "\"" || first == "'" {
            path = String(path.dropFirst().dropLast())
        }
        guard !path.isEmpty else { throw PathError.empty }
        guard !path.utf8.contains(0) else { throw PathError.invalid }
        if path.lowercased().hasPrefix("file:") {
            guard !path.lowercased().contains("%00"), !path.lowercased().contains("%2f"),
                  let url = URL(string: path), url.isFileURL,
                  ["", "localhost"].contains(url.host?.lowercased() ?? ""),
                  url.user == nil, url.password == nil, url.port == nil,
                  url.query == nil, url.fragment == nil, url.path.hasPrefix("/"),
                  !url.path.utf8.contains(0) else { throw PathError.invalid }
            path = url.path
        } else if path.contains("://") && !path.hasPrefix("/") {
            throw PathError.invalid
        } else if path == "~" || path.hasPrefix("~/") {
            path = NSHomeDirectory() + String(path.dropFirst())
        } else if !path.hasPrefix("/") {
            guard let base, base.hasPrefix("/") else { throw PathError.noBase }
            path = base + "/" + path
        }

        // Treat ".." as Up in the address bar, including for non-existent intermediate folders.
        var parts = [Substring]()
        for part in path.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(part)
            }
        }
        return "/" + parts.joined(separator: "/")
    }

    static func directory(_ text: String, relativeTo base: String?) throws -> URL {
        let path = try parse(text, relativeTo: base)
        var directory = ObjCBool(false)
        guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else {
            throw PathError.missing
        }
        guard directory.boolValue else { throw PathError.file }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
