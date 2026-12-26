import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
L10n.current = L10n.stored(in: .standard)
let delegate = App()
app.delegate = delegate
app.run()
