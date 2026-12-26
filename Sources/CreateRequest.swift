import Foundation

/// Shared with the Finder Sync extension. Only a destination and a kind cross
/// the process boundary. The containing app always asks the user for a name.
struct CreateRequest: Equatable {
    enum Kind: String { case file, folder }
    let kind: Kind
    let directory: URL

    init?(kind: Kind, directory: URL) {
        guard directory.isFileURL, directory.host?.isEmpty != false,
              directory.path.hasPrefix("/"), !directory.path.contains("\0"),
              !directory.pathComponents.contains(".."),
              !directory.pathComponents.contains(".Trash"),
              !directory.pathComponents.contains(".Trashes") else { return nil }
        self.kind = kind
        self.directory = URL(fileURLWithPath: directory.path, isDirectory: true)
    }

    var url: URL {
        var components = URLComponents()
        components.scheme = "finer-create"
        components.host = kind.rawValue
        components.queryItems = [URLQueryItem(name: "directory", value: directory.path)]
        return components.url!
    }

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "finer-create", let host = components.host,
              let kind = Kind(rawValue: host), components.user == nil, components.password == nil,
              components.port == nil, components.fragment == nil, components.path.isEmpty,
              let query = components.queryItems, query.count == 1, query[0].name == "directory",
              let path = query[0].value, path.hasPrefix("/"), !path.hasPrefix("//"),
              path.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        self.init(kind: kind, directory: URL(fileURLWithPath: path, isDirectory: true))
    }

    /// The empty background targets the open directory. A single selected
    /// folder targets its contents. Other selections must share a parent.
    static func destination(container: URL?, items: [URL]?) -> URL? {
        guard let items else { return container }
        guard let first = items.first, items.allSatisfy(\.isFileURL) else { return nil }
        if items.count == 1 {
            let info = try? first.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if (info?.isDirectory ?? first.hasDirectoryPath) && info?.isPackage != true { return first }
        }
        let parent = first.deletingLastPathComponent()
        guard items.allSatisfy({ $0.deletingLastPathComponent() == parent }) else { return nil }
        return parent
    }
}
