import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Captures small window images off the main thread. Captures are serialised:
/// each request waits for the previous one, which keeps a large switcher from
/// sending a burst of full-size captures to the system at once.
final class SwitchCapture {
    private let queue = DispatchQueue(label: "Finer.switcher.capture", qos: .userInitiated)
    private let lock = NSLock()
    private var generation = 0
    private var shareable: [CGWindowID: SCWindow] = [:]
    private var shareableAt = Date.distantPast

    @discardableResult
    func begin() -> Int {
        lock.lock()
        generation += 1
        let value = generation
        lock.unlock()
        queue.async { [weak self] in
            self?.shareable = [:]
            self?.shareableAt = .distantPast
        }
        return value
    }

    func cancel() {
        lock.lock()
        generation += 1
        lock.unlock()
    }

    private func isCurrent(_ token: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return token == generation
    }

    /// Completion runs on a background queue with the captured image, or nil
    /// when the window is gone, protected, minimised on an older system, or
    /// Screen Recording permission is missing.
    func request(_ window: SwitchWindow, box: CGSize, scale: CGFloat, token: Int,
                 completion: @escaping (CGImage?) -> Void) {
        queue.async { [weak self] in
            guard let self, self.isCurrent(token), SystemWindows.screenCaptureAllowed else {
                completion(nil)
                return
            }
            let image: CGImage?
            if #available(macOS 26.0, *) {
                if let shareable = self.shareableWindow(for: window.id) {
                    let filter = SCContentFilter(desktopIndependentWindow: shareable)
                    image = self.captureScreenshot(filter, window: window, box: box, scale: scale)
                } else {
                    image = nil
                }
            } else {
                if let full = SystemWindows.captureWindow(window.id) {
                    image = Self.downscale(full, window: window, box: box, scale: scale)
                } else {
                    image = nil
                }
            }
            guard self.isCurrent(token) else {
                completion(nil)
                return
            }
            completion(image)
        }
    }

    /// Cache the ScreenCaptureKit inventory while the feature is on. A failed
    /// or empty lookup is retried after two seconds instead of disabling
    /// captures for the rest of the session (for example right after the user
    /// grants Screen Recording).
    private func shareableWindow(for id: CGWindowID) -> SCWindow? {
        if let window = shareable[id] { return window }
        if shareableAt != .distantPast, Date().timeIntervalSince(shareableAt) < 2.0 {
            return nil
        }
        let semaphore = DispatchSemaphore(value: 0)
        var found: [CGWindowID: SCWindow] = [:]
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) { content, error in
            if let content, error == nil {
                for window in content.windows { found[window.windowID] = window }
            }
            semaphore.signal()
        }
        let ready = semaphore.wait(timeout: .now() + 2.5) == .success
        shareableAt = Date()
        if ready { shareable = found }
        return shareable[id]
    }

    @available(macOS 26.0, *)
    private func captureScreenshot(_ filter: SCContentFilter, window: SwitchWindow,
                                   box: CGSize, scale: CGFloat) -> CGImage? {
        let pixels = Self.pixelSize(for: window, box: box, scale: scale)
        let configuration = SCScreenshotConfiguration()
        configuration.width = Int(pixels.width)
        configuration.height = Int(pixels.height)
        configuration.showsCursor = false
        configuration.dynamicRange = .sdr
        let semaphore = DispatchSemaphore(value: 0)
        var image: CGImage?
        SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration) { output, error in
            if error == nil { image = output?.sdrImage }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2.0)
        return image
    }

    static func pixelSize(for window: SwitchWindow, box: CGSize, scale: CGFloat) -> CGSize {
        let width = window.frame.width >= 80 ? window.frame.width : 800
        let height = window.frame.height >= 40 ? window.frame.height : 500
        let available = CGSize(width: max(1, box.width * scale), height: max(1, box.height * scale))
        let factor = min(available.width / width, available.height / height)
        return CGSize(width: max(1, (width * factor).rounded()),
                      height: max(1, (height * factor).rounded()))
    }

    private static func downscale(_ image: CGImage, window: SwitchWindow, box: CGSize, scale: CGFloat) -> CGImage? {
        let pixels = pixelSize(for: window, box: box, scale: scale)
        let width = max(1, Int(pixels.width))
        let height = max(1, Int(pixels.height))
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
