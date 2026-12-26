import Foundation
import CoreGraphics

@main
struct Tests {
    static func main() throws {
        L10n.current = .ru
        let home = NSHomeDirectory()
        let examples: [(String, String?, String)] = [
            ("/", nil, "/"), ("~", nil, home), ("~/Downloads", nil, home + "/Downloads"),
            ("'~/Мои файлы'", nil, home + "/Мои файлы"),
            ("\"/папка с пробелами/#%!\"", nil, "/папка с пробелами/#%!"),
            ("  /abc\n", nil, "/abc"),
            ("/end /", nil, "/end "), ("/foo//bar/../.", nil, "/foo"),
            ("file:///tmp/one%20two/%23%25", nil, "/tmp/one two/#%"),
            ("file://localhost/Users/", nil, "/Users"),
            ("../Pictures", "/Users/test/Desktop", "/Users/test/Pictures"),
            ("./фото", "/", "/фото"), ("../../..", "/", "/"), ("..", "/a", "/"),
            ("a/b", "/Users", "/Users/a/b"), ("/tmp/$HOME/$(id)", nil, "/tmp/$HOME/$(id)")
        ]
        for (text, base, expected) in examples {
            let actual = try FolderPath.parse(text, relativeTo: base)
            precondition(actual == expected, "Unexpected path for \(text) -> \(actual)")
        }
        let invalid = ["", "    ", "../folder", "smb://server/share", "file://evil/path", "file:///a%00b",
                       "/a\0b", "https://example.com", "file:///tmp?search", "file:///tmp#anchor"]
        for text in invalid {
            precondition((try? FolderPath.parse(text, relativeTo: nil)) == nil, "Accepted \(text)")
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = temp.appendingPathComponent("Лето #1 % ' \"")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let file = dir.appendingPathComponent("file")
        try Data().write(to: file)
        let typed = try FolderPath.directory(dir.path, relativeTo: nil)
        let pasted = try FolderPath.directory(dir.absoluteString, relativeTo: nil)
        precondition(typed.path == dir.path && pasted.path == dir.path)
        do {
            _ = try FolderPath.directory(file.path, relativeTo: nil)
            fatalError("File accepted")
        } catch PathError.file {}
        do {
            _ = try FolderPath.directory("missing", relativeTo: dir.path)
            fatalError("Missing folder accepted")
        } catch PathError.missing {}
        let screen = CGRect(x: 0, y: 40, width: 1440, height: 830)
        let normal = CGRect(x: 260, y: 150, width: 920, height: 510)
        let maxed = Layout.position(window: screen, screen: screen, edge: .above)
        precondition(maxed.minY == screen.minY + Layout.statusHeight + Layout.inlineHeight + 8 && screen.contains(maxed))
        precondition(Layout.position(window: normal, screen: screen, edge: .above).minY == normal.maxY + 5)
        precondition(Layout.position(window: normal, screen: screen, edge: .below).maxY == normal.minY - 5)
        let top = normal.offsetBy(dx: 0, dy: screen.maxY - normal.maxY)
        let bottom = normal.offsetBy(dx: 0, dy: screen.minY - normal.minY)
        precondition(Layout.position(window: top, screen: screen, edge: .above).maxY < top.minY)
        precondition(Layout.position(window: bottom, screen: screen, edge: .below).minY > bottom.maxY)
        let second = screen.offsetBy(dx: -1440, dy: 120)
        let otherWindow = Layout.cocoaFrame(CGRect(x: -1500, y: -30, width: 550, height: 400), primaryHeight: 900)
        precondition(otherWindow.minY == 530)
        precondition(second.contains(Layout.position(window: otherWindow, screen: second, edge: .above)))
        let sample = CGRect(x: 450, y: 328, width: 1021, height: 553)
        let strip = Layout.inline(window: sample, chrome: .standard, modern: true)!
        precondition(strip.minX == 650 && strip.width == 813 && strip.height == 27)
        precondition(strip.minY - sample.minY == 28 && strip.maxY - sample.minY == 55)
        let legacy = Layout.inline(window: sample, chrome: .standard, modern: true, edge: .inside)!
        precondition(sample.maxY - legacy.maxY == 45 && sample.maxY - legacy.minY == 67)
        var noStatus = FinderChrome.standard
        noStatus.hasStatusBar = false
        let bottomRow = Layout.inline(window: sample, chrome: noStatus, modern: true)!
        precondition(bottomRow.minY == sample.minY + 3 && bottomRow.maxY == sample.minY + 27)
        for status in [true, false] {
            var noPath = FinderChrome.standard
            noPath.hasPathBar = false
            noPath.hasStatusBar = status
            precondition(Layout.inline(window: sample, chrome: noPath, modern: true) == nil)
            let external = Layout.position(window: normal, screen: screen, edge: .pathBar, chrome: noPath)
            precondition(external.maxY < normal.minY)
            let maximized = Layout.position(window: screen, screen: screen, edge: .pathBar, chrome: noPath)
            precondition(maximized.minX >= screen.minX + noPath.sidebar)
            precondition(maximized.minY >= screen.minY + (status ? Layout.statusHeight : 0))
        }
        for w: CGFloat in [0, 144, 192, 230, 320, 455, 580] {
            let style = FinderChrome(sidebar: w, hasToolbar: true, hasCaptions: true)
            for width in stride(from: 320, through: 1890, by: 10) {
                let rect = CGRect(x: -400, y: 102, width: width, height: 450)
                if let bar = Layout.inline(window: rect, chrome: style, modern: true) {
                    precondition(bar.minX >= rect.minX + w + 8 && rect.maxX - bar.maxX == 8)
                    precondition(rect.contains(bar) && bar.width >= 176)
                    precondition(bar.minY == rect.minY + 28 && bar.maxY == rect.minY + 55)
                    precondition(Layout.inline(window: rect.offsetBy(dx: 42, dy: -45), chrome: style, modern: true)
                                    == bar.offsetBy(dx: 42, dy: -45))
                } else {
                    precondition(CGFloat(width) - w < 192)
                }
            }
        }
        for style in [FinderChrome(sidebar: 192, hasToolbar: false, hasCaptions: true),
                      FinderChrome(sidebar: 192, hasToolbar: true, hasCaptions: false)] {
            precondition(Layout.inline(window: sample, chrome: style, modern: true, edge: .inside) == nil)
            precondition(Layout.inline(window: sample, chrome: style, modern: true) == strip)
        }
        print("OK • \(examples.count) paths, \(invalid.count) invalid inputs, 4 filesystem checks, 7 display checks, 1106 window and sidebar combinations")
    }
}
