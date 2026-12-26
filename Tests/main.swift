import Foundation
import OSAKit
import Darwin

L10n.current = .ru

var checks = 0
func check(_ value: Bool, _ label: String) {
    guard value else { fatalError("Failed: \(label)") }
    checks += 1
}
func scan(_ urls: [URL]) -> Measurement {
    SizeScanner.measure(Selection(urls: urls), token: ScanToken())!
}
let fm = FileManager.default
let tmp = fm.temporaryDirectory.appendingPathComponent("FinerSelectionTests-\(UUID().uuidString)")
let dir = tmp.appendingPathComponent("Новая папка 📎")
let child = dir.appendingPathComponent("Folder.app/Contents")
try fm.createDirectory(at: child, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmp) }

let a = dir.appendingPathComponent("Тест с пробелами %: #.txt")
let b = child.appendingPathComponent("second\nline.dat")
let c = dir.appendingPathComponent(".hidden")
let z = tmp.appendingPathComponent("empty")
try Data(repeating: 1, count: 2500).write(to: a)
try Data(repeating: 1, count: 1_000_000).write(to: b)
try Data(repeating: 1, count: 123).write(to: c)
try Data().write(to: z)
check(scan([]).bytes == 0, "empty selection")
check(scan([a, b]).bytes == 1_002_500, "sum")
check(scan([a, a]).bytes == 2500, "duplicates")
check(scan([z]).bytes == 0 && scan([z]).available, "zero")
check(scan([dir]).bytes == 1_002_623, "directory includes packages and hidden files")
check(scan([a, child, dir, b]).bytes == 1_002_623, "expanded folder and descendants")
check(scan([dir, child, b, z]).items == 4, "overlapping roots")
check(scan([dir]).hasFolders && !scan([a]).hasFolders, "folder flag")
let missing = tmp.appendingPathComponent("removed")
let partial = scan([missing, a])
check(partial.skipped == 1 && partial.bytes == 2500 && partial.available, "partial")
check(!scan([missing]).available, "unreadable")
let link = dir.appendingPathComponent("loop")
try fm.createSymbolicLink(atPath: link.path, withDestinationPath: ".")
check(scan([link]).bytes == 1, "symlink itself")
check(scan([dir]).bytes == 1_002_624, "symlink ignored for recursion")
let broken = tmp.appendingPathComponent("broken")
try fm.createSymbolicLink(atPath: broken.path, withDestinationPath: "gone")
check(scan([broken]).bytes == 4, "broken symlink")
try Data(repeating: 1, count: 200).write(to: a)
check(scan([a]).bytes == 200, "fresh metadata")
let token = ScanToken()
token.cancel()
check(SizeScanner.measure(Selection(urls: [dir]), token: token) == nil, "cancel")
var tooMany = Measurement(bytes: .max)
tooMany.add(100)
check(tooMany.skipped == 1 && tooMany.bytes == .max, "overflow")
for (n, expected): (Int64,String) in [(0,"0 Б"),(999,"999 Б"),(1000,"1 КБ"),(12980,"13 КБ"),(3201000,"3,2 МБ"),(999_999,"1 МБ"),(1_250_000_000,"1,25 ГБ")] {
    check(SizeText.format(n).replacingOccurrences(of:"\u{202F}", with:" ") == expected, "format \(n)")
}
check(SizeText.label(SizeText.format(1_250_000)) == "Общий размер: 1,25\u{202F}МБ", "Russian label")
let model = SizeWindow(id: 1, bounds: CGRect(x: 288, y: 267, width: 920, height: 436), sidebar: 203, statusVisible: true)
let rect = Layout.sizeLabel(window: model, labelWidth: 72, modern: true)!
check(rect.midY == 267 + 13.5, "baseline")
check(rect.minX == 506 && rect.maxX < 288 + 203 + 717/2 - 135, "status area")
let strip = Layout.inline(window: model.bounds, chrome: .standard, modern: true)!
check(rect.maxY < strip.minY, "size and path do not overlap")
let off = SizeWindow(id: 1, bounds: model.bounds, sidebar: 203, statusVisible: false)
check(Layout.sizeLabel(window: off, labelWidth: 80, modern: true) == nil, "hidden")
let narrow = SizeWindow(id: 1, bounds: CGRect(x: 0, y: 50, width: 410, height: 420), sidebar: 200, statusVisible: true)
check(Layout.sizeLabel(window: narrow, labelWidth: 64, modern: true) == nil, "narrow")
let list = NSAppleEventDescriptor.list()
list.insert(NSAppleEventDescriptor(string: "file:///tmp/one%20two"), at: 1)
list.insert(.null(), at: 2)
let parsed = SelectionReader.parseSelection(list)
check(parsed.count == 2 && parsed.missing == 1 && parsed.urls.first?.lastPathComponent == "one two", "URL and missing")
let before = list.data
list.insert(NSAppleEventDescriptor(fileURL: b), at: 1)
list.remove(at: 2)
check(list.data != before && !before.isEmpty, "same count, different objects")
check(SelectionReader.parseSelection(list).urls.first?.path == b.path, "file URL")

