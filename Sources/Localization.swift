import Foundation
/// Languages supported by the Finer interface. The raw value is the value stored in defaults.
enum AppLanguage: String, CaseIterable {
    case ru, en, de, fr, es, pt, ja, zh

    /// The language name as written in that language.
    var endonym: String {
        switch self {
        case .ru: return "Русский"
        case .en: return "English"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .es: return "Español"
        case .pt: return "Português"
        case .ja: return "日本語"
        case .zh: return "简体中文"
        }
    }

    /// The locale used for number separators and decimal digits in the interface.
    var localeIdentifier: String {
        switch self {
        case .ru: return "ru_RU"
        case .en: return "en_US"
        case .de: return "de_DE"
        case .fr: return "fr_FR"
        case .es: return "es_ES"
        case .pt: return "pt_BR"
        case .ja: return "ja_JP"
        case .zh: return "zh_CN"
        }
    }

    /// Localized byte units from bytes to exabytes.
    var byteUnits: [String] {
        switch self {
        case .ru: return ["Б", "КБ", "МБ", "ГБ", "ТБ", "ПБ", "ЭБ"]
        case .fr: return ["o", "Ko", "Mo", "Go", "To", "Po", "Eo"]
        default: return ["B", "KB", "MB", "GB", "TB", "PB", "EB"]
        }
    }

    /// Match a BCP-47 identifier such as en-US, pt-BR or zh-Hans.
    static func resolve(_ identifier: String) -> AppLanguage? {
        let normalized = identifier.lowercased().replacingOccurrences(of: "_", with: "-")
        let prefix = normalized.split(separator: "-").first.map(String.init) ?? normalized
        switch prefix {
        case "ru": return .ru
        case "en": return .en
        case "de": return .de
        case "fr": return .fr
        case "es": return .es
        case "pt": return .pt
        case "ja": return .ja
        case "zh": return .zh
        default: return nil
        }
    }

    /// The first supported language in the user’s preferred-language list.
    static func system() -> AppLanguage {
        for identifier in Locale.preferredLanguages {
            if let language = resolve(identifier) { return language }
        }
        return .en
    }
}

/// Stable keys for every string shown by the Finer interface.
enum LocalizationKey: String, CaseIterable {
    case feedbackConnecting
    case feedbackOpenFinderWindow
    case feedbackNoFinderAccess
    case feedbackSelectFolderWindow
    case feedbackConnected
    case feedbackEnablePathBar
    case feedbackNoRoom
    case finderErrorAccess
    case finderErrorCode
    case menuNoAccessButtons
    case menuNoAccessSwitcher
    case menuNoAccessPreviews
    case menuConnectFinder
    case menuPath
    case menuSize
    case menuConflicts
    case menuSwitcher
    case menuDelete
    case menuNoAccessDelete
    case manageCreate
    case accessibilityTitleFiles
    case create
    case createFolder
    case createFile
    case newFolder
    case newFile
    case cancelCreation
    case helpFiles
    case menuCopySizeBytes
    case menuRecount
    case menuPathSettings
    case placementAboveStatusBar
    case placementInsteadOfCaptions
    case placementAboveWindow
    case placementBelowWindow
    case menuOnlyWithOptionD
    case menuSelectPathWithOptionD
    case menuOpenFinder
    case menuPause
    case menuResume
    case menuStartAtLogin
    case menuHowToUse
    case menuQuit
    case menuLanguage
    case languageSystem
    case accessibilityTitleBoth
    case accessibilityTitleSwitcher
    case accessibilityTitleButtons
    case accessibilityBodyModern
    case accessibilityBodyLegacy
    case openSettings
    case copyPathAndOpenSettings
    case later
    case screenAccessTitle
    case screenAccessBody
    case automationTitle
    case automationBody
    case loginErrorTitle
    case loginErrorBody
    case helpPathTitle
    case helpPathBody
    case helpSizeTitle
    case helpSizeBody
    case helpConflictTitle
    case helpConflictBody
    case helpSwitcherTitle
    case helpSwitcherBody
    case gotIt
    case alertOK
    case pathUp
    case pathCopyAll
    case pathGo
    case pathAccessibility
    case pathPlaceholder
    case pathErrorEmpty
    case pathErrorInvalid
    case pathErrorNoBase
    case pathErrorMissing
    case pathErrorFile
    case pathErrorChanged
    case pathErrorUnavailable
    case sizeLabel
    case sizeSelectFiles
    case sizeCounting
    case sizeUnavailable
    case sizeNoAccess
    case sizeNotAvailableShort
    case sizeSelectedCount
    case sizeSkippedCount
    case switchPreviewHint
    case switchSelected
    case switchPanelLabel
    case applicationFallback
    case conflictKeepBoth
    case conflictSkip
    case conflictPanelTitle
}

enum L10n {
    /// The active interface language. Main sets this from the saved preference.
    static var current: AppLanguage = AppLanguage.system()

    /// The language saved in the user defaults, or the system choice.
    static func stored(in defaults: UserDefaults) -> AppLanguage {
        if let raw = defaults.string(forKey: "language"), let language = AppLanguage(rawValue: raw) {
            return language
        }
        return AppLanguage.system()
    }

    static var locale: Locale { Locale(identifier: current.localeIdentifier) }
    static var units: [String] { current.byteUnits }
    static var byteUnit: String { units[0] }

    static func t(_ key: LocalizationKey) -> String {
        tables[current]?[key] ?? tables[.en]?[key] ?? key.rawValue
    }

    /// Format a localized template with CVarArg values. Numbers here are
    /// codes and counts, not measurements, so they stay ungrouped.
    static func format(_ key: LocalizationKey, _ arguments: CVarArg...) -> String {
        String(format: t(key), arguments: arguments)
    }

