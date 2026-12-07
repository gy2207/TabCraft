import AppKit

/// 菜单栏图标：与应用图标同一母题——圆角方框内的上下双箭头。
enum MenuBarIcon {
    static func image(pointSize: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { _ in
            NSColor.black.setStroke()

            let inset = pointSize * 0.09
            let box = NSRect(
                x: inset,
                y: inset,
                width: pointSize - inset * 2,
                height: pointSize - inset * 2
            )
            let frame = NSBezierPath(
                roundedRect: box,
                xRadius: pointSize * 0.24,
                yRadius: pointSize * 0.24
            )
            frame.lineWidth = max(1.1, pointSize * 0.072)
            frame.stroke()

            let centerX = pointSize / 2
            let halfWidth = pointSize * 0.29
            let chevrons: [(armY: CGFloat, apexY: CGFloat)] = [
                (pointSize * 0.45, pointSize * 0.29),
                (pointSize * 0.55, pointSize * 0.71)
            ]
            for chevron in chevrons {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: centerX - halfWidth, y: chevron.armY))
                path.line(to: NSPoint(x: centerX, y: chevron.apexY))
                path.line(to: NSPoint(x: centerX + halfWidth, y: chevron.armY))
                path.lineWidth = max(1.2, pointSize * 0.085)
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TabCraft"
        return image
    }
}
