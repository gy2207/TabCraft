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
    private var statusClearTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var loadingIndicatorTask: Task<Void, Never>?
    private var warmupTask: Task<Void, Never>?
    private var keyMonitor: Any?
    private var previousApplication: NSRunningApplication?
    private var settingsWindow: NSWindow?
    private var settingsCloseObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var changedActivationPolicy = false
    private var pendingInitialBackward = false
    /// 本次会话的列表范围：主快捷键「全部」、第二快捷键「仅指示灯亮的」。
    private var currentScope: ListScope = .all
    /// 用户一旦用键盘移动过焦点，就不再补发悬停事件，避免把焦点抢回指针位置。
    private var hoverNudgeSuspended = false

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
        model.onPanelDrag = { [weak self] in self?.dragPanel() }
        model.onPanelDragEnd = { [weak self] in self?.endPanelDrag() }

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

        // 启动后预热一次，让第一次唤起也能命中缓存。
        warmupTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard let self, !Task.isCancelled, !self.panel.isVisible else { return }
            _ = await self.enumerator.enumerate()
        }
    }

    // MARK: - 显示与隐藏

    func show(initialBackward: Bool = false, scope: ListScope = .all, combo: HotkeyCombo? = nil) {
        guard !panel.isVisible else { return }
        warmupTask?.cancel()
        warmupTask = nil

        currentScope = scope
        pendingInitialBackward = initialBackward
        hoverNudgeSuspended = false
        previousApplication = NSWorkspace.shared.frontmostApplication
        let settings = SettingsStore.shared.settings
        model.settings = settings
        // 右下角显示本次实际按下的快捷键，而不是设置里的主快捷键。
        model.activeHotkeyLabel = (combo ?? settings.hotkey).displayString
        model.items = []
        model.thumbnails = [:]

        // 上次枚举结果足够新时直接渲染，省掉一次完整等待；随后仍会后台刷新校准。
        let cachedItems = enumerator.recentItems().map { filtered($0, scope: scope) } ?? []
        if !cachedItems.isEmpty {
            model.items = cachedItems
            model.isLoading = false
            model.showsLoadingSpinner = false
            model.selectedIndex = pendingInitialBackward ? max(cachedItems.count - 1, 0) : (cachedItems.count > 1 ? 1 : 0)
            for item in cachedItems {
                if let image = thumbnails.cached(item.windowID) {
                    model.thumbnails[item.id] = image
                }
            }
            loadingIndicatorTask?.cancel()
            loadingIndicatorTask = nil
        } else {
            model.isLoading = true
            model.showsLoadingSpinner = false
            model.selectedIndex = 0

            // CGWindowList 列表通常几毫秒就回来，转圈延迟显示，避免闪一下。
            loadingIndicatorTask?.cancel()
            loadingIndicatorTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, !Task.isCancelled, self.model.isLoading else { return }
                self.model.showsLoadingSpinner = true
            }
        }

        positionPanel(rows: model.items.count > 0 ? model.items.count : 6, settings: settings)
        panel.alphaValue = 0
        // 必须强制激活：协作式 activate() 在后台常驻 App 上可能被忽略，
        // 面板拿不到 key window 状态时 SwiftUI 的 onHover 永远不会触发。
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }

        // 面板出现时指针可能已经停在某个条目上，补发不移动指针的鼠标事件，
        // 让 SwiftUI 的 onHover 立刻触发，焦点直接落到指针下面的条目。
        // 激活与视图布局都是异步的，早发的补发会丢失，所以分几个时间点重试。
        for delay in [0.2, 0.5, 0.9] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard self.panel.isVisible, !self.hoverNudgeSuspended else { return }
                self.nudgeHover()
            }
        }

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refresh()
        }
    }

    /// 向面板补发一次 mouseMoved，让指针下方条目的悬停状态立即生效。
    /// 外部合成的 HID 事件在 App 刚激活的瞬间可能被丢弃，这里直接投递到 App 事件队列。
    private func nudgeHover() {
        let screenPoint = NSEvent.mouseLocation
        let base = panel.convertPoint(fromScreen: screenPoint)
        let points = [base, CGPoint(x: base.x + 1, y: base.y), base]
        for point in points {
            guard let event = NSEvent.mouseEvent(
                with: .mouseMoved,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 0,
                pressure: 0
            ) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    func hidePanel() {
        rememberPanelOffsetIfDragged()
        endPanelDrag()
        panel.orderOut(nil)
        panel.alphaValue = 1
        pendingInitialBackward = false
        removeKeyMonitor()
        refreshTask?.cancel()
        thumbnailTask?.cancel()
        loadingIndicatorTask?.cancel()
        refreshTask = nil
        thumbnailTask = nil
        loadingIndicatorTask = nil
        currentWindows = [:]
        model.items = []
        model.thumbnails = [:]
        model.isLoading = false
        model.showsLoadingSpinner = false
        onSessionEnd?()
        warmCacheSoon()
    }

    /// 面板收起后预热一次窗口列表，下次唤起可以直接用缓存渲染首帧。
    private func warmCacheSoon() {
        warmupTask?.cancel()
        warmupTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, !Task.isCancelled, !self.panel.isVisible else { return }
            _ = await self.enumerator.enumerate()
        }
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
        hoverNudgeSuspended = true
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
            let width = min(760, visible.width - 80)
            let height = min(580, visible.height - 80)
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

            settingsCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.settingsWindow = nil
                    if let observer = self.settingsCloseObserver {
                        NotificationCenter.default.removeObserver(observer)
                        self.settingsCloseObserver = nil
                    }
                    self.restoreAccessoryPolicy()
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
        let previousSelectedID = model.selectedID
        let result = await enumerator.enumerate()
        guard !Task.isCancelled, panel.isVisible else { return }

        let items = filtered(result.items, scope: currentScope)
        // 枚举偶尔拿不到辅助功能数据而返回空列表；此时若直接覆盖，面板会突然变成
        // 「没有可切换的窗口」，期间按下的切换键也无处可去。保留已有列表更稳妥。
        if items.isEmpty, !model.items.isEmpty, !AXBridge.isTrusted(prompt: false) {
            model.isLoading = false
            model.showsLoadingSpinner = false
            positionPanel(rows: model.items.count, settings: model.settings)
            loadThumbnails()
            return
        }
        loadingIndicatorTask?.cancel()
        loadingIndicatorTask = nil
        currentWindows = [:]
        model.items = items
        model.isLoading = false
        model.showsLoadingSpinner = false
        if pendingInitialBackward {
            model.selectedIndex = max(items.count - 1, 0)
            pendingInitialBackward = false
        } else if let previousSelectedID,
                  let index = items.firstIndex(where: { $0.id == previousSelectedID }) {
            model.selectedIndex = index
        } else {
            model.selectedIndex = items.count > 1 ? 1 : 0
        }
        positionPanel(rows: items.count, settings: model.settings)
        loadThumbnails()
    }

    /// 按呼出方式过滤列表：.all 全部；.litOnly 只保留前台指示灯亮的窗口。
    private func filtered(_ items: [WindowItem], scope: ListScope) -> [WindowItem] {
        scope.apply(to: items)
    }

    private func loadThumbnails() {
        thumbnailTask?.cancel()
        guard model.settings.displayStyle == .thumbnail else { return }

        let items = model.items
        let width = DisplayMetrics(percent: model.settings.displayScalePercent).thumbnailWidth

        for item in items {
            if let cached = thumbnails.cached(item.windowID) {
                model.thumbnails[item.id] = cached
            }
        }

        guard items.contains(where: { !$0.isMinimized }) else { return }

        thumbnailTask = Task { [weak self] in
            guard let self else { return }
            // 列表先显示，SCK 的窗口对象和截图在后台补。
            let windows = await self.thumbnails.shareableWindows()
            guard !Task.isCancelled else { return }
            self.currentWindows = windows

            let candidates: [(WindowItem, SCWindow)] = items.compactMap { item in
                guard !item.isMinimized, let window = windows[item.windowID] else { return nil }
                return (item, window)
            }
            guard !candidates.isEmpty else { return }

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

        // 缓存列表可能已经过期（窗口刚被关闭）：切换前确认目标仍在，
        // 否则会收起面板却什么都没发生，看起来像切换失败。
        guard windowStillExists(item) else {
            model.removeItem(at: index)
            showStatus("该窗口已关闭")
            positionPanel(rows: model.items.count, settings: model.settings)
            if model.items.isEmpty {
                refreshTask?.cancel()
                refreshTask = Task { [weak self] in await self?.refresh() }
            }
            return
        }

        hidePanel()
        // 主动放弃前台身份，否则切换器会一直占着激活状态，目标应用拿不到键盘焦点。
        NSApp.deactivate()
        // 等切换器面板完全收起后再激活目标，避免目标应用被仍处于 key 状态的窗口压制。
        Task { @MainActor in
            let succeeded = WindowActions.activate(item)
            guard !succeeded else { return }
            // 激活失败：重新弹出面板并提示，避免用户以为已经切过去了。
            guard !panel.isVisible else { return }
            show(scope: currentScope, combo: nil)
            showStatus("切换失败，请重试")
        }
    }

    /// 切换前校验：应用级条目看进程是否还活着，真实窗口看 WindowServer 里是否还有该窗口。
    private func windowStillExists(_ item: WindowItem) -> Bool {
        if item.isAppOnly {
            return item.app?.isTerminated == false
        }
        guard let window = item.app else { return false }
        guard !window.isTerminated else { return false }
        return WindowEnumerator.containsWindow(id: item.windowID)
    }

    private func showStatus(_ message: String) {
        model.statusMessage = message
        statusClearTask?.cancel()
        statusClearTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2500))
            guard !Task.isCancelled else { return }
            self?.model.statusMessage = nil
        }
    }

    private func minimize(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        guard WindowActions.minimize(model.items[index]) else {
            showStatus("无法最小化该窗口")
            return
        }
        model.removeItem(at: index)
        positionPanel(rows: model.items.count, settings: model.settings)
        scheduleReconcile()
    }

    private func closeWindow(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        guard WindowActions.close(model.items[index]) else {
            showStatus("无法关闭该窗口")
            return
        }
        model.removeItem(at: index)
        positionPanel(rows: model.items.count, settings: model.settings)
        scheduleReconcile()
    }

    /// 关闭 / 最小化后短暂延迟再对账，让列表与真实窗口保持一致
    /// （例如关掉应用最后一个窗口后补出应用级条目）。
    private func scheduleReconcile() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled, self.panel.isVisible else { return }
            await self.refresh()
        }
    }

    /// ⌘Delete：关闭当前选中窗口；选中的是无窗口应用条目时直接退出该应用。
    func quickCloseSelected() {
        guard panel.isVisible, model.items.indices.contains(model.selectedIndex) else { return }
        let index = model.selectedIndex
        if model.items[index].isAppOnly {
            model.items[index].app?.terminate()
            model.removeItem(at: index)
            positionPanel(rows: model.items.count, settings: model.settings)
            scheduleReconcile()
        } else {
            closeWindow(at: index)
        }
    }

    // MARK: - 面板尺寸与位置

    private func positionPanel(rows: Int, settings: AppSettings) {
        let screen = screenUnderMouse()
        let visible = screen.visibleFrame

        var width: CGFloat
        var height: CGFloat

        if settings.layout == .horizontal && settings.displayStyle == .icon {
            // 横向图标条：宽度按数量自适应，超出屏幕时由视图缩小图标，不滚动。
            let bar = IconBarMetrics(percent: settings.displayScalePercent)
            let count = max(rows, 1)
            width = min(bar.idealWidth(count: count), visible.width - 80)
            let iconSize = bar.iconSize(forWidth: width, count: count)
            height = bar.barHeight(iconSize: iconSize)
        } else if settings.layout == .horizontal {
            // 横向缩略图：一行放不下自动换行，整体高度超出时再缩小卡片，始终在一个面板内放下。
            let layout = DisplayMetrics(percent: settings.displayScalePercent).thumbnailGrid(
                count: rows,
                maxWidth: visible.width - 60,
                maxHeight: visible.height - 60
            )
            width = layout.width
            height = layout.height
        } else {
            // 纵向：高度随条目数量自适应，行高不足时在视图内等比缩小，不滚动。
            let metrics = DisplayMetrics(percent: settings.displayScalePercent)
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

        // 纵向排列允许拖动面板：位置按「屏幕中心 + 偏移」还原，并夹在可见区域内。
        let isVertical = settings.layout == .vertical
        var centerX = visible.midX
        var centerY = visible.midY
        if isVertical {
            let offset = PanelPosition.offset
            centerX += offset.x
            centerY += offset.y
            centerX = min(max(centerX, visible.minX + width / 2), visible.maxX - width / 2)
            centerY = min(max(centerY, visible.minY + height / 2), visible.maxY - height / 2)
            if width >= visible.width { centerX = visible.midX }
            if height >= visible.height { centerY = visible.midY }
        }
        panel.isMovableByWindowBackground = false

        let frame = NSRect(
            x: centerX - width / 2,
            y: centerY - height / 2,
            width: width,
            height: height
        )
        panel.setFrame(frame, display: true)
    }

    // MARK: - 拖动记忆

    /// 拖动起点的鼠标位置与面板原点，用来把面板跟手移动。
    private var dragStartMouse: CGPoint?
    private var dragStartOrigin: CGPoint?
    private let guideOverlay = PanelGuideOverlay()

    /// 纵向排列下按住面板拖动：只移动窗口，拖动期间显示屏幕中心的虚线指示线。
    func dragPanel() {
        guard panel.isVisible, model.settings.layout == .vertical else { return }
        let mouse = NSEvent.mouseLocation
        if let startMouse = dragStartMouse, let startOrigin = dragStartOrigin {
            var origin = CGPoint(
                x: startOrigin.x + mouse.x - startMouse.x,
                y: startOrigin.y + mouse.y - startMouse.y
            )
            let visible = (panel.screen ?? screenUnderMouse()).visibleFrame
            let size = panel.frame.size

            // 靠近屏幕中心 8pt 内吸附，再由指示线变亮做反馈。
            let snapTolerance: CGFloat = 8
            let centerX = origin.x + size.width / 2
            let centerY = origin.y + size.height / 2
            let snapsX = abs(centerX - visible.midX) <= snapTolerance
            let snapsY = abs(centerY - visible.midY) <= snapTolerance
            if snapsX { origin.x = visible.midX - size.width / 2 }
            if snapsY { origin.y = visible.midY - size.height / 2 }

            // 始终让面板留在当前屏幕可见区域内。
            origin.x = min(max(origin.x, visible.minX), max(visible.maxX - size.width, visible.minX))
            origin.y = min(max(origin.y, visible.minY), max(visible.maxY - size.height, visible.minY))
            panel.setFrameOrigin(origin)
            guideOverlay.setSnapped(x: snapsX, y: snapsY)
        } else {
            dragStartMouse = mouse
            dragStartOrigin = panel.frame.origin
            guideOverlay.show(on: panel.screen ?? screenUnderMouse())
        }
    }

    func endPanelDrag() {
        dragStartMouse = nil
        dragStartOrigin = nil
        guideOverlay.hide()
    }

    /// 纵向排列下拖动过面板后，收起时记住相对屏幕中心的位置，下次唤出沿用。
    private func rememberPanelOffsetIfDragged() {
        guard model.settings.layout == .vertical, panel.isVisible else { return }
        let visible = (panel.screen ?? screenUnderMouse()).visibleFrame
        let dx = panel.frame.midX - visible.midX
        let dy = panel.frame.midY - visible.midY
        guard abs(dx) > 1 || abs(dy) > 1 else { return }
        PanelPosition.offset = CGPoint(x: dx, y: dy)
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

            // 面板显示时按 ⌘Delete 快速关闭当前选中项（事件点击不可用时的兜底路径）。
            if self.model.settings.quickCloseEnabled, commandFlags == .command,
               event.keyCode == 51 || event.keyCode == 117 {
                self.quickCloseSelected()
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
