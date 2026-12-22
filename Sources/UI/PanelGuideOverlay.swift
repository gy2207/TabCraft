import AppKit

/// 拖动面板时在屏幕上显示居中的虚线指示线，松手立即隐藏。
final class PanelGuideOverlay {
    private var window: NSWindow?
    private var guideView: GuideView?

    func show(on screen: NSScreen) {
        if let existing = window {
            existing.setFrame(screen.frame, display: true)
            existing.orderFrontRegardless()
            return
        }

        let created = NSWindow(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.ignoresMouseEvents = true
        // 比面板低一层，指示线不会盖住面板本身。
        created.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        created.animationBehavior = .none

        let view = GuideView(frame: NSRect(origin: .zero, size: screen.frame.size))
        created.contentView = view

        window = created
        guideView = view
        created.orderFrontRegardless()
    }

    /// 吸附到中线时把对应那条线加重，作为「已对齐」的反馈。
    func setSnapped(x: Bool, y: Bool) {
        guideView?.snappedX = x
        guideView?.snappedY = y
    }

    func hide() {
        window?.orderOut(nil)
        guideView?.snappedX = false
        guideView?.snappedY = false
    }
}

private final class GuideView: NSView {
    var snappedX = false {
        didSet { if oldValue != snappedX { needsDisplay = true } }
    }
    var snappedY = false {
        didSet { if oldValue != snappedY { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let screen = window?.screen else { return }
        // 面板以可见区域中心为基准摆放，指示线也画在可见区域的中心。
        let visible = screen.visibleFrame
        let centerX = visible.midX - screen.frame.minX
        let centerY = visible.midY - screen.frame.minY

        let path = NSBezierPath()
        path.setLineDash([6, 5], count: 2, phase: 0)

        if snappedX {
            NSColor.white.withAlphaComponent(0.9).setStroke()
            path.lineWidth = 1.5
        } else {
            NSColor.white.withAlphaComponent(0.55).setStroke()
            path.lineWidth = 1
        }
        path.move(to: NSPoint(x: centerX, y: 0))
        path.line(to: NSPoint(x: centerX, y: bounds.height))
        path.stroke()

        let horizontal = NSBezierPath()
        horizontal.setLineDash([6, 5], count: 2, phase: 0)
        if snappedY {
            NSColor.white.withAlphaComponent(0.9).setStroke()
            horizontal.lineWidth = 1.5
        } else {
            NSColor.white.withAlphaComponent(0.55).setStroke()
            horizontal.lineWidth = 1
        }
        horizontal.move(to: NSPoint(x: 0, y: centerY))
        horizontal.line(to: NSPoint(x: bounds.width, y: centerY))
        horizontal.stroke()
    }
}
