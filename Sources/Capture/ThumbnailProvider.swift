import AppKit
import ScreenCaptureKit

@MainActor
final class ThumbnailProvider {
    private var cache: [CGWindowID: NSImage] = [:]
    private var cacheOrder: [CGWindowID] = []
    private let cacheLimit = 80

    func cached(_ windowID: CGWindowID) -> NSImage? {
        cache[windowID]
    }

    func capture(window: SCWindow, targetWidth: CGFloat) async -> NSImage? {
        let frame = window.frame
        guard frame.width > 0, frame.height > 0 else { return nil }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let scale: CGFloat = 2
        let pixelWidth = max(160, Int(targetWidth * scale))
        let aspect = frame.height / frame.width
        configuration.width = pixelWidth
        configuration.height = max(90, Int(CGFloat(pixelWidth) * aspect))
        configuration.scalesToFit = true
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.pixelFormat = kCVPixelFormatType_32BGRA

        guard let image = try? await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        ) else { return nil }

        let nsImage = NSImage(cgImage: image, size: NSSize(width: targetWidth, height: targetWidth * aspect))
        store(nsImage, for: window.windowID)
        return nsImage
    }

    private func store(_ image: NSImage, for windowID: CGWindowID) {
        cache[windowID] = image
        cacheOrder.removeAll { $0 == windowID }
        cacheOrder.append(windowID)
        while cacheOrder.count > cacheLimit {
            let evicted = cacheOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
    }
}
