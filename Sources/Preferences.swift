import Foundation

struct Features {
    let store: UserDefaults
    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: ["showPath": true, "showSize": true, "showChoices": true,
                                  "showSwitcher": true, "deleteShortcuts": true])
    }
    var path: Bool {
        get { store.bool(forKey: "showPath") }
        nonmutating set { store.set(newValue, forKey: "showPath") }
    }
    var size: Bool {
        get { store.bool(forKey: "showSize") }
        nonmutating set { store.set(newValue, forKey: "showSize") }
    }
    var conflicts: Bool {
        get { store.bool(forKey: "showChoices") }
        nonmutating set { store.set(newValue, forKey: "showChoices") }
    }
    var switcher: Bool {
        get { store.bool(forKey: "showSwitcher") }
        nonmutating set { store.set(newValue, forKey: "showSwitcher") }
    }
    var deleteShortcuts: Bool {
        get { store.bool(forKey: "deleteShortcuts") }
        nonmutating set { store.set(newValue, forKey: "deleteShortcuts") }
    }
    /// Finder features that start the Finder polling loop. The window switcher
    /// has its own lifecycle and must not keep that loop alive.
    var needsAutomation: Bool { path || size }
    var needsAccessibility: Bool { conflicts || switcher || deleteShortcuts }
    var any: Bool { needsAutomation || conflicts || deleteShortcuts }
    var everything: Bool { any || switcher }

    // A previous prompt is not a permission grant. With local signing even a
    // rebuild of the same version can invalidate the previous approval.
    enum AccessPrompt: Equatable { case none, firstRun, reconnect }

    /// One prompt per build covers all features that need Accessibility.
    func accessPrompt(trusted: Bool, build: String, explicit: Bool = false) -> AccessPrompt {
        guard needsAccessibility else { return .none }
        let last = store.string(forKey: "conflictAccessBuild")
        let oldInstall = last != nil || store.bool(forKey: "askedAX")
        if trusted {
            if last != build { store.set(build, forKey: "conflictAccessBuild") }
            return .none
        }
        guard explicit || last != build else { return .none }
        store.set(build, forKey: "conflictAccessBuild")
        return oldInstall ? .reconnect : .firstRun
    }

    /// The Screen Recording prompt is only for the switcher's previews. It is
    /// asked once per build unless the user explicitly retries from the menu.
    func shouldRequestScreenAccess(trusted: Bool, build: String, explicit: Bool = false) -> Bool {
        guard switcher else { return false }
        let last = store.string(forKey: "screenAccessBuild")
        if trusted {
            if last != build { store.set(build, forKey: "screenAccessBuild") }
            return false
        }
        guard explicit || last != build else { return false }
        store.set(build, forKey: "screenAccessBuild")
        return true
    }
}
