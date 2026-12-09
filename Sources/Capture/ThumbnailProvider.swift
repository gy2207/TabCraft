import AppKit
import ScreenCaptureKit

@MainActor
final class ThumbnailProvider {
    private var cache: [CGWindowID: NSImage] = [:]
    private var cacheOrder: [CGWindowID] = []
    private var cacheBytes = 0
    /// 按字节而不是张数限制缓存，避免高分辨率窗口把内存撑大。
    private let byteLimit = 16 * 1024 * 1024

    func cached(_ windowID: CGWindowID) -> NSImage? {
        cache[windowID]
    }

    /// 缩略图仍然依赖 ScreenCaptureKit 的 SCWindow；只在需要缩略图时按需获取。
    func shareableWindows() async -> [CGWindowID: SCWindow] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else {
            return [:]
        }
        var map: [CGWindowID: SCWindow] = [:]
        for window in content.windows {
            map[window.windowID] = window
        }
        return map
    }

    func capture(window: SCWindow, targetWidth: CGFloat) async -> NSImage? {
        let frame = window.frame
        guard frame.width > 0, frame.height > 0 else { return nil }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        // 按窗口所在屏幕的实际缩放取像素，而不是固定 2x。
        let scale = NSScreen.screens.first { $0.frame.intersects(frame) }?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 2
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
        if let old = cache[windowID] {
            cacheBytes -= estimatedBytes(old)
            cacheOrder.removeAll { $0 == windowID }
        }

        cache[windowID] = image
        cacheOrder.append(windowID)
        cacheBytes += estimatedBytes(image)

        while cacheBytes > byteLimit, cacheOrder.count > 1 {
            let evicted = cacheOrder.removeFirst()
            if let old = cache.removeValue(forKey: evicted) {
                cacheBytes -= estimatedBytes(old)
            }
        }
    }

    private func estimatedBytes(_ image: NSImage) -> Int {
        let pixels = image.representations.map { $0.pixelsWide * $0.pixelsHigh }.max()
        if let pixels, pixels > 0 {
            return pixels * 4
        }
        return max(1, Int(image.size.width * image.size.height * 4))
    }
}
