import AppKit
import CoreGraphics
import Darwin
import ScreenCaptureKit

/// 通过 dlsym 调用已被 macOS 15 标记为废弃的 CGWindowListCreateImage：
/// ScreenCaptureKit 拿不到的部分窗口（其它 Space、最小化过）它能截到最后画面，所以保留为兜底通道。
private typealias LegacyCreateImage = @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> CGImage?

@MainActor
final class ThumbnailProvider {
    private static let legacyCreateImage: LegacyCreateImage? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
            return nil
        }
        return unsafeBitCast(symbol, to: LegacyCreateImage.self)
    }()

    /// 缩略图依赖 ScreenCaptureKit 的 SCWindow；返回 nil 表示取不到可用窗口列表，
    /// 最常见的原因是缺少「屏幕录制」权限。
    func shareableWindows() async -> [CGWindowID: SCWindow]? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else {
            return nil
        }
        var map: [CGWindowID: SCWindow] = [:]
        for window in content.windows {
            map[window.windowID] = window
        }
        return map
    }

    /// 截取窗口画面：ScreenCaptureKit → 旧 CGWindowList → nil。
    /// 最小化窗口也可能截到画面，所以不再依赖「是否最小化」来跳过。
    func capture(windowID: CGWindowID, window: SCWindow?, targetWidth: CGFloat) async -> NSImage? {
        if let window, let image = await captureWithScreenCaptureKit(window: window, targetWidth: targetWidth) {
            if let nsImage = await Self.thumbnail(from: image, targetWidth: targetWidth) {
                return nsImage
            }
        }
        if let legacy = Self.legacyCreateImage,
           let image = legacy(.null, .optionIncludingWindow, windowID, [.boundsIgnoreFraming]),
           let nsImage = await Self.thumbnail(from: image, targetWidth: targetWidth) {
            return nsImage
        }
        return nil
    }

    /// 空白帧判定要把整图缩绘到 16×16 画布，放到后台线程做，主线程只接收最终图片。
    private static func thumbnail(from image: CGImage, targetWidth: CGFloat) async -> NSImage? {
        let blank = await Task.detached(priority: .userInitiated) {
            Self.isBlank(image)
        }.value
        guard !blank else { return nil }
        return makeImage(from: image, targetWidth: targetWidth)
    }

    private func captureWithScreenCaptureKit(window: SCWindow, targetWidth: CGFloat) async -> CGImage? {
        let frame = window.frame
        guard frame.width > 0, frame.height > 0 else { return nil }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        // 按窗口所在屏幕的实际缩放取像素，而不是固定 2x；宽度跟随卡片宽度，避免放大发虚。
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

        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    private static func makeImage(from cgImage: CGImage, targetWidth: CGFloat) -> NSImage? {
        guard cgImage.width > 0, cgImage.height > 0 else { return nil }
        let aspect = CGFloat(cgImage.height) / CGFloat(cgImage.width)
        return NSImage(cgImage: cgImage, size: NSSize(width: targetWidth, height: targetWidth * aspect))
    }

    /// 全透明帧（最小化窗口常见的空画面）没有信息量，交给上一张缓存。
    private nonisolated static func isBlank(_ image: CGImage) -> Bool {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let context = pixels.withUnsafeMutableBytes({ buffer in
            CGContext(
                data: buffer.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))

        let first = Array(pixels[0..<4])
        guard first[3] < 8 else { return false }
        for index in stride(from: 4, to: pixels.count, by: 4) where pixels[index + 3] >= 8 {
            return false
        }
        return true
    }
}