let suite = "Finer.Tests." + UUID().uuidString
let storage = UserDefaults(suiteName: suite)!
defer { storage.removePersistentDomain(forName: suite) }
let features = Features(store: storage)
check(features.path && features.size && features.conflicts && features.switcher && features.deleteShortcuts,
      "all features enabled on first launch")
for state in 0..<32 {
    features.path = state & 1 == 1
    features.size = state & 2 == 2
    features.conflicts = state & 4 == 4
    features.switcher = state & 8 == 8
    features.deleteShortcuts = state & 16 == 16
    let restored = Features(store: UserDefaults(suiteName: suite)!)
    check(restored.path == (state & 1 == 1) && restored.size == (state & 2 == 2)
          && restored.conflicts == (state & 4 == 4) && restored.switcher == (state & 8 == 8)
          && restored.deleteShortcuts == (state & 16 == 16),
          "persistent independent checkboxes")
    check(restored.any == (state & 23 != 0) && restored.everything == (state != 0),
          "Finder features and all features")
    check(restored.needsAutomation == (state & 3 != 0), "automation gating")
    check(restored.needsAccessibility == (state & 28 != 0), "accessibility gating")
}
features.deleteShortcuts = false
storage.set(true, forKey: "askedAX")
check(features.accessPrompt(trusted: false, build: "3.1") == .reconnect, "legacy grant does not suppress recovery")
check(features.accessPrompt(trusted: false, build: "3.1") == .none, "no repeat after deferral")
check(features.accessPrompt(trusted: false, build: "3.1", explicit: true) == .reconnect, "explicit retry")
check(features.accessPrompt(trusted: true, build: "3.2") == .none, "approved update needs no prompt")
features.conflicts = false
features.switcher = false
check(features.accessPrompt(trusted: false, build: "3.3") == .none, "disabled features never prompt")
features.switcher = true
check(features.accessPrompt(trusted: false, build: "3.3") == .reconnect, "switcher alone needs accessibility")
features.conflicts = true
check(features.accessPrompt(trusted: false, build: "3.3") == .none, "same build is not asked twice")
features.conflicts = false
features.switcher = false
storage.removeObject(forKey: "askedAX")
storage.removeObject(forKey: "conflictAccessBuild")
features.conflicts = true
check(features.accessPrompt(trusted: false, build: "3.3") == .firstRun, "fresh installation")

// Screen Recording is only needed for window previews and is asked once per build.
storage.removeObject(forKey: "screenAccessBuild")
features.switcher = true
check(features.shouldRequestScreenAccess(trusted: false, build: "3.4"), "screen prompt on first run")
check(!features.shouldRequestScreenAccess(trusted: false, build: "3.4"), "screen prompt once per build")
check(features.shouldRequestScreenAccess(trusted: false, build: "3.4", explicit: true), "explicit screen retry")
check(!features.shouldRequestScreenAccess(trusted: true, build: "3.5"), "granted screen access needs no prompt")
check(!features.shouldRequestScreenAccess(trusted: false, build: "3.5"), "granted build is remembered")
features.switcher = false
check(!features.shouldRequestScreenAccess(trusted: false, build: "3.6", explicit: true), "disabled switcher never prompts")

// 404 x 111 point Finder window. The three buttons have different widths.
let screenshot = CGRect(x: 818, y: 654, width: 404, height: 111)
check(ConflictDialog.matchesFront(screenshot.offsetBy(dx: 1, dy: -1), screenshot), "AX geometry rounding")
check(!ConflictDialog.matchesFront(screenshot.offsetBy(dx: 70, dy: 0), screenshot), "ignore background dialog")
check(!ConflictDialog.matchesFront(model.bounds, screenshot), "ignore dimmed browser")
let russian = [
    ConflictControl(title: "Оставить оба", frame: CGRect(x: 928, y: 733, width: 94, height: 20)),
    ConflictControl(title: "Остановить", frame: CGRect(x: 1030, y: 733, width: 86, height: 20)),
    ConflictControl(title: "Заменить", frame: CGRect(x: 1124, y: 733, width: 86, height: 20))
]
let pair = ConflictRow.match(dialog: screenshot, buttons: russian, reserved: [])
check(pair?.frame == CGRect(x: 826, y: 733, width: 196, height: 20) && pair?.extraOnly == false,
      "Finder screenshot keeps all four choices on the same row")
