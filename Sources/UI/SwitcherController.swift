import AppKit
import SwiftUI
import ScreenCaptureKit

@MainActor
final class SwitcherController {
    private let panel = SwitcherPanel()
    private let model = SwitcherModel()
    private let enumerator = WindowEnumerator()
    private let thumbnails = ThumbnailProvider()

    private var hostingView: NSHostingView<SwitcherView>!
    private var currentWindows: [CGWindowID: SCWindow] = [:]
    private var refreshTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var keyMonitor: Any?
    private var previousApplication: NSRunningApplication?
    private var settingsWindow: NSWindow?
    private var resignObserver: NSObjectProtocol?
    private var changedActivationPolicy = false
    private var pendingInitialBackward = false

    var onSessionEnd: (() -> Void)?

    init() {
        hostingView = NSHostingView(rootView: SwitcherView(model: model))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        model.onActivate = { [weak self] index in self?.commit(at: index) }
        model.onMinimize = { [weak self] index in self?.minimize(at: index) }
        model.onClose = { [weak self] index in self?.closeWindow(at: index) }
        model.onCancel = { [weak self] in self?.cancel() }

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible, self.panel.alphaValue > 0 else { return }
                self.hidePanel()
            }
        }
    }

    // MARK: - 显示与隐藏

    func show(initialBackward: Bool = false) {
        guard !panel.isVisible else { return }

        pendingInitialBackward = initialBackward
        previousApplication = NSWorkspace.shared.frontmostApplication
        let settings = SettingsStore.shared.settings
        model.settings = settings
        model.items = []
        model.thumbnails = [:]
        model.isLoading = true
        model.selectedIndex = 0

        positionPanel(rows: 6, settings: settings)
        panel.alphaValue = 0
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refresh()
        }
    }

    func hidePanel() {
        panel.orderOut(nil)
        panel.alphaValue = 1
        pendingInitialBackward = false
        removeKeyMonitor()
        refreshTask?.cancel()
        thumbnailTask?.cancel()
        refreshTask = nil
        thumbnailTask = nil
        currentWindows = [:]
        model.items = []
        model.thumbnails = [:]
        onSessionEnd?()
    }

    func cancel() {
        let app = previousApplication
        hidePanel()
        if let app, app.processIdentifier != getpid() {
            app.activate(options: [])
        }
    }

    func moveSelection(backward: Bool) {
        guard panel.isVisible else { return }
        model.move(by: backward ? -1 : 1)
    }

    func commitSelection() {
        guard panel.isVisible else { return }
        let index = model.selectedIndex
        guard model.items.indices.contains(index) else {
            cancel()
            return
        }
        commit(at: index)
    }

    // MARK: - 偏好设置

    func showSettings() {
        if settingsWindow == nil {
            let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let width = min(740, visible.width - 80)
            let height = min(560, visible.height - 80)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "TabCraft 偏好设置"
            window.contentView = NSHostingView(rootView: SettingsView())
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window

            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.restoreAccessoryPolicy()
                }
            }
        }

        // 菜单栏 App 默认是 accessory，无法可靠抢到焦点；打开设置时临时切到 regular。
        if NSApp.activationPolicy() == .accessory {
            changedActivationPolicy = true
            NSApp.setActivationPolicy(.regular)
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    var isSettingsVisible: Bool {
        settingsWindow?.isVisible == true
    }

    private func restoreAccessoryPolicy() {
        changedActivationPolicy = false
        // 关闭设置后按 Dock 是否显示恢复激活策略。
        if SettingsStore.shared.settings.showInDock {
            NSApp.setActivationPolicy(.regular)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - 数据刷新

    private func refresh() async {
        let result = await enumerator.enumerate()
        guard !Task.isCancelled, panel.isVisible else { return }

        currentWindows = result.windows
        model.items = result.items
        model.isLoading = false
        if pendingInitialBackward {
            model.selectedIndex = max(result.items.count - 1, 0)
            pendingInitialBackward = false
        } else {
            model.selectedIndex = result.items.count > 1 ? 1 : 0
        }
        positionPanel(rows: result.items.count, settings: model.settings)
        loadThumbnails()
    }

    private func loadThumbnails() {
        thumbnailTask?.cancel()
        guard model.settings.displayStyle == .thumbnail else { return }

        let items = model.items
        let width = DisplayMetrics(scale: model.settings.displayScale).thumbnailWidth

        for item in items {
            if let cached = thumbnails.cached(item.windowID) {
                model.thumbnails[item.id] = cached
            }
        }

        let candidates: [(WindowItem, SCWindow)] = items.compactMap { item in
            guard !item.isMinimized, let window = currentWindows[item.windowID] else { return nil }
            return (item, window)
        }
        guard !candidates.isEmpty else { return }

        thumbnailTask = Task { [weak self] in
            guard let self else { return }
            for start in stride(from: 0, to: candidates.count, by: 4) {
                if Task.isCancelled { return }
                let end = min(start + 4, candidates.count)
                let slice = Array(candidates[start..<end])

                await withTaskGroup(of: (String, NSImage?).self) { group in
                    for (item, window) in slice {
                        group.addTask { @MainActor in
                            let image = await self.thumbnails.capture(window: window, targetWidth: width)
                            return (item.id, image)
                        }
                    }
                    for await (id, image) in group {
                        if let image {
                            self.model.thumbnails[id] = image
                        }
                    }
                }
            }
        }
    }

    // MARK: - 操作

    private func commit(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let item = model.items[index]
        hidePanel()
        // 等切换器面板完全收起后再激活目标，避免目标应用被仍处于 key 状态的窗口压制。
        Task { @MainActor in
            WindowActions.activate(item)
        }
    }

    private func minimize(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        WindowActions.minimize(model.items[index])
        model.removeItem(at: index)
        positionPanel(rows: model.items.count, settings: model.settings)
    }

    private func closeWindow(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        WindowActions.close(model.items[index])
        model.removeItem(at: index)
        positionPanel(rows: model.items.count, settings: model.settings)
    }

    // MARK: - 面板尺寸与位置

    private func positionPanel(rows: Int, settings: AppSettings) {
        let screen = screenUnderMouse()
        let visible = screen.visibleFrame

        var width: CGFloat
        var height: CGFloat

        if settings.layout == .horizontal && settings.displayStyle == .icon {
            // 横向图标条：宽度按数量自适应，超出屏幕时由视图缩小图标，不滚动。
            let bar = IconBarMetrics(scale: settings.displayScale)
            let count = max(rows, 1)
            width = min(bar.idealWidth(count: count), visible.width - 80)
            let iconSize = bar.iconSize(forWidth: width, count: count)
            height = bar.barHeight(iconSize: iconSize)
        } else if settings.layout == .horizontal {
            // 横向缩略图：宽度按条目数量自适应。
            let metrics = DisplayMetrics(scale: settings.displayScale)
            let count = CGFloat(max(rows, 1))
            width = metrics.cardWidth * count + 20 + 6 * CGFloat(max(rows - 1, 0))
            height = metrics.horizontalPanelHeight
        } else {
            // 纵向：高度随条目数量自适应，行高不足时在视图内等比缩小，不滚动。
            let metrics = DisplayMetrics(scale: settings.displayScale)
            let chrome: CGFloat = 50
            let baseRowHeight = settings.displayStyle == .icon
                ? metrics.iconRowHeight
                : metrics.thumbnailRowHeight
            let desired = chrome + CGFloat(max(rows, 1)) * baseRowHeight
            width = metrics.verticalPanelWidth
            height = desired
        }

        width = min(width, visible.width - 60)
        height = min(height, visible.height - 60)

        let frame = NSRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height
        )
        panel.setFrame(frame, display: true)
    }

    private func screenUnderMouse() -> NSScreen {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    // MARK: - 键盘

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, event.window === self.panel else { return event }

            // 面板显示时按 ⌘, 直接切到偏好设置。
            let commandFlags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == 43, commandFlags == .command {
                self.hidePanel()
                self.showSettings()
                return nil
            }

            switch event.keyCode {
            case 53: // Esc
                self.cancel()
                return nil
            case 36, 76: // Return / Enter
                self.commitSelection()
                return nil
            case 123, 126: // ← / ↑
                self.model.move(by: -1)
                return nil
            case 124, 125: // → / ↓
                self.model.move(by: 1)
                return nil
            case 48: // Tab
                self.model.move(by: event.modifierFlags.contains(.shift) ? -1 : 1)
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
