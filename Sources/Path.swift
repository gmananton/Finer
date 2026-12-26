import Foundation

enum PathError: String, LocalizedError {
    case empty = "Введите путь к папке."
    case invalid = "Укажите путь на Mac или локальный адрес file://."
    case noBase = "Здесь нужен полный путь, например ~/Downloads."
    case missing = "Папка не найдена или нет доступа."
    case file = "Это файл. Укажите папку."
    case changed = "Активное окно или папка изменились. Повторите переход."
    case unavailable = "Finder не смог открыть папку."

    var errorDescription: String? { rawValue }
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
