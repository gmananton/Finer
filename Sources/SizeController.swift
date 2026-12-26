import AppKit

/// The path editor never waits for a directory walk or Finder alias resolution.
final class SizeController {
    private let reader = SelectionReader()
    private let reads = DispatchQueue(label: "Finer.selection", qos: .userInitiated)
    private let scans = DispatchQueue(label: "Finer.files", qos: .utility)
    private let overlay = SizeOverlay()
    private var window: SizeWindow?
    private var selection: Selection?
    private var report: Measurement?
    private var token: ScanToken?
    private var lastFinished = 0.0
    private var lastRead = 0.0
    private var epoch = 0
    private var reading = false
    private var showing = false
    private var fallback = false
    private var error: Error?
    var onStatus: ((_ fallback: String, _ description: String) -> Void)?
    var count: Int { selection?.count ?? 0 }
    var exactBytes: Int64? {
        guard token == nil, let report, report.skipped == 0 else { return nil }
        return report.bytes
    }
    var title: String {
        if let error { return error.localizedDescription }
        guard count > 0 else { return L10n.t(.sizeSelectFiles) }
        guard let report else { return L10n.t(.sizeCounting) }
        guard report.available else { return L10n.t(.sizeUnavailable) }
        let prefix = report.skipped > 0 ? "≥ " : ""
        let suffix = token != nil && lastFinished == 0 ? "…" : ""
        return SizeText.label(prefix + SizeText.format(report.bytes) + suffix)
            + "  ·  " + SizeText.exact(report.bytes) + " " + L10n.byteUnit
    }
    var detail: String {
        var text = L10n.format(.sizeSelectedCount, count)
        if let report, report.skipped > 0 { text += "   ·   " + L10n.format(.sizeSkippedCount, report.skipped) }
        return text
    }

    private func clear() {
        token?.cancel()
        token = nil
        selection = nil
        report = nil
        lastFinished = 0
        showing = false
        fallback = false
        error = nil
        overlay.hide()
        onStatus?("", "")
    }

    func stop() {
        epoch += 1
        window = nil
        lastRead = 0
        clear()
        reads.async { [reader] in reader.reset() }
    }

    func move(to target: SizeWindow) {
        if let window, window.id != target.id { stop() }
        guard window != target else { return }
        window = target
        if showing && !overlay.reposition(target) != fallback { render() }
    }

    func poll(_ target: SizeWindow) {
        move(to: target)
        let now = ProcessInfo.processInfo.systemUptime
        let interval = count > 10_000 ? 1.8 : (count > 1_000 ? 0.75 : 0.20)
        guard !reading, now - lastRead >= interval else { return }
        reading = true
        lastRead = now
        let generation = epoch
        reads.async { [weak self, reader] in
            let result = autoreleasepool { Result { try reader.read(id: target.id) } }
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                guard generation == self.epoch, self.window?.id == target.id else { return }
                switch result {
                case .success(let value): self.accept(value)
                case .failure(let failure):
                    self.clear()
                    self.error = failure
                }
            }
        }
    }

    func accept(_ items: Selection?) {
        error = nil
        guard let items, items.count > 0 else {
            if selection != nil { clear() }
            return
        }
        if selection != items {
            clear()
            selection = items
            measure(items)
        } else if token == nil, let report, !report.hasFolders, items.count <= 250,
                  ProcessInfo.processInfo.systemUptime - lastFinished > 3 {
            measure(items)
        }
    }

    /// Re-render the selection with the newly selected interface language.
    func languageChanged() {
        guard selection != nil else { return }
        render()
    }

    func refresh() {
        guard let selection else { return }
        lastFinished = 0
        report = nil
        measure(selection)
        render()
    }

    private func measure(_ items: Selection) {
        token?.cancel()
        let job = ScanToken()
        token = job
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
            guard let self, self.token === job, self.report == nil else { return }
            self.render()
        }
        scans.asyncAfter(deadline: .now() + .milliseconds(65)) { [weak self] in
            guard !job.cancelled else { return }
            let result = SizeScanner.measure(items, token: job) { progress in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.token === job else { return }
                    self.report = progress
                    self.render()
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.token === job, let result else { return }
                self.token = nil
                self.report = result
                self.lastFinished = ProcessInfo.processInfo.systemUptime
                self.render()
            }
        }
    }

    private func render() {
        guard let window, selection != nil else { return }
        var text = L10n.t(.sizeCounting)
        var compact = "…"
        if let report {
            if !report.available {
                text = L10n.t(.sizeNoAccess)
                compact = L10n.t(.sizeNotAvailableShort)
            } else {
                let prefix = report.skipped > 0 ? "≥ " : ""
                let suffix = token != nil && lastFinished == 0 ? "…" : ""
                text = prefix + SizeText.format(report.bytes) + suffix
                compact = prefix + SizeText.format(report.bytes, compact: true) + suffix
            }
        }
        showing = true
        fallback = !overlay.present(window, text: text, compact: compact)
        onStatus?(fallback ? compact : "", SizeText.label(text))
    }
}
