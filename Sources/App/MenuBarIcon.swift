import AppKit
import CoreGraphics

/// 图标绘制：菜单栏小图标与 App 大图标共用同一套构图，可在设置里切换。
///
/// 两种构图：
/// - `passThrough`：箭头横向穿过 ⌘，交叉处镂空
/// - `badge`：⌘ 完整居中，右下角挂一枚斜箭头角标
///
/// 菜单栏图标用 NSImage 的 drawingHandler 现场矢量绘制，不预生成固定倍率位图：
/// 位图在 1x 屏上会被缩小重采样导致发虚；符号是矢量，绘制时按屏幕倍率直接栅格化。
enum MenuBarIcon {
    // 实测结果：SF Symbol 的图像框四边有留白，字形只占其中一部分。
    // 按图像框缩放会让字形看起来偏小，这里按可见范围反推绘制尺寸。
    private static let commandVisibleHeightRatio: CGFloat = 0.845
    private static let badgeVisibleHeightRatio: CGFloat = 0.82

    static func image(style: IconStyle, pointSize: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(style: style, in: rect, ctx: ctx)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TabCraft"
        return image
    }

    /// Dock、关于页用的大图标；经典线稿直接取 bundle 里打包好的图标
    static func appIcon(style: AppIconStyle, size: CGFloat = 512) -> NSImage {
        if style == .classic,
           let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let bundled = NSImage(contentsOf: url) {
            return bundled
        }
        let composed: IconStyle = style == .badge ? .badge : .passThrough
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            drawAppIcon(style: composed, in: rect, ctx: ctx)
            return true
        }
    }

    // MARK: - 菜单栏小图标

    private static func draw(style: IconStyle, in rect: CGRect, ctx: CGContext) {
        let size = min(rect.width, rect.height)
        switch style {
        case .classic:
            drawClassic(in: rect, size: size, ctx: ctx)
        case .passThrough:
            drawPassThrough(in: rect, size: size, ctx: ctx)
        case .badge:
            drawBadge(in: rect, size: size, ctx: ctx)
        }
    }

    /// 经典线稿：细线勾出的 ⌘ + 空心长箭头横穿，压缩到 18pt 也能看出线稿感
    private static func drawClassic(in rect: CGRect, size: CGFloat, ctx: CGContext, color: NSColor? = nil) {
        let stroke = max(0.9, size * 0.055)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let glyphWidth = size * 0.74
        let loopDiameter = glyphWidth * 0.32
        let side = glyphWidth - loopDiameter
        let square = CGRect(
            x: center.x - side / 2,
            y: center.y - side / 2,
            width: side,
            height: side
        )

        // 空心箭头：长杆 + 大三角头
        let shaftHalf = size * 0.07
        let headBase = rect.minX + size * 0.56
        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: rect.minX + size * 0.02, y: center.y - shaftHalf))
        arrow.addLine(to: CGPoint(x: headBase, y: center.y - shaftHalf))
        arrow.addLine(to: CGPoint(x: headBase, y: center.y - size * 0.22))
        arrow.addLine(to: CGPoint(x: rect.minX + size * 0.97, y: center.y))
        arrow.addLine(to: CGPoint(x: headBase, y: center.y + size * 0.22))
        arrow.addLine(to: CGPoint(x: headBase, y: center.y + shaftHalf))
        arrow.addLine(to: CGPoint(x: rect.minX + size * 0.02, y: center.y + shaftHalf))
        arrow.closeSubpath()

        let tint = (color ?? .black).cgColor

        // ⌘ 先画，箭头经过的地方直接空出来
        ctx.saveGState()
        let mask = CGMutablePath()
        mask.addRect(rect)
        mask.addPath(arrow)
        ctx.addPath(mask)
        ctx.clip(using: .evenOdd)

        ctx.setStrokeColor(tint)
        ctx.setLineWidth(stroke)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(CGPath(
            roundedRect: square,
            cornerWidth: side * 0.10,
            cornerHeight: side * 0.10,
            transform: nil
        ))
        ctx.strokePath()

        let radius = loopDiameter / 2
        for corner in [
            CGPoint(x: square.minX, y: square.minY),
            CGPoint(x: square.maxX, y: square.minY),
            CGPoint(x: square.minX, y: square.maxY),
            CGPoint(x: square.maxX, y: square.maxY)
        ] {
            ctx.addEllipse(in: CGRect(
                x: corner.x - radius,
                y: corner.y - radius,
                width: loopDiameter,
                height: loopDiameter
            ))
            ctx.strokePath()
        }
        ctx.restoreGState()

        // 箭头只描边，保持线稿的空心感
        ctx.setStrokeColor(tint)
        ctx.setLineWidth(stroke * 0.92)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(arrow)
        ctx.strokePath()
    }

    private static func drawPassThrough(in rect: CGRect, size: CGFloat, ctx: CGContext, color: NSColor? = nil) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard let command = symbol("command", pointSize: size * 1.2, color: color),
              let arrow = symbol("arrow.right", pointSize: size * 1.2, color: color) else { return }

        let commandRect = centeredRect(
            for: command,
            visibleHeight: size * 0.82,
            visibleHeightRatio: commandVisibleHeightRatio,
            center: center
        )

        // 箭头比 ⌘ 扁一点，横向拉长贯穿整个图标，头部探出 ⌘ 右侧
        let arrowHeight = size * 0.46
        let arrowRect = CGRect(
            x: center.x - size * 0.49,
            y: center.y - arrowHeight / 2,
            width: size * 0.98,
            height: arrowHeight
        )

        // 先在 ⌘ 上把箭头经过的横带挖空，再把箭头叠上去
        let notchHeight = max(2, size * 0.14)
        let notch = CGRect(
            x: rect.minX,
            y: center.y - notchHeight / 2,
            width: rect.width,
            height: notchHeight
        )
        ctx.saveGState()
        let mask = CGMutablePath()
        mask.addRect(rect)
        mask.addRect(notch)
        ctx.addPath(mask)
        ctx.clip(using: .evenOdd)
        command.draw(in: commandRect)
        ctx.restoreGState()

        arrow.draw(in: arrowRect)
    }

    private static func drawBadge(
        in rect: CGRect,
        size: CGFloat,
        ctx: CGContext,
        color: NSColor? = nil,
        commandScale: CGFloat = 0.72,
        offsetX: CGFloat = -0.06,
        offsetY: CGFloat = 0.06,
        badgeScale: CGFloat = 0.34,
        cutHole: Bool = true,
        holeGapRatio: CGFloat = 0.04
    ) {
        guard let command = symbol("command", pointSize: size * 1.2, color: color),
              let badge = symbol("arrow.up.right", pointSize: size * 1.2, color: color) else { return }

        // ⌘ 略向左上偏移，给右下角的角标腾位置
        let commandCenter = CGPoint(x: rect.midX + size * offsetX, y: rect.midY + size * offsetY)
        let commandRect = centeredRect(
            for: command,
            visibleHeight: size * commandScale,
            visibleHeightRatio: commandVisibleHeightRatio,
            center: commandCenter
        )

        let badgeRect = centeredRect(
            for: badge,
            visibleHeight: size * badgeScale,
            visibleHeightRatio: badgeVisibleHeightRatio,
            center: .zero
        )
        let badgeFrame = CGRect(
            x: rect.maxX - badgeRect.width - size * 0.01,
            y: rect.minY + size * 0.01,
            width: badgeRect.width,
            height: badgeRect.height
        )

        if cutHole {
            // 角标周围留一圈空隙，避免和 ⌘ 的右下角粘成一团
            let gap = max(0.7, size * holeGapRatio)
            let hole = badgeFrame.insetBy(dx: -gap, dy: -gap)
            ctx.saveGState()
            let mask = CGMutablePath()
            mask.addRect(rect)
            mask.addRoundedRect(in: hole, cornerWidth: gap * 2, cornerHeight: gap * 2)
            ctx.addPath(mask)
            ctx.clip(using: .evenOdd)
            command.draw(in: commandRect)
            ctx.restoreGState()
        } else {
            command.draw(in: commandRect)
        }

        badge.draw(in: badgeFrame)
    }

    // MARK: - App 大图标

    private static func drawAppIcon(style: IconStyle, in rect: CGRect, ctx: CGContext) {
        // 圆角方底：石墨渐变，圆角比例贴近 macOS 图标规范
        let inset = rect.width * 0.045
        let body = rect.insetBy(dx: inset, dy: inset)
        let radius = body.width * 0.2237
        ctx.saveGState()
        ctx.addPath(CGPath(
            roundedRect: body,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        ))
        ctx.clip()
        let colors = [
            CGColor(srgbRed: 0.24, green: 0.26, blue: 0.30, alpha: 1),
            CGColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1)
        ] as CFArray
        if let space = CGColorSpace(name: CGColorSpace.sRGB),
           let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: body.midX, y: body.maxY),
                end: CGPoint(x: body.midX, y: body.minY),
                options: []
            )
        }
        ctx.restoreGState()

        // 符号层直接用白色符号绘制：不再从模板图取遮罩，
        // 否则角标那圈用于分离的空隙会被当成一块深色底衬在白色符号上。
        // 大图标留白充足，角标不需要挖洞，直接错开摆位即可。
        let glyphRect = body.insetBy(dx: body.width * 0.20, dy: body.height * 0.20)
        let glyphSize = glyphRect.width
        switch style {
        case .classic, .passThrough:
            drawPassThrough(in: glyphRect, size: glyphSize, ctx: ctx, color: .white)
        case .badge:
            drawBadge(
                in: glyphRect,
                size: glyphSize,
                ctx: ctx,
                color: .white,
                commandScale: 0.72,
                offsetX: -0.06,
                offsetY: 0.06,
                badgeScale: 0.34,
                cutHole: true,
                holeGapRatio: 0.012
            )
        }
    }

    // MARK: - 通用

    /// 按「可见高度」反推绘制矩形，并把可见范围居中到指定点
    private static func centeredRect(
        for image: NSImage,
        visibleHeight: CGFloat,
        visibleHeightRatio: CGFloat,
        center: CGPoint
    ) -> CGRect {
        guard image.size.height > 0 else { return .zero }
        let drawnHeight = visibleHeight / visibleHeightRatio
        let drawnWidth = drawnHeight * (image.size.width / image.size.height)
        return CGRect(
            x: center.x - drawnWidth / 2,
            y: center.y - drawnHeight / 2,
            width: drawnWidth,
            height: drawnHeight
        )
    }

    private static func symbol(_ name: String, pointSize: CGFloat, color: NSColor? = nil) -> NSImage? {
        let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold))
        guard let color else { return base }
        return base?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
    }
}
