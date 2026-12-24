import AppKit
import CoreGraphics

/// 菜单栏图标：与应用图标同一母题——一条箭头横向穿过 ⌘，交叉处留出缺口。
enum MenuBarIcon {
    static func image(pointSize: CGFloat = 18) -> NSImage {
        let scale: CGFloat = 2
        let pixels = Int(pointSize * scale)
        let size = pointSize

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let image: CGImage

        if let ctx = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .high
            ctx.scaleBy(x: scale, y: scale)

            let centerY = size * 0.5
            let arrowWidth = max(1.15, size * 0.062)
            let notchWidth = arrowWidth + max(1.0, size * 0.100)
            let arrowStart = size * 0.10
            let arrowEnd = size * 0.62
            let arrowTip = size * 0.90
            let arrowHalf = size * 0.145

            let arrow = CGMutablePath()
            arrow.move(to: CGPoint(x: arrowStart, y: centerY))
            arrow.addLine(to: CGPoint(x: arrowEnd, y: centerY))
            arrow.move(to: CGPoint(x: arrowEnd, y: centerY + arrowHalf))
            arrow.addLine(to: CGPoint(x: arrowTip, y: centerY))
            arrow.addLine(to: CGPoint(x: arrowEnd, y: centerY - arrowHalf))

            // ⌘ 单独画在一层，先把箭头经过的横带挖空
            if let glyphCtx = CGContext(
                data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ), let glyph = glyphImage(pointSize: size * 0.70, scale: scale) {
                glyphCtx.interpolationQuality = .high
                glyphCtx.scaleBy(x: scale, y: scale)
                glyphCtx.draw(glyph, in: CGRect(x: 0, y: 0, width: size, height: size))
                glyphCtx.setBlendMode(.clear)
                let notch = CGMutablePath()
                notch.move(to: CGPoint(x: arrowStart, y: centerY))
                notch.addLine(to: CGPoint(x: size * 0.78, y: centerY))
                glyphCtx.addPath(notch.copy(strokingWithWidth: notchWidth, lineCap: .round, lineJoin: .round, miterLimit: 10))
                glyphCtx.fillPath()
                if let glyphLayer = glyphCtx.makeImage() {
                    ctx.draw(glyphLayer, in: CGRect(x: 0, y: 0, width: size, height: size))
                }
            }

            ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            ctx.setLineWidth(arrowWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(arrow)
            ctx.strokePath()

            image = ctx.makeImage() ?? CGImage.empty
        } else {
            return NSImage(size: NSSize(width: pointSize, height: pointSize))
        }

        let result = NSImage(cgImage: image, size: NSSize(width: pointSize, height: pointSize))
        result.isTemplate = true
        result.accessibilityDescription = "TabCraft"
        return result
    }

    /// 把 ⌘ 符号按可见范围居中铺满给定尺寸
    private static func glyphImage(pointSize: CGFloat, scale: CGFloat) -> CGImage? {
        guard let symbol = NSImage(systemSymbolName: "command", accessibilityDescription: nil),
              let configured = symbol.withSymbolConfiguration(
                  NSImage.SymbolConfiguration(pointSize: pointSize * 1.35, weight: .regular)
              ) else { return nil }
        var rect = CGRect(origin: .zero, size: configured.size)
        guard let raw = configured.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }

        // 量出可见范围，按中心对齐，避免符号自带留白把图形挤偏
        let rep = NSBitmapImageRep(cgImage: raw)
        var minX = rep.pixelsWide, minY = rep.pixelsHigh, maxX = 0, maxY = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.06 else { continue }
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return raw }

        let box = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        let pixels = Int(pointSize * scale)
        guard let ctx = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return raw }

        ctx.interpolationQuality = .high
        ctx.scaleBy(x: scale, y: scale)
        let factor = pointSize / max(box.width, box.height)
        let drawW = CGFloat(raw.width) * factor
        let drawH = CGFloat(raw.height) * factor
        let drawX = pointSize / 2 - box.midX * factor
        let topInset = pointSize / 2 - box.midY * factor
        ctx.draw(raw, in: CGRect(x: drawX, y: pointSize - topInset - drawH, width: drawW, height: drawH))
        return ctx.makeImage() ?? raw
    }
}

private extension CGImage {
    static var empty: CGImage {
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }
}