let box = CGRect(x: 10, y: 122, width: 404, height: 111)
func row(_ a: String, _ b: String, _ c: String, reserve: [CGRect] = []) -> ConflictRow? {
    let labels = [a,b,c].enumerated().map { i, text in
        ConflictControl(title: text, frame: CGRect(x: 118 + 102 * i, y: 201, width: 94, height: 20))
    }
    return ConflictRow.match(dialog: box, buttons: labels, reserved: reserve)
}
for (a,b,c,expected) in [("Оставить оба","Остановить","Заменить",ConflictChoice.keep),
                        ("Пропустить","Остановить","Заменить",.skip),
                        ("Keep Both","Stop","Replace",.keep), ("Skip","Stop","Replace",.skip),
                        ("Beide behalten","Stoppen","Ersetzen",.keep),
                        ("Überspringen","Stoppen","Ersetzen",.skip),
                        ("Garder les deux","Arrêter","Remplacer",.keep),
                        ("Ignorer","Arrêter","Remplacer",.skip),
                        ("Guardar ambos","Detener","Reemplazar",.keep),
                        ("Omitir","Detener","Reemplazar",.skip),
                        ("Manter Ambos","Parar","Substituir",.keep),
                        ("Ignorar","Parar","Substituir",.skip),
                        ("両方とも残す","中止","置き換える",.keep),
                        ("スキップ","中止","置き換える",.skip),
                        ("保留两者","停止","替换",.keep),
                        ("跳过","停止","替换",.skip)] {
    let buttons = row(a,b,c)!
    check(buttons.current == expected && !buttons.extraOnly, "Finder conflict matching")
    check(buttons.frame.maxX == 212 && buttons.frame.minX >= box.minX + 6, "does not cover Stop or Replace")
    check(row(a,b,c,reserve: [CGRect(x:23,y:201,width:60,height:20)])!.extraOnly, "checkbox preserved")
}
check(row("Объединить","Остановить","Заменить") == nil, "merge stays native")
check(row("Заменить","Остановить","Пропустить") == nil, "unexpected order rejected")
check(row("Удалить","Остановить","Заменить") == nil, "unrelated alert rejected")
check(row("Оставить оба","Пропустить","Заменить") == nil, "not a three-button conflict")
check(ConflictChoice(title: "Заменить") == nil && ConflictChoice(title: "Stop") == nil, "no destructive action")
check(row("Zusammenführen","Stoppen","Ersetzen") == nil, "localized merge stays native")
check(row("Beide behalten","Stoppen","Ersetzen")?.labels == ConflictLabels(keep: "Beide behalten", skip: "Überspringen"),
      "labels follow Finder’s language")

// Every string in the interface is present in all languages, and the units
// and decimal separators follow the selected language.
for language in AppLanguage.allCases {
    for key in LocalizationKey.allCases {
        check(L10n.tables[language]?[key]?.isEmpty == false, "translation \(language.rawValue) \(key.rawValue)")
    }
}
check(AppLanguage.resolve("pt-BR") == .pt && AppLanguage.resolve("zh-Hans") == .zh &&
      AppLanguage.resolve("de-AT") == .de && AppLanguage.resolve("it-IT") == nil, "language identifiers")
let formats: [(AppLanguage, String)] = [
    (.ru, "1,25 МБ"), (.en, "1.25 MB"), (.de, "1,25 MB"), (.fr, "1,25 Mo"),
    (.es, "1,25 MB"), (.pt, "1,25 MB"), (.ja, "1.25 MB"), (.zh, "1.25 MB")
]
for (language, expected) in formats {
    L10n.current = language
    let value = SizeText.format(1_250_000).replacingOccurrences(of: "\u{202F}", with: " ")
    check(value == expected, "size format \(language.rawValue)")
}
L10n.current = .ru
check(SizeText.label("1\u{202F}МБ") == "Общий размер: 1\u{202F}МБ", "Russian label after language tests")
check(L10n.format(.feedbackNoFinderAccess, Int32(-1743)) == "Нет доступа к Finder (-1743)", "code interpolation")
print("OK · \(checks) size, selection, layout, permission, preference, localization and collision checks")