    static let tables: [AppLanguage: [LocalizationKey: String]] = [
        .ru: [
            .feedbackConnecting: "Подключение к Finder…",
            .feedbackOpenFinderWindow: "Откройте окно Finder",
            .feedbackNoFinderAccess: "Нет доступа к Finder (%d)",
            .feedbackSelectFolderWindow: "Выберите окно папки в Finder",
            .feedbackConnected: "Подключено к Finder",
            .feedbackEnablePathBar: "В Finder включите строку пути (⌥⌘P)",
            .feedbackNoRoom: "Недостаточно места в окне",
            .finderErrorAccess: "Нет разрешения на управление Finder.",
            .finderErrorCode: "Ошибка Finder (%d).",
            .menuNoAccessButtons: "Нет доступа к кнопкам Finder…",
            .menuNoAccessSwitcher: "Нет доступа к переключению окон…",
            .menuNoAccessPreviews: "Нет доступа к превью окон…",
            .menuConnectFinder: "Подключить Finder",
            .menuPath: "Строка пути",
            .menuSize: "Размер выделенных файлов",
            .menuConflicts: "Четыре кнопки при совпадении",
            .menuSwitcher: "Переключение окон по ⌘Tab",
            .menuDelete: "Удаление по Delete и ⇧Delete",
            .menuNoAccessDelete: "Нет доступа к удалению по клавише…",
            .manageCreate: "Пункт «Создать» в Finder…",
            .accessibilityTitleFiles: "Для команд Finder нужен универсальный доступ",
            .create: "Создать",
            .createFolder: "Папку…",
            .createFile: "Файл…",
            .newFolder: "Новая папка",
            .newFile: "Новый файл",
            .cancelCreation: "Отмена",
            .helpFiles: "Delete перемещает выделенные объекты в Корзину. ⇧Delete удаляет их без Корзины после подтверждения в Finder. Включите расширение Finer в настройках Finder, чтобы создавать папки и файлы через контекстное меню.",
            .menuCopySizeBytes: "Скопировать размер в байтах",
            .menuRecount: "Пересчитать",
            .menuPathSettings: "Настройки строки пути",
            .placementAboveStatusBar: "Над строкой состояния",
            .placementInsteadOfCaptions: "Вместо подписей кнопок",
            .placementAboveWindow: "Над окном",
            .placementBelowWindow: "Под окном",
            .menuOnlyWithOptionD: "Показывать только по ⌥D",
            .menuSelectPathWithOptionD: "Выделять путь по ⌥D",
            .menuOpenFinder: "Открыть Finder",
            .menuPause: "Приостановить",
            .menuResume: "Возобновить",
            .menuStartAtLogin: "Запускать при входе",
            .menuHowToUse: "Как пользоваться…",
            .menuQuit: "Завершить Finer",
            .menuLanguage: "Язык",
            .languageSystem: "Как в системе",
            .accessibilityTitleBoth: "Для переключения окон и кнопок нужен универсальный доступ",
            .accessibilityTitleSwitcher: "Для переключения окон нужен универсальный доступ",
            .accessibilityTitleButtons: "Для четырёх кнопок нужен универсальный доступ",
            .accessibilityBodyModern: "macOS не разрешает этой копии Finer управлять окнами и кнопками других программ. Откройте «Конфиденциальность и безопасность» → «Управление устройством и доступ к данным» и включите переключатель Finer.\n\nПосле обновления Finer в списке может остаться разрешение прежней сборки. Если включённый переключатель не действует, выберите строку Finer и нажмите «Удалить». Затем снова откройте этот пункт меню Finer и нажмите «Открыть настройки»: macOS запросит доступ заново — включите Finer в списке.",
            .accessibilityBodyLegacy: "macOS не разрешает этой копии Finer управлять окнами и кнопками других программ. Включите Finer в разделе «Конфиденциальность и безопасность» → «Универсальный доступ».\n\nЕсли доступ уже включён, удалите старую запись Finer или Findelier кнопкой «−» и добавьте текущую копию через «+». Чтобы найти её, скопируйте путь кнопкой ниже. В окне выбора нажмите ⇧⌘G, затем ⌘V и Return.",
            .openSettings: "Открыть настройки",
            .copyPathAndOpenSettings: "Скопировать путь и открыть настройки",
            .later: "Позже",
            .screenAccessTitle: "Для превью окон нужно разрешение на запись экрана",
            .screenAccessBody: "Finer показывает миниатюры окон в переключателе по ⌘Tab. Для этого включите Finer в разделе «Конфиденциальность и безопасность» → «Запись экрана и системного звука». Если macOS попросит завершить Finer после включения, согласитесь и откройте его снова.\n\nПосле обновления Finer в списке может остаться запись прежней сборки. Если превью не появляются, выберите строку Finer и нажмите «Удалить», затем перезапустите Finer и разрешите запись экрана заново.",
            .automationTitle: "Разрешите Finer управлять Finder",
            .automationBody: "В разделе «Конфиденциальность и безопасность» → «Автоматизация» включите Finder для Finer. Затем нажмите на значок с улыбкой-ползунком в строке меню и выберите «Подключить Finder».",
            .loginErrorTitle: "Не удалось изменить автозапуск",
            .loginErrorBody: "Переместите Finer в «Программы» и откройте его оттуда. Автозапуск можно настроить в разделе «Основные» → «Объекты входа и расширения».",
            .helpPathTitle: "Строка пути",
            .helpPathBody: "Клик или ⌥D выделяет адрес. ⌘C копирует выделенный текст, Enter открывает папку, Esc отменяет ввод. Удерживайте ⌥ вне поля, чтобы увидеть исходный путь Finder.",
            .helpSizeTitle: "Размер выделения",
            .helpSizeBody: "Выделите объекты в Finder. Общая сумма появится внизу, а в узком окне — рядом со значком Finer. Точное число байтов и пересчёт доступны в меню. Знак ≥ означает, что часть объектов недоступна.",
            .helpConflictTitle: "Совпадение имён",
            .helpConflictBody: "В диалогах копирования и перемещения Finer разделяет действия «Оставить оба» и «Пропустить». Для этого включите Finer в разделе «Универсальный доступ» в настройках конфиденциальности. Кнопки «Остановить» и «Заменить» остаются штатными. Esc в таком диалоге нажимает «Остановить» и отменяет операцию целиком.",
            .helpSwitcherTitle: "Переключение окон",
            .helpSwitcherBody: "⌘Tab открывает все окна всех программ, в том числе несколько окон одного приложения. Удерживайте ⌘ и нажимайте Tab, чтобы двигаться вперёд, Shift+Tab — назад, стрелки тоже работают. Отпустите ⌘, чтобы перейти к выбранному окну, Esc отменяет. Для миниатюр разрешите Finer запись экрана.",
            .gotIt: "Понятно",
            .alertOK: "ОК",
            .pathUp: "На уровень выше",
            .pathCopyAll: "Скопировать весь путь",
            .pathGo: "Перейти в папку (Return)",
            .pathAccessibility: "Путь к папке",
            .pathPlaceholder: "Введите путь к папке",
            .pathErrorEmpty: "Введите путь к папке.",
            .pathErrorInvalid: "Укажите путь на Mac или локальный адрес file://.",
            .pathErrorNoBase: "Здесь нужен полный путь, например ~/Downloads.",
            .pathErrorMissing: "Папка не найдена или нет доступа.",
            .pathErrorFile: "Это файл. Укажите папку.",
            .pathErrorChanged: "Активное окно или папка изменились. Повторите переход.",
            .pathErrorUnavailable: "Finder не смог открыть папку.",
            .sizeLabel: "Общий размер: %@",
            .sizeSelectFiles: "Выделите файлы в Finder",
            .sizeCounting: "Подсчёт…",
            .sizeUnavailable: "Размер недоступен",
            .sizeNoAccess: "Нет доступа",
            .sizeNotAvailableShort: "Н/Д",
            .sizeSelectedCount: "Выбрано: %ld",
            .sizeSkippedCount: "Пропущено: %ld",
            .switchPreviewHint: "Превью окон — разрешите Finer запись экрана",
            .switchSelected: "Выбрано",
            .switchPanelLabel: "Finer — переключение окон",
            .applicationFallback: "Приложение",
            .conflictKeepBoth: "Оставить оба",
            .conflictSkip: "Пропустить",
            .conflictPanelTitle: "Finer · Совпадение имён",
        ],
        .en: [
            .feedbackConnecting: "Connecting to Finder…",
            .feedbackOpenFinderWindow: "Open a Finder window",
            .feedbackNoFinderAccess: "No access to Finder (%d)",
            .feedbackSelectFolderWindow: "Select a folder window in Finder",
            .feedbackConnected: "Connected to Finder",
            .feedbackEnablePathBar: "Turn on the path bar in Finder (⌥⌘P)",
            .feedbackNoRoom: "Not enough room in the window",
            .finderErrorAccess: "No permission to control Finder.",
            .finderErrorCode: "Finder error (%d).",
            .menuNoAccessButtons: "No access to Finder buttons…",
            .menuNoAccessSwitcher: "No access to window switching…",
            .menuNoAccessPreviews: "No access to window previews…",
            .menuConnectFinder: "Connect Finder",
            .menuPath: "Path bar",
            .menuSize: "Size of selected items",
            .menuConflicts: "Four buttons for name conflicts",
            .menuSwitcher: "Window switching with ⌘Tab",
            .menuDelete: "Delete and ⇧Delete in Finder",
            .menuNoAccessDelete: "No access to Delete shortcuts…",
            .manageCreate: "Create menu in Finder…",
            .accessibilityTitleFiles: "Finder shortcuts need Accessibility access",
            .create: "Create",
            .createFolder: "Folder…",
            .createFile: "File…",
            .newFolder: "New Folder",
            .newFile: "New File",
            .cancelCreation: "Cancel",
            .helpFiles: "Delete moves the selection to the Trash. ⇧Delete asks Finder to delete it permanently after confirmation. Enable the Finer extension in Finder extension settings to create folders and files from the context menu.",
            .menuCopySizeBytes: "Copy size in bytes",
            .menuRecount: "Recount",
            .menuPathSettings: "Path bar settings",
            .placementAboveStatusBar: "Above the status bar",
            .placementInsteadOfCaptions: "Instead of button captions",
            .placementAboveWindow: "Above the window",
            .placementBelowWindow: "Below the window",
            .menuOnlyWithOptionD: "Show only with ⌥D",
            .menuSelectPathWithOptionD: "Select path with ⌥D",
            .menuOpenFinder: "Open Finder",
            .menuPause: "Pause",
            .menuResume: "Resume",
            .menuStartAtLogin: "Launch at login",
            .menuHowToUse: "How to use…",
            .menuQuit: "Quit Finer",
            .menuLanguage: "Language",
            .languageSystem: "System",
            .accessibilityTitleBoth: "Accessibility access is required for window switching and buttons",
            .accessibilityTitleSwitcher: "Accessibility access is required for window switching",
            .accessibilityTitleButtons: "Accessibility access is required for the four buttons",
            .accessibilityBodyModern: "macOS does not allow this copy of Finer to control windows and buttons of other apps. Open “Privacy & Security” → “Device Control and Data Access” and turn on the Finer switch.\n\nAfter updating Finer, the list may still hold the permission from a previous build. If the switch is on but does nothing, select the Finer entry and click “Delete”. Then open this Finer menu item again and choose “Open Settings”: macOS will ask for access again — turn on Finer in the list.",
            .accessibilityBodyLegacy: "macOS does not allow this copy of Finer to control windows and buttons of other apps. Turn on Finer in “Privacy & Security” → “Accessibility”.\n\nIf access is already on, remove the old Finer or Findelier entry with the “−” button and add this copy with “+”. To locate it, copy the path with the button below. In the file picker press ⇧⌘G, then ⌘V and Return.",
            .openSettings: "Open Settings",
            .copyPathAndOpenSettings: "Copy Path and Open Settings",
            .later: "Later",
            .screenAccessTitle: "Screen Recording permission is required for window previews",
            .screenAccessBody: "Finer shows window thumbnails in the ⌘Tab switcher. To do this, turn on Finer in “Privacy & Security” → “Screen & System Audio Recording”. If macOS asks you to finish Finer after enabling it, agree and open it again.\n\nAfter updating Finer, the list may still hold an entry from a previous build. If previews do not appear, select the Finer entry and click “Delete”, then restart Finer and allow screen recording again.",
            .automationTitle: "Allow Finer to control Finder",
            .automationBody: "In “Privacy & Security” → “Automation”, turn on Finder for Finer. Then click the smile-slider icon in the menu bar and choose “Connect Finder”.",
            .loginErrorTitle: "Could not change the login item",
            .loginErrorBody: "Move Finer to “Applications” and open it from there. You can set up launch at login in “System Settings” → “General” → “Login Items & Extensions”.",
            .helpPathTitle: "Path bar",
            .helpPathBody: "Click or press ⌥D to select the address. ⌘C copies the selected text, Return opens the folder, Esc cancels editing. Hold ⌥ outside the field to see Finder’s original path.",
            .helpSizeTitle: "Selection size",
            .helpSizeBody: "Select items in Finder. The total appears at the bottom, or next to the Finer icon in a narrow window. The exact byte count and Recount are available in the menu. A ≥ sign means some items are unavailable.",
            .helpConflictTitle: "Name conflicts",
            .helpConflictBody: "In copy and move dialogs, Finer separates “Keep Both” and “Skip”. To use this, turn on Finer in Accessibility in Privacy & Security. “Stop” and “Replace” remain the system buttons. Esc in that dialog presses “Stop” and cancels the whole operation.",
            .helpSwitcherTitle: "Window switching",
            .helpSwitcherBody: "⌘Tab opens all windows of all apps, including multiple windows of one app. Hold ⌘ and press Tab to move forward, Shift+Tab to go back; the arrow keys work too. Release ⌘ to switch to the selected window, Esc cancels. Allow Finer to record the screen for window previews.",
            .gotIt: "Got it",
            .alertOK: "OK",
            .pathUp: "Up one level",
            .pathCopyAll: "Copy entire path",
            .pathGo: "Go to folder (Return)",
            .pathAccessibility: "Path to folder",
            .pathPlaceholder: "Enter a folder path",
            .pathErrorEmpty: "Enter a folder path.",
            .pathErrorInvalid: "Enter a path on this Mac or a local file:// address.",
            .pathErrorNoBase: "A full path is required here, for example ~/Downloads.",
            .pathErrorMissing: "Folder not found or access unavailable.",
            .pathErrorFile: "That’s a file. Enter a folder.",
            .pathErrorChanged: "The active window or folder changed. Try again.",
            .pathErrorUnavailable: "Finder couldn’t open the folder.",
            .sizeLabel: "Total size: %@",
            .sizeSelectFiles: "Select files in Finder",
            .sizeCounting: "Counting…",
            .sizeUnavailable: "Size unavailable",
            .sizeNoAccess: "No access",
            .sizeNotAvailableShort: "N/A",
            .sizeSelectedCount: "Selected: %ld",
            .sizeSkippedCount: "Skipped: %ld",
            .switchPreviewHint: "Window previews — allow Finer to record the screen",
            .switchSelected: "Selected",
            .switchPanelLabel: "Finer — window switcher",
            .applicationFallback: "Application",
            .conflictKeepBoth: "Keep Both",
            .conflictSkip: "Skip",
            .conflictPanelTitle: "Finer · Name Conflict",
        ],
        .de: [
            .feedbackConnecting: "Verbindung zu Finder wird hergestellt…",
            .feedbackOpenFinderWindow: "Öffne ein Finder-Fenster",
            .feedbackNoFinderAccess: "Kein Zugriff auf Finder (%d)",
            .feedbackSelectFolderWindow: "Wähle ein Ordnerfenster im Finder",
            .feedbackConnected: "Mit Finder verbunden",
            .feedbackEnablePathBar: "Aktiviere im Finder die Pfadleiste (⌥⌘P)",
            .feedbackNoRoom: "Zu wenig Platz im Fenster",
            .finderErrorAccess: "Keine Berechtigung zur Steuerung von Finder.",
            .finderErrorCode: "Finder-Fehler (%d).",
            .menuNoAccessButtons: "Kein Zugriff auf Finder-Schaltflächen…",
            .menuNoAccessSwitcher: "Kein Zugriff auf Fensterwechsel…",
            .menuNoAccessPreviews: "Kein Zugriff auf Fenstervorschauen…",
            .menuConnectFinder: "Finder verbinden",
            .menuPath: "Pfadleiste",
            .menuSize: "Größe ausgewählter Objekte",
            .menuConflicts: "Vier Schaltflächen bei Namenskonflikten",
            .menuSwitcher: "Fensterwechsel mit ⌘Tab",
            .menuDelete: "Löschen mit Delete und ⇧Delete",
            .menuNoAccessDelete: "Kein Zugriff auf die Löschtasten…",
            .manageCreate: "Menü „Erstellen“ im Finder…",
            .accessibilityTitleFiles: "Finder-Befehle benötigen Zugriff auf Bedienungshilfen",
            .create: "Erstellen",
            .createFolder: "Ordner…",
            .createFile: "Datei…",
            .newFolder: "Neuer Ordner",
            .newFile: "Neue Datei",
            .cancelCreation: "Abbrechen",
            .helpFiles: "Delete legt die Auswahl in den Papierkorb. ⇧Delete löscht sie nach Bestätigung im Finder endgültig. Aktiviere Finer in den Finder-Erweiterungen, um Ordner und Dateien über das Kontextmenü zu erstellen.",
            .menuCopySizeBytes: "Größe in Bytes kopieren",
            .menuRecount: "Neu berechnen",
            .menuPathSettings: "Pfadleisten-Einstellungen",
            .placementAboveStatusBar: "Über der Statusleiste",
            .placementInsteadOfCaptions: "Statt der Schaltflächenbeschriftungen",
            .placementAboveWindow: "Über dem Fenster",
            .placementBelowWindow: "Unter dem Fenster",
            .menuOnlyWithOptionD: "Nur mit ⌥D einblenden",
            .menuSelectPathWithOptionD: "Pfad mit ⌥D auswählen",
            .menuOpenFinder: "Finder öffnen",
            .menuPause: "Pausieren",
            .menuResume: "Fortsetzen",
            .menuStartAtLogin: "Bei der Anmeldung öffnen",
            .menuHowToUse: "Verwendung…",
            .menuQuit: "Finer beenden",
            .menuLanguage: "Sprache",
            .languageSystem: "System",
            .accessibilityTitleBoth: "Für Fensterwechsel und Schaltflächen ist Bedienungshilfen-Zugriff erforderlich",
            .accessibilityTitleSwitcher: "Für den Fensterwechsel ist Bedienungshilfen-Zugriff erforderlich",
            .accessibilityTitleButtons: "Für die vier Schaltflächen ist Bedienungshilfen-Zugriff erforderlich",
            .accessibilityBodyModern: "macOS erlaubt dieser Kopie von Finer nicht, Fenster und Schaltflächen anderer Programme zu steuern. Öffne „Datenschutz & Sicherheit“ → „Gerätesteuerung und Datenzugriff“ und aktiviere den Schalter für Finer.\n\nNach einer Aktualisierung von Finer kann die Liste noch die Berechtigung einer früheren Version enthalten. Wenn der Schalter aktiv ist, aber nichts bewirkt, wähle den Eintrag Finer aus und klicke auf „Löschen“. Öffne dann diesen Menüpunkt von Finer erneut und wähle „Einstellungen öffnen“: macOS fragt erneut nach dem Zugriff – aktiviere Finer in der Liste.",
            .accessibilityBodyLegacy: "macOS erlaubt dieser Kopie von Finer nicht, Fenster und Schaltflächen anderer Programme zu steuern. Aktiviere Finer unter „Datenschutz & Sicherheit“ → „Bedienungshilfen“.\n\nWenn der Zugriff bereits aktiv ist, entferne den alten Eintrag Finer oder Findelier mit „−“ und füge diese Kopie mit „+“ hinzu. Um sie zu finden, kopiere den Pfad mit der Schaltfläche unten. Drücke im Dateiauswahlfenster ⇧⌘G, dann ⌘V und Return.",
            .openSettings: "Einstellungen öffnen",
            .copyPathAndOpenSettings: "Pfad kopieren und Einstellungen öffnen",
            .later: "Später",
            .screenAccessTitle: "Für Fenstervorschauen ist die Berechtigung zur Bildschirmaufnahme erforderlich",
            .screenAccessBody: "Finer zeigt Miniaturbilder von Fenstern im ⌘Tab-Wechsel. Aktiviere dazu Finer unter „Datenschutz & Sicherheit“ → „Aufnahme von Bildschirm & Systemaudio“. Wenn macOS dich bittet, Finer nach der Aktivierung zu beenden, stimme zu und öffne es erneut.\n\nNach einer Aktualisierung von Finer kann die Liste noch einen Eintrag einer früheren Version enthalten. Wenn keine Vorschauen erscheinen, wähle den Eintrag Finer aus und klicke auf „Löschen“, starte Finer neu und erlaube die Bildschirmaufnahme erneut.",
            .automationTitle: "Erlaube Finer, Finder zu steuern",
            .automationBody: "Aktiviere Finer unter „Datenschutz & Sicherheit“ → „Automation“ für Finder. Klicke dann in der Menüleiste auf das Finer-Symbol und wähle „Finder verbinden“.",
            .loginErrorTitle: "Anmeldeobjekt konnte nicht geändert werden",
            .loginErrorBody: "Verschiebe Finer in den Ordner „Programme“ und öffne es von dort. Die Anmeldung kannst du unter „Systemeinstellungen“ → „Allgemein“ → „Anmeldeobjekte & Erweiterungen“ einrichten.",
            .helpPathTitle: "Pfadleiste",
            .helpPathBody: "Klicke oder drücke ⌥D, um die Adresse auszuwählen. ⌘C kopiert den ausgewählten Text, Return öffnet den Ordner, Esc bricht die Eingabe ab. Halte ⌥ außerhalb des Felds gedrückt, um den ursprünglichen Finder-Pfad zu sehen.",
            .helpSizeTitle: "Größe der Auswahl",
            .helpSizeBody: "Wähle Objekte im Finder aus. Die Gesamtsumme erscheint unten oder in einem schmalen Fenster neben dem Finer-Symbol. Die genaue Bytezahl und „Neu berechnen“ findest du im Menü. Ein Zeichen ≥ bedeutet, dass einige Objekte nicht verfügbar sind.",
            .helpConflictTitle: "Namenskonflikte",
            .helpConflictBody: "In Dialogen zum Kopieren und Bewegen trennt Finer „Beide behalten“ und „Überspringen“. Aktiviere dafür Finer unter „Bedienungshilfen“ in den Datenschutzeinstellungen. „Stoppen“ und „Ersetzen“ bleiben die System-Schaltflächen. Esc in diesem Dialog drückt „Stoppen“ und bricht den gesamten Vorgang ab.",
            .helpSwitcherTitle: "Fensterwechsel",
            .helpSwitcherBody: "⌘Tab öffnet alle Fenster aller Programme, auch mehrere Fenster desselben Programms. Halte ⌘ gedrückt und drücke Tab für vorwärts, Shift+Tab für rückwärts; die Pfeiltasten funktionieren ebenfalls. Lass ⌘ los, um zum ausgewählten Fenster zu wechseln, Esc bricht ab. Erlaube Finer die Bildschirmaufnahme für Fenstervorschauen.",
            .gotIt: "Verstanden",
            .alertOK: "OK",
            .pathUp: "Eine Ebene nach oben",
            .pathCopyAll: "Gesamten Pfad kopieren",
            .pathGo: "Zum Ordner wechseln (Return)",
            .pathAccessibility: "Pfad zum Ordner",
            .pathPlaceholder: "Ordnerpfad eingeben",
            .pathErrorEmpty: "Gib einen Ordnerpfad ein.",
            .pathErrorInvalid: "Gib einen Pfad auf diesem Mac oder eine lokale file://-Adresse ein.",
            .pathErrorNoBase: "Hier ist ein vollständiger Pfad nötig, zum Beispiel ~/Downloads.",
            .pathErrorMissing: "Ordner nicht gefunden oder Zugriff nicht möglich.",
            .pathErrorFile: "Das ist eine Datei. Gib einen Ordner an.",
            .pathErrorChanged: "Aktives Fenster oder Ordner hat sich geändert. Versuche es erneut.",
            .pathErrorUnavailable: "Finder konnte den Ordner nicht öffnen.",
            .sizeLabel: "Gesamtgröße: %@",
            .sizeSelectFiles: "Wähle Dateien im Finder aus",
            .sizeCounting: "Wird berechnet…",
            .sizeUnavailable: "Größe nicht verfügbar",
            .sizeNoAccess: "Kein Zugriff",
            .sizeNotAvailableShort: "k. A.",
            .sizeSelectedCount: "Ausgewählt: %ld",
            .sizeSkippedCount: "Übersprungen: %ld",
            .switchPreviewHint: "Fenstervorschauen – erlaube Finer die Bildschirmaufnahme",
            .switchSelected: "Ausgewählt",
            .switchPanelLabel: "Finer — Fensterwechsel",
            .applicationFallback: "Programm",
            .conflictKeepBoth: "Beide behalten",
            .conflictSkip: "Überspringen",
            .conflictPanelTitle: "Finer · Namenskonflikt",
        ],
        .fr: [
            .feedbackConnecting: "Connexion à Finder…",
            .feedbackOpenFinderWindow: "Ouvrez une fenêtre Finder",
            .feedbackNoFinderAccess: "Pas d’accès à Finder (%d)",
            .feedbackSelectFolderWindow: "Sélectionnez une fenêtre de dossier dans Finder",
            .feedbackConnected: "Connecté à Finder",
            .feedbackEnablePathBar: "Activez la barre de chemin dans Finder (⌥⌘P)",
            .feedbackNoRoom: "Pas assez de place dans la fenêtre",
            .finderErrorAccess: "Aucune autorisation pour contrôler Finder.",
            .finderErrorCode: "Erreur Finder (%d).",
            .menuNoAccessButtons: "Pas d’accès aux boutons de Finder…",
            .menuNoAccessSwitcher: "Pas d’accès au changement de fenêtre…",
            .menuNoAccessPreviews: "Pas d’accès aux aperçus de fenêtres…",
            .menuConnectFinder: "Connecter Finder",
            .menuPath: "Barre de chemin",
            .menuSize: "Taille des éléments sélectionnés",
            .menuConflicts: "Quatre boutons pour les conflits de noms",
            .menuSwitcher: "Changement de fenêtre avec ⌘Tab",
            .menuDelete: "Supprimer avec Delete et ⇧Delete",
            .menuNoAccessDelete: "Accès aux raccourcis de suppression refusé…",
            .manageCreate: "Menu Créer dans le Finder…",
            .accessibilityTitleFiles: "Les commandes du Finder nécessitent l’accès à l’accessibilité",
            .create: "Créer",
            .createFolder: "Dossier…",
            .createFile: "Fichier…",
            .newFolder: "Nouveau dossier",
            .newFile: "Nouveau fichier",
            .cancelCreation: "Annuler",
            .helpFiles: "Delete place la sélection dans la corbeille. ⇧Delete la supprime définitivement après confirmation dans le Finder. Activez Finer dans les extensions du Finder pour créer des dossiers et des fichiers depuis le menu contextuel.",
            .menuCopySizeBytes: "Copier la taille en octets",
            .menuRecount: "Recalculer",
            .menuPathSettings: "Réglages de la barre de chemin",
            .placementAboveStatusBar: "Au-dessus de la barre d’état",
            .placementInsteadOfCaptions: "À la place des légendes des boutons",
            .placementAboveWindow: "Au-dessus de la fenêtre",
            .placementBelowWindow: "En dessous de la fenêtre",
            .menuOnlyWithOptionD: "Afficher uniquement avec ⌥D",
            .menuSelectPathWithOptionD: "Sélectionner le chemin avec ⌥D",
            .menuOpenFinder: "Ouvrir Finder",
            .menuPause: "Mettre en pause",
            .menuResume: "Reprendre",
            .menuStartAtLogin: "Ouvrir avec la session",
            .menuHowToUse: "Mode d’emploi…",
            .menuQuit: "Quitter Finer",
            .menuLanguage: "Langue",
            .languageSystem: "Système",
            .accessibilityTitleBoth: "L’accès à l’accessibilité est requis pour le changement de fenêtre et les boutons",
            .accessibilityTitleSwitcher: "L’accès à l’accessibilité est requis pour le changement de fenêtre",
            .accessibilityTitleButtons: "L’accès à l’accessibilité est requis pour les quatre boutons",
            .accessibilityBodyModern: "macOS n’autorise pas cette copie de Finer à contrôler les fenêtres et les boutons d’autres apps. Ouvrez « Confidentialité et sécurité » → « Contrôle de l’appareil et accès aux données » et activez l’interrupteur Finer.\n\nAprès une mise à jour de Finer, la liste peut encore contenir l’autorisation d’une version précédente. Si l’interrupteur est activé mais ne fonctionne pas, sélectionnez l’entrée Finer et cliquez sur « Supprimer ». Ouvrez ensuite à nouveau cet élément de menu de Finer et choisissez « Ouvrir les réglages » : macOS demandera à nouveau l’accès — activez Finer dans la liste.",
            .accessibilityBodyLegacy: "macOS n’autorise pas cette copie de Finer à contrôler les fenêtres et les boutons d’autres apps. Activez Finer dans « Confidentialité et sécurité » → « Accessibilité ».\n\nSi l’accès est déjà activé, supprimez l’ancienne entrée Finer ou Findelier avec le bouton « − » et ajoutez cette copie avec « + ». Pour la retrouver, copiez le chemin avec le bouton ci-dessous. Dans la boîte de sélection, appuyez sur ⇧⌘G, puis sur ⌘V et Return.",
            .openSettings: "Ouvrir les réglages",
            .copyPathAndOpenSettings: "Copier le chemin et ouvrir les réglages",
            .later: "Plus tard",
            .screenAccessTitle: "L’autorisation d’enregistrement de l’écran est requise pour les aperçus de fenêtres",
            .screenAccessBody: "Finer affiche des miniatures de fenêtres dans le sélecteur ⌘Tab. Pour cela, activez Finer dans « Confidentialité et sécurité » → « Enregistrement de l’écran et des sons du système ». Si macOS vous demande de quitter Finer après l’activation, acceptez et rouvrez-le.\n\nAprès une mise à jour de Finer, la liste peut encore contenir une entrée d’une version précédente. Si les aperçus n’apparaissent pas, sélectionnez l’entrée Finer et cliquez sur « Supprimer », redémarrez Finer et autorisez à nouveau l’enregistrement de l’écran.",
            .automationTitle: "Autoriser Finer à contrôler Finder",
            .automationBody: "Dans « Confidentialité et sécurité » → « Automatisation », activez Finder pour Finer. Cliquez ensuite sur l’icône Finer dans la barre des menus et choisissez « Connecter Finder ».",
            .loginErrorTitle: "Impossible de modifier l’élément d’ouverture",
            .loginErrorBody: "Déplacez Finer dans « Applications » et ouvrez-le depuis cet emplacement. Vous pouvez configurer l’ouverture avec la session dans « Réglages Système » → « Général » → « Ouverture et extensions ».",
            .helpPathTitle: "Barre de chemin",
            .helpPathBody: "Cliquez ou appuyez sur ⌥D pour sélectionner l’adresse. ⌘C copie le texte sélectionné, Return ouvre le dossier, Esc annule la saisie. Maintenez ⌥ hors du champ pour voir le chemin d’origine de Finder.",
            .helpSizeTitle: "Taille de la sélection",
            .helpSizeBody: "Sélectionnez des éléments dans Finder. Le total apparaît en bas ou, dans une fenêtre étroite, à côté de l’icône Finer. Le nombre exact d’octets et « Recalculer » sont dans le menu. Un signe ≥ indique que certains éléments ne sont pas accessibles.",
            .helpConflictTitle: "Conflits de noms",
            .helpConflictBody: "Dans les dialogues de copie et de déplacement, Finer sépare « Garder les deux » et « Ignorer ». Pour cela, activez Finer dans « Accessibilité » des réglages de confidentialité. « Arrêter » et « Remplacer » restent les boutons du système. Esc dans ce dialogue active « Arrêter » et annule toute l’opération.",
            .helpSwitcherTitle: "Changement de fenêtre",
            .helpSwitcherBody: "⌘Tab ouvre toutes les fenêtres de toutes les apps, y compris plusieurs fenêtres d’une même app. Maintenez ⌘ et appuyez sur Tab pour avancer, Shift+Tab pour reculer ; les flèches fonctionnent aussi. Relâchez ⌘ pour passer à la fenêtre sélectionnée, Esc annule. Autorisez Finer à enregistrer l’écran pour les aperçus de fenêtres.",
            .gotIt: "Compris",
            .alertOK: "OK",
            .pathUp: "Monter d’un niveau",
            .pathCopyAll: "Copier tout le chemin",
            .pathGo: "Aller au dossier (Return)",
            .pathAccessibility: "Chemin du dossier",
            .pathPlaceholder: "Saisissez le chemin d’un dossier",
            .pathErrorEmpty: "Saisissez le chemin d’un dossier.",
            .pathErrorInvalid: "Indiquez un chemin sur ce Mac ou une adresse file:// locale.",
            .pathErrorNoBase: "Un chemin complet est nécessaire ici, par exemple ~/Downloads.",
            .pathErrorMissing: "Dossier introuvable ou accès impossible.",
            .pathErrorFile: "C’est un fichier. Indiquez un dossier.",
            .pathErrorChanged: "La fenêtre ou le dossier actif a changé. Réessayez.",
            .pathErrorUnavailable: "Finder n’a pas pu ouvrir le dossier.",
            .sizeLabel: "Taille totale : %@",
            .sizeSelectFiles: "Sélectionnez des fichiers dans Finder",
            .sizeCounting: "Calcul…",
            .sizeUnavailable: "Taille indisponible",
            .sizeNoAccess: "Pas d’accès",
            .sizeNotAvailableShort: "N/D",
            .sizeSelectedCount: "Sélection : %ld",
            .sizeSkippedCount: "Ignorés : %ld",
            .switchPreviewHint: "Aperçus de fenêtres — autorisez Finer à enregistrer l’écran",
            .switchSelected: "Sélectionné",
            .switchPanelLabel: "Finer — changement de fenêtre",
            .applicationFallback: "Application",
            .conflictKeepBoth: "Garder les deux",
            .conflictSkip: "Ignorer",
            .conflictPanelTitle: "Finer · Conflit de noms",
        ],
        .es: [
            .feedbackConnecting: "Conectando con Finder…",
            .feedbackOpenFinderWindow: "Abre una ventana de Finder",
            .feedbackNoFinderAccess: "Sin acceso a Finder (%d)",
            .feedbackSelectFolderWindow: "Selecciona una ventana de carpeta en Finder",
            .feedbackConnected: "Conectado a Finder",
            .feedbackEnablePathBar: "Activa la barra de ruta en Finder (⌥⌘P)",
            .feedbackNoRoom: "No hay bastante espacio en la ventana",
            .finderErrorAccess: "No hay permiso para controlar Finder.",
            .finderErrorCode: "Error de Finder (%d).",
            .menuNoAccessButtons: "Sin acceso a los botones de Finder…",
            .menuNoAccessSwitcher: "Sin acceso al cambio de ventana…",
            .menuNoAccessPreviews: "Sin acceso a las vistas previas de ventanas…",
            .menuConnectFinder: "Conectar Finder",
            .menuPath: "Barra de ruta",
            .menuSize: "Tamaño de los elementos seleccionados",
            .menuConflicts: "Cuatro botones para conflictos de nombres",
            .menuSwitcher: "Cambio de ventana con ⌘Tab",
            .menuDelete: "Eliminar con Delete y ⇧Delete",
            .menuNoAccessDelete: "Sin acceso a los atajos de eliminación…",
            .manageCreate: "Menú Crear en Finder…",
            .accessibilityTitleFiles: "Los comandos de Finder necesitan acceso a Accesibilidad",
            .create: "Crear",
            .createFolder: "Carpeta…",
            .createFile: "Archivo…",
            .newFolder: "Nueva carpeta",
            .newFile: "Nuevo archivo",
            .cancelCreation: "Cancelar",
            .helpFiles: "Delete mueve la selección a la papelera. ⇧Delete la elimina definitivamente tras confirmar en Finder. Activa Finer en las extensiones de Finder para crear carpetas y archivos desde el menú contextual.",
            .menuCopySizeBytes: "Copiar tamaño en bytes",
            .menuRecount: "Volver a calcular",
            .menuPathSettings: "Ajustes de la barra de ruta",
            .placementAboveStatusBar: "Encima de la barra de estado",
            .placementInsteadOfCaptions: "En lugar de los rótulos de los botones",
            .placementAboveWindow: "Encima de la ventana",
            .placementBelowWindow: "Debajo de la ventana",
            .menuOnlyWithOptionD: "Mostrar solo con ⌥D",
            .menuSelectPathWithOptionD: "Seleccionar ruta con ⌥D",
            .menuOpenFinder: "Abrir Finder",
            .menuPause: "Pausar",
            .menuResume: "Reanudar",
            .menuStartAtLogin: "Abrir al iniciar sesión",
            .menuHowToUse: "Cómo se usa…",
            .menuQuit: "Salir de Finer",
            .menuLanguage: "Idioma",
            .languageSystem: "Sistema",
            .accessibilityTitleBoth: "Se requiere acceso a Accesibilidad para el cambio de ventana y los botones",
            .accessibilityTitleSwitcher: "Se requiere acceso a Accesibilidad para el cambio de ventana",
            .accessibilityTitleButtons: "Se requiere acceso a Accesibilidad para los cuatro botones",
            .accessibilityBodyModern: "macOS no permite que esta copia de Finer controle ventanas y botones de otras apps. Abre “Privacidad y seguridad” → “Control de dispositivos y acceso a datos” y activa el interruptor de Finer.\n\nDespués de actualizar Finer, la lista puede conservar el permiso de una versión anterior. Si el interruptor está activado pero no hace nada, selecciona la entrada de Finer y haz clic en “Eliminar”. Luego abre de nuevo este elemento del menú de Finer y elige “Abrir ajustes”: macOS volverá a pedir acceso; activa Finer en la lista.",
            .accessibilityBodyLegacy: "macOS no permite que esta copia de Finer controle ventanas y botones de otras apps. Activa Finer en “Privacidad y seguridad” → “Accesibilidad”.\n\nSi el acceso ya está activado, elimina la entrada antigua de Finer o Findelier con el botón “−” y añade esta copia con “+”. Para localizarla, copia la ruta con el botón de abajo. En el selector de archivos pulsa ⇧⌘G, luego ⌘V y Return.",
            .openSettings: "Abrir ajustes",
            .copyPathAndOpenSettings: "Copiar ruta y abrir ajustes",
            .later: "Más tarde",
            .screenAccessTitle: "Se requiere permiso de grabación de pantalla para las vistas previas de ventanas",
            .screenAccessBody: "Finer muestra miniaturas de ventanas en el selector de ⌘Tab. Para ello, activa Finer en “Privacidad y seguridad” → “Grabación de pantalla y del audio del sistema”. Si macOS te pide que cierres Finer después de activarlo, acepta y vuelve a abrirlo.\n\nDespués de actualizar Finer, la lista puede conservar una entrada de una versión anterior. Si no aparecen las vistas previas, selecciona la entrada de Finer y haz clic en “Eliminar”, reinicia Finer y permite de nuevo la grabación de pantalla.",
            .automationTitle: "Permite que Finer controle Finder",
            .automationBody: "En “Privacidad y seguridad” → “Automatización”, activa Finder para Finer. Luego haz clic en el icono de Finer de la barra de menús y elige “Conectar Finder”.",
            .loginErrorTitle: "No se pudo cambiar el ítem de inicio",
            .loginErrorBody: "Mueve Finer a “Aplicaciones” y ábrelo desde ahí. Puedes configurar la apertura al iniciar sesión en “Ajustes del Sistema” → “General” → “Ítems de inicio y extensiones”.",
            .helpPathTitle: "Barra de ruta",
            .helpPathBody: "Haz clic o pulsa ⌥D para seleccionar la dirección. ⌘C copia el texto seleccionado, Return abre la carpeta y Esc cancela la edición. Mantén pulsada ⌥ fuera del campo para ver la ruta original de Finder.",
            .helpSizeTitle: "Tamaño de la selección",
            .helpSizeBody: "Selecciona elementos en Finder. El total aparece abajo o, en una ventana estrecha, junto al icono de Finer. El número exacto de bytes y “Volver a calcular” están en el menú. El signo ≥ indica que algunos elementos no están disponibles.",
            .helpConflictTitle: "Conflictos de nombres",
            .helpConflictBody: "En los diálogos de copiar y mover, Finer separa “Guardar ambos” e “Omitir”. Para ello, activa Finer en “Accesibilidad” en los ajustes de privacidad. “Detener” y “Reemplazar” siguen siendo los botones del sistema. Esc en ese diálogo pulsa “Detener” y cancela toda la operación.",
            .helpSwitcherTitle: "Cambio de ventana",
            .helpSwitcherBody: "⌘Tab abre todas las ventanas de todas las apps, incluidas varias ventanas de una misma app. Mantén pulsada ⌘ y pulsa Tab para avanzar, Shift+Tab para retroceder; las flechas también funcionan. Suelta ⌘ para ir a la ventana seleccionada; Esc cancela. Permite que Finer grabe la pantalla para las vistas previas.",
            .gotIt: "Entendido",
            .alertOK: "OK",
            .pathUp: "Subir un nivel",
            .pathCopyAll: "Copiar toda la ruta",
            .pathGo: "Ir a la carpeta (Return)",
            .pathAccessibility: "Ruta a la carpeta",
            .pathPlaceholder: "Escribe la ruta de una carpeta",
            .pathErrorEmpty: "Escribe la ruta de una carpeta.",
            .pathErrorInvalid: "Indica una ruta en este Mac o una dirección file:// local.",
            .pathErrorNoBase: "Aquí se necesita una ruta completa, por ejemplo ~/Downloads.",
            .pathErrorMissing: "Carpeta no encontrada o sin acceso.",
            .pathErrorFile: "Es un archivo. Indica una carpeta.",
            .pathErrorChanged: "La ventana o la carpeta activa han cambiado. Inténtalo de nuevo.",
            .pathErrorUnavailable: "Finder no pudo abrir la carpeta.",
            .sizeLabel: "Tamaño total: %@",
            .sizeSelectFiles: "Selecciona archivos en Finder",
            .sizeCounting: "Contando…",
            .sizeUnavailable: "Tamaño no disponible",
            .sizeNoAccess: "Sin acceso",
            .sizeNotAvailableShort: "N/D",
            .sizeSelectedCount: "Seleccionados: %ld",
            .sizeSkippedCount: "Omitidos: %ld",
            .switchPreviewHint: "Vistas previas — permite que Finer grabe la pantalla",
            .switchSelected: "Seleccionado",
            .switchPanelLabel: "Finer — cambio de ventana",
            .applicationFallback: "Aplicación",
            .conflictKeepBoth: "Guardar ambos",
            .conflictSkip: "Omitir",
            .conflictPanelTitle: "Finer · Conflicto de nombres",
        ],
        .pt: [
            .feedbackConnecting: "Conectando ao Finder…",
            .feedbackOpenFinderWindow: "Abra uma janela do Finder",
            .feedbackNoFinderAccess: "Sem acesso ao Finder (%d)",
            .feedbackSelectFolderWindow: "Selecione uma janela de pasta no Finder",
            .feedbackConnected: "Conectado ao Finder",
            .feedbackEnablePathBar: "Ative a barra de caminho no Finder (⌥⌘P)",
            .feedbackNoRoom: "Não há espaço suficiente na janela",
            .finderErrorAccess: "Sem permissão para controlar o Finder.",
            .finderErrorCode: "Erro do Finder (%d).",
            .menuNoAccessButtons: "Sem acesso aos botões do Finder…",
            .menuNoAccessSwitcher: "Sem acesso à troca de janelas…",
            .menuNoAccessPreviews: "Sem acesso às prévias de janelas…",
            .menuConnectFinder: "Conectar Finder",
            .menuPath: "Barra de caminho",
            .menuSize: "Tamanho dos itens selecionados",
            .menuConflicts: "Quatro botões para conflitos de nomes",
            .menuSwitcher: "Troca de janelas com ⌘Tab",
            .menuDelete: "Apagar com Delete e ⇧Delete",
            .menuNoAccessDelete: "Sem acesso aos atalhos de exclusão…",
            .manageCreate: "Menu Criar no Finder…",
            .accessibilityTitleFiles: "Os comandos do Finder precisam de acesso à Acessibilidade",
            .create: "Criar",
            .createFolder: "Pasta…",
            .createFile: "Arquivo…",
            .newFolder: "Nova pasta",
            .newFile: "Novo arquivo",
            .cancelCreation: "Cancelar",
            .helpFiles: "Delete move a seleção para o Lixo. ⇧Delete apaga a seleção permanentemente após confirmação no Finder. Ative o Finer nas extensões do Finder para criar pastas e arquivos pelo menu de contexto.",
            .menuCopySizeBytes: "Copiar tamanho em bytes",
            .menuRecount: "Recalcular",
            .menuPathSettings: "Ajustes da barra de caminho",
            .placementAboveStatusBar: "Acima da barra de status",
            .placementInsteadOfCaptions: "No lugar das legendas dos botões",
            .placementAboveWindow: "Acima da janela",
            .placementBelowWindow: "Abaixo da janela",
            .menuOnlyWithOptionD: "Mostrar apenas com ⌥D",
            .menuSelectPathWithOptionD: "Selecionar caminho com ⌥D",
            .menuOpenFinder: "Abrir Finder",
            .menuPause: "Pausar",
            .menuResume: "Retomar",
            .menuStartAtLogin: "Abrir ao fazer login",
            .menuHowToUse: "Como usar…",
            .menuQuit: "Encerrar Finer",
            .menuLanguage: "Idioma",
            .languageSystem: "Sistema",
            .accessibilityTitleBoth: "O acesso à Acessibilidade é necessário para a troca de janelas e os botões",
            .accessibilityTitleSwitcher: "O acesso à Acessibilidade é necessário para a troca de janelas",
            .accessibilityTitleButtons: "O acesso à Acessibilidade é necessário para os quatro botões",
            .accessibilityBodyModern: "O macOS não permite que esta cópia do Finer controle janelas e botões de outros apps. Abra “Privacidade e Segurança” → “Controle do Dispositivo e Acesso a Dados” e ative o botão do Finer.\n\nDepois de atualizar o Finer, a lista pode manter a permissão de uma versão anterior. Se o botão estiver ativado mas não fizer nada, selecione a entrada Finer e clique em “Remover”. Depois abra novamente este item do menu do Finer e escolha “Abrir Ajustes”: o macOS pedirá acesso novamente — ative o Finer na lista.",
            .accessibilityBodyLegacy: "O macOS não permite que esta cópia do Finer controle janelas e botões de outros apps. Ative o Finer em “Privacidade e Segurança” → “Acessibilidade”.\n\nSe o acesso já estiver ativado, remova a entrada antiga do Finer ou Findelier com o botão “−” e adicione esta cópia com “+”. Para localizá-la, copie o caminho com o botão abaixo. No seletor de arquivos, pressione ⇧⌘G, depois ⌘V e Return.",
            .openSettings: "Abrir Ajustes",
            .copyPathAndOpenSettings: "Copiar caminho e abrir Ajustes",
            .later: "Mais tarde",
            .screenAccessTitle: "A permissão de gravação de tela é necessária para as prévias de janelas",
            .screenAccessBody: "O Finer mostra miniaturas de janelas no alternador de ⌘Tab. Para isso, ative o Finer em “Privacidade e Segurança” → “Gravação do Áudio do Sistema e da Tela”. Se o macOS pedir para encerrar o Finer depois de ativar, aceite e abra-o novamente.\n\nDepois de atualizar o Finer, a lista pode manter uma entrada de uma versão anterior. Se as prévias não aparecerem, selecione a entrada Finer e clique em “Remover”, reinicie o Finer e permita a gravação de tela novamente.",
            .automationTitle: "Permita que o Finer controle o Finder",
            .automationBody: "Em “Privacidade e Segurança” → “Automação”, ative o Finder para o Finer. Depois clique no ícone do Finer na barra de menus e escolha “Conectar Finder”.",
            .loginErrorTitle: "Não foi possível alterar o item de login",
            .loginErrorBody: "Mova o Finer para “Aplicativos” e abra-o de lá. Você pode configurar a abertura ao fazer login em “Ajustes” → “Geral” → “Itens de Início de Sessão e Extensões”.",
            .helpPathTitle: "Barra de caminho",
            .helpPathBody: "Clique ou pressione ⌥D para selecionar o endereço. ⌘C copia o texto selecionado, Return abre a pasta, Esc cancela a edição. Mantenha ⌥ pressionado fora do campo para ver o caminho original do Finder.",
            .helpSizeTitle: "Tamanho da seleção",
            .helpSizeBody: "Selecione itens no Finder. O total aparece na parte inferior ou, em uma janela estreita, ao lado do ícone do Finer. A contagem exata de bytes e “Recalcular” estão no menu. O sinal ≥ indica que alguns itens não estão disponíveis.",
            .helpConflictTitle: "Conflitos de nomes",
            .helpConflictBody: "Nos diálogos de copiar e mover, o Finer separa “Manter Ambos” e “Ignorar”. Para isso, ative o Finer em “Acessibilidade” nos ajustes de privacidade. “Parar” e “Substituir” continuam sendo os botões do sistema. Esc nesse diálogo pressiona “Parar” e cancela toda a operação.",
            .helpSwitcherTitle: "Troca de janelas",
            .helpSwitcherBody: "⌘Tab abre todas as janelas de todos os apps, inclusive várias janelas de um mesmo app. Mantenha ⌘ pressionado e pressione Tab para avançar, Shift+Tab para voltar; as setas também funcionam. Solte ⌘ para ir para a janela selecionada, Esc cancela. Permita que o Finer grave a tela para as prévias de janelas.",
            .gotIt: "Entendi",
            .alertOK: "OK",
            .pathUp: "Subir um nível",
            .pathCopyAll: "Copiar todo o caminho",
            .pathGo: "Ir para a pasta (Return)",
            .pathAccessibility: "Caminho da pasta",
            .pathPlaceholder: "Digite o caminho de uma pasta",
            .pathErrorEmpty: "Digite o caminho de uma pasta.",
            .pathErrorInvalid: "Informe um caminho neste Mac ou um endereço file:// local.",
            .pathErrorNoBase: "Aqui é necessário um caminho completo, por exemplo ~/Downloads.",
            .pathErrorMissing: "Pasta não encontrada ou sem acesso.",
            .pathErrorFile: "Isso é um arquivo. Informe uma pasta.",
            .pathErrorChanged: "A janela ou a pasta ativa mudou. Tente novamente.",
            .pathErrorUnavailable: "O Finder não conseguiu abrir a pasta.",
            .sizeLabel: "Tamanho total: %@",
            .sizeSelectFiles: "Selecione arquivos no Finder",
            .sizeCounting: "Contando…",
            .sizeUnavailable: "Tamanho indisponível",
            .sizeNoAccess: "Sem acesso",
            .sizeNotAvailableShort: "N/D",
            .sizeSelectedCount: "Selecionados: %ld",
            .sizeSkippedCount: "Ignorados: %ld",
            .switchPreviewHint: "Prévias de janelas — permita que o Finer grave a tela",
            .switchSelected: "Selecionado",
            .switchPanelLabel: "Finer — troca de janelas",
            .applicationFallback: "Aplicativo",
            .conflictKeepBoth: "Manter Ambos",
            .conflictSkip: "Ignorar",
            .conflictPanelTitle: "Finer · Conflito de nomes",
        ],
        .ja: [
            .feedbackConnecting: "Finderに接続中…",
            .feedbackOpenFinderWindow: "Finderウインドウを開いてください",
            .feedbackNoFinderAccess: "Finderへのアクセスがありません（%d）",
            .feedbackSelectFolderWindow: "Finderでフォルダウインドウを選択してください",
            .feedbackConnected: "Finderに接続しました",
            .feedbackEnablePathBar: "Finderでパスバーを表示してください（⌥⌘P）",
            .feedbackNoRoom: "ウインドウのスペースが足りません",
            .finderErrorAccess: "Finderを操作する権限がありません。",
            .finderErrorCode: "Finderエラー（%d）。",
            .menuNoAccessButtons: "Finderのボタンへのアクセスがありません…",
            .menuNoAccessSwitcher: "ウインドウ切り替えへのアクセスがありません…",
            .menuNoAccessPreviews: "ウインドウプレビューへのアクセスがありません…",
            .menuConnectFinder: "Finderを接続",
            .menuPath: "パスバー",
            .menuSize: "選択項目のサイズ",
            .menuConflicts: "名前の競合で4つのボタン",
            .menuSwitcher: "⌘Tabによるウインドウ切り替え",
            .menuDelete: "Delete と ⇧Delete で削除",
            .menuNoAccessDelete: "削除ショートカットの権限がありません…",
            .manageCreate: "Finder の「作成」メニュー…",
            .accessibilityTitleFiles: "Finder の操作にはアクセシビリティの許可が必要です",
            .create: "作成",
            .createFolder: "フォルダ…",
            .createFile: "ファイル…",
            .newFolder: "新規フォルダ",
            .newFile: "新規ファイル",
            .cancelCreation: "キャンセル",
            .helpFiles: "Delete で選択項目をゴミ箱に移動します。⇧Delete では Finder で確認後、完全に削除します。Finder 機能拡張で Finer を有効にすると、コンテキストメニューからフォルダやファイルを作成できます。",
            .menuCopySizeBytes: "サイズをバイト数でコピー",
            .menuRecount: "再計算",
            .menuPathSettings: "パスバーの設定",
            .placementAboveStatusBar: "ステータスバーの上",
            .placementInsteadOfCaptions: "ボタンの見出しの代わり",
            .placementAboveWindow: "ウインドウの上",
            .placementBelowWindow: "ウインドウの下",
            .menuOnlyWithOptionD: "⌥Dでのみ表示",
            .menuSelectPathWithOptionD: "⌥Dでパスを選択",
            .menuOpenFinder: "Finderを開く",
            .menuPause: "一時停止",
            .menuResume: "再開",
            .menuStartAtLogin: "ログイン時に開く",
            .menuHowToUse: "使い方…",
            .menuQuit: "Finerを終了",
            .menuLanguage: "言語",
            .languageSystem: "システム",
            .accessibilityTitleBoth: "ウインドウ切り替えとボタンにはアクセシビリティへのアクセスが必要です",
            .accessibilityTitleSwitcher: "ウインドウ切り替えにはアクセシビリティへのアクセスが必要です",
            .accessibilityTitleButtons: "4つのボタンにはアクセシビリティへのアクセスが必要です",
            .accessibilityBodyModern: "macOSはこのFinerが他のAppのウインドウやボタンを操作することを許可していません。「プライバシーとセキュリティ」→「デバイスの制御とデータへのアクセス」を開き、Finerのスイッチをオンにしてください。\n\nFinerをアップデートすると、以前のビルドの許可がリストに残ることがあります。スイッチがオンなのに動作しない場合は、Finerを選択して「削除」をクリックしてください。その後、このFinerメニュー項目をもう一度開き「設定を開く」を選択します。macOSが再度アクセスを要求するので、リストでFinerをオンにしてください。",
            .accessibilityBodyLegacy: "macOSはこのFinerが他のAppのウインドウやボタンを操作することを許可していません。「プライバシーとセキュリティ」→「アクセシビリティ」でFinerをオンにしてください。\n\nすでにアクセスがオンになっている場合は、「−」ボタンで古いFinerまたはFindelierの項目を削除し、「+」ボタンでこのコピーを追加してください。見つけるには、下のボタンでパスをコピーしてください。選択画面で⇧⌘Gを押し、⌘V、Returnの順に押します。",
            .openSettings: "設定を開く",
            .copyPathAndOpenSettings: "パスをコピーして設定を開く",
            .later: "後で",
            .screenAccessTitle: "ウインドウプレビューには画面収録の許可が必要です",
            .screenAccessBody: "Finerは⌘Tabの切り替えにウインドウのサムネイルを表示します。そのためには「プライバシーとセキュリティ」→「画面収録とシステムオーディオ録音」でFinerをオンにしてください。有効にした後にmacOSがFinerの終了を求めた場合は、同意してFinerをもう一度開いてください。\n\nFinerをアップデートすると、以前のビルドの項目がリストに残ることがあります。プレビューが表示されない場合は、Finerを選択して「削除」をクリックし、Finerを再起動して画面収録を再度許可してください。",
            .automationTitle: "FinerにFinderの操作を許可",
            .automationBody: "「プライバシーとセキュリティ」→「オートメーション」でFinerのFinderをオンにしてください。その後、メニューバーのFinerアイコンをクリックし、「Finderを接続」を選択してください。",
            .loginErrorTitle: "ログイン項目を変更できませんでした",
            .loginErrorBody: "Finerを「アプリケーション」に移動して、そこから開いてください。ログイン時の起動は「システム設定」→「一般」→「ログイン項目と機能拡張」で設定できます。",
            .helpPathTitle: "パスバー",
            .helpPathBody: "クリックまたは⌥Dでアドレスを選択します。⌘Cで選択中のテキストをコピー、Returnでフォルダを開く、Escで入力を取り消します。フィールド外で⌥を押している間はFinder本来のパスが表示されます。",
            .helpSizeTitle: "選択項目のサイズ",
            .helpSizeBody: "Finderで項目を選択します。合計は下部に、ウインドウが狭い場合はFinerアイコンの横に表示されます。正確なバイト数や「再計算」はメニューにあります。≥は一部の項目を利用できないことを示します。",
            .helpConflictTitle: "名前の競合",
            .helpConflictBody: "コピーや移動のダイアログで、Finerは「両方とも残す」と「スキップ」を分けて表示します。これを使うには、プライバシー設定の「アクセシビリティ」でFinerをオンにしてください。「中止」と「置き換える」はシステムのボタンのままです。このダイアログでEscを押すと「中止」が押され、操作全体が取り消されます。",
            .helpSwitcherTitle: "ウインドウ切り替え",
            .helpSwitcherBody: "⌘Tabで、同じAppの複数のウインドウを含むすべてのAppのウインドウを開きます。⌘を押したままTabで前に進み、Shift+Tabで後ろに戻ります。矢印キーも使えます。⌘を離すと選択したウインドウに切り替わり、Escで取り消します。プレビューには画面収録の許可が必要です。",
            .gotIt: "了解",
            .alertOK: "OK",
            .pathUp: "1レベル上へ",
            .pathCopyAll: "パス全体をコピー",
            .pathGo: "フォルダに移動（Return）",
            .pathAccessibility: "フォルダへのパス",
            .pathPlaceholder: "フォルダのパスを入力",
            .pathErrorEmpty: "フォルダのパスを入力してください。",
            .pathErrorInvalid: "このMac上のパスかローカルのfile://アドレスを指定してください。",
            .pathErrorNoBase: "ここでは「~/Downloads」のような完全なパスが必要です。",
            .pathErrorMissing: "フォルダが見つからないか、アクセスできません。",
            .pathErrorFile: "これはファイルです。フォルダを指定してください。",
            .pathErrorChanged: "アクティブなウインドウまたはフォルダが変わりました。もう一度お試しください。",
            .pathErrorUnavailable: "Finderはフォルダを開けませんでした。",
            .sizeLabel: "合計サイズ：%@",
            .sizeSelectFiles: "Finderでファイルを選択してください",
            .sizeCounting: "計算中…",
            .sizeUnavailable: "サイズを取得できません",
            .sizeNoAccess: "アクセスできません",
            .sizeNotAvailableShort: "N/A",
            .sizeSelectedCount: "選択：%ld",
            .sizeSkippedCount: "スキップ：%ld",
            .switchPreviewHint: "ウインドウプレビュー — Finerに画面収録を許可してください",
            .switchSelected: "選択中",
            .switchPanelLabel: "Finer — ウインドウ切り替え",
            .applicationFallback: "アプリケーション",
            .conflictKeepBoth: "両方とも残す",
            .conflictSkip: "スキップ",
            .conflictPanelTitle: "Finer · 名前の競合",
        ],
        .zh: [
            .feedbackConnecting: "正在连接 Finder…",
            .feedbackOpenFinderWindow: "请打开一个 Finder 窗口",
            .feedbackNoFinderAccess: "无法访问 Finder (%d)",
            .feedbackSelectFolderWindow: "请在 Finder 中选择一个文件夹窗口",
            .feedbackConnected: "已连接到 Finder",
            .feedbackEnablePathBar: "请在 Finder 中打开路径栏 (⌥⌘P)",
            .feedbackNoRoom: "窗口中没有足够的空间",
            .finderErrorAccess: "没有控制 Finder 的权限。",
            .finderErrorCode: "Finder 错误 (%d)。",
            .menuNoAccessButtons: "无法访问 Finder 按钮…",
            .menuNoAccessSwitcher: "无法访问窗口切换…",
            .menuNoAccessPreviews: "无法访问窗口预览…",
            .menuConnectFinder: "连接 Finder",
            .menuPath: "路径栏",
            .menuSize: "所选项目的大小",
            .menuConflicts: "名称冲突时的四个按钮",
            .menuSwitcher: "使用 ⌘Tab 切换窗口",
            .menuDelete: "用 Delete 和 ⇧Delete 删除",
            .menuNoAccessDelete: "无权使用删除快捷键…",
            .manageCreate: "访达中的“创建”菜单…",
            .accessibilityTitleFiles: "访达快捷键需要辅助功能权限",
            .create: "创建",
            .createFolder: "文件夹…",
            .createFile: "文件…",
            .newFolder: "新建文件夹",
            .newFile: "新建文件",
            .cancelCreation: "取消",
            .helpFiles: "Delete 将所选项目移到废纸篓。⇧Delete 在访达确认后永久删除所选项目。在访达扩展中启用 Finer，即可通过右键菜单创建文件夹和文件。",
            .menuCopySizeBytes: "将大小复制为字节数",
            .menuRecount: "重新计算",
            .menuPathSettings: "路径栏设置",
            .placementAboveStatusBar: "状态栏上方",
            .placementInsteadOfCaptions: "替代按钮标题",
            .placementAboveWindow: "窗口上方",
            .placementBelowWindow: "窗口下方",
            .menuOnlyWithOptionD: "仅按住 ⌥D 时显示",
            .menuSelectPathWithOptionD: "按住 ⌥D 时选择路径",
            .menuOpenFinder: "打开 Finder",
            .menuPause: "暂停",
            .menuResume: "恢复",
            .menuStartAtLogin: "登录时打开",
            .menuHowToUse: "使用方法…",
            .menuQuit: "退出 Finer",
            .menuLanguage: "语言",
            .languageSystem: "跟随系统",
            .accessibilityTitleBoth: "切换窗口和按钮需要辅助功能权限",
            .accessibilityTitleSwitcher: "切换窗口需要辅助功能权限",
            .accessibilityTitleButtons: "四个按钮需要辅助功能权限",
            .accessibilityBodyModern: "macOS 不允许此 Finer 副本控制其他 App 的窗口和按钮。请打开“隐私与安全”→“设备控制和数据访问”，并打开 Finer 的开关。\n\n更新 Finer 后，列表中可能仍保留旧版本的权限。如果开关已打开但不起作用，请选择 Finer 条目并点按“删除”。然后再次打开 Finer 的这个菜单项并选取“打开设置”：macOS 会再次请求访问权限，请在列表中打开 Finer。",
            .accessibilityBodyLegacy: "macOS 不允许此 Finer 副本控制其他 App 的窗口和按钮。请在“隐私与安全”→“辅助功能”中打开 Finer。\n\n如果权限已经打开，请用“−”按钮移除旧的 Finer 或 Findelier 条目，并用“+”添加当前副本。要找到它，请用下方按钮复制路径。在选择窗口中按 ⇧⌘G，再按 ⌘V 和 Return。",
            .openSettings: "打开设置",
            .copyPathAndOpenSettings: "复制路径并打开设置",
            .later: "稍后",
            .screenAccessTitle: "窗口预览需要屏幕录制权限",
            .screenAccessBody: "Finer 在 ⌘Tab 切换器中显示窗口缩略图。为此，请在“隐私与安全”→“录屏与系统录音”中打开 Finer。如果启用后 macOS 要求结束 Finer，请同意并重新打开它。\n\n更新 Finer 后，列表中可能仍保留旧版本的条目。如果没有显示预览，请选择 Finer 条目并点按“删除”，然后重新启动 Finer 并再次允许屏幕录制。",
            .automationTitle: "允许 Finer 控制 Finder",
            .automationBody: "在“隐私与安全”→“自动化”中为 Finer 打开 Finder。然后点按菜单栏中的 Finer 图标并选取“连接 Finder”。",
            .loginErrorTitle: "无法更改登录项",
            .loginErrorBody: "请将 Finer 移到“应用程序”并从那里打开。可以在“系统设置”→“通用”→“登录项与扩展”中设置登录时打开。",
            .helpPathTitle: "路径栏",
            .helpPathBody: "点按路径栏或按 ⌥D 以选择地址。⌘C 复制选中的文本，Return 打开文件夹，Esc 取消编辑。在输入框外按住 ⌥ 可查看 Finder 原来的路径。",
            .helpSizeTitle: "所选项目的大小",
            .helpSizeBody: "在 Finder 中选择项目。总大小显示在底部；窗口较窄时显示在 Finer 图标旁。菜单中有精确字节数和“重新计算”。≥ 表示部分项目不可用。",
            .helpConflictTitle: "名称冲突",
            .helpConflictBody: "在复制和移动对话框中，Finer 将“保留两者”和“跳过”分开显示。要使用此功能，请在隐私设置中打开“辅助功能”里的 Finer。“停止”和“替换”仍是系统按钮。在此对话框中按 Esc 会按下“停止”并取消整个操作。",
            .helpSwitcherTitle: "切换窗口",
            .helpSwitcherBody: "⌘Tab 打开所有 App 的所有窗口，包括同一 App 的多个窗口。按住 ⌘ 并按 Tab 向前移动，按 Shift+Tab 向后移动；箭头键也可用。松开 ⌘ 切换到所选窗口，按 Esc 取消。要显示窗口预览，请允许 Finer 录制屏幕。",
            .gotIt: "知道了",
            .alertOK: "好",
            .pathUp: "向上一级",
            .pathCopyAll: "复制完整路径",
            .pathGo: "前往文件夹 (Return)",
            .pathAccessibility: "文件夹路径",
            .pathPlaceholder: "输入文件夹路径",
            .pathErrorEmpty: "请输入文件夹路径。",
            .pathErrorInvalid: "请输入此 Mac 上的路径或本地 file:// 地址。",
            .pathErrorNoBase: "此处需要完整路径，例如 ~/Downloads。",
            .pathErrorMissing: "找不到文件夹或无法访问。",
            .pathErrorFile: "这是一个文件。请输入文件夹。",
            .pathErrorChanged: "当前窗口或文件夹已更改。请重试。",
            .pathErrorUnavailable: "Finder 无法打开该文件夹。",
            .sizeLabel: "总大小：%@",
            .sizeSelectFiles: "在 Finder 中选择文件",
            .sizeCounting: "正在计算…",
            .sizeUnavailable: "无法获取大小",
            .sizeNoAccess: "无法访问",
            .sizeNotAvailableShort: "不适用",
            .sizeSelectedCount: "已选择：%ld",
            .sizeSkippedCount: "已跳过：%ld",
            .switchPreviewHint: "窗口预览 — 允许 Finer 录制屏幕",
            .switchSelected: "已选择",
            .switchPanelLabel: "Finer — 窗口切换",
            .applicationFallback: "应用程序",
            .conflictKeepBoth: "保留两者",
            .conflictSkip: "跳过",
            .conflictPanelTitle: "Finer · 名称冲突",
        ],
    ]
}
