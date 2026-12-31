import AppKit
import SwiftUI
import ScreenCaptureKit

@MainActor
final class SwitcherController {
    private let panel = SwitcherPanel()
    private let model = SwitcherModel()
    private let enumerator = WindowEnumerator()
    private let thumbnails = ThumbnailProvider()
    /// 预览图缓存：内存 + 运行期临时磁盘，退出时清空。
    private let thumbnailStore = ThumbnailStore.shared

    private var hostingView: NSHostingView<SwitcherView>!
    private var refreshTask: Task<Void, Never>?
    private var statusClearTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var loadingIndicatorTask: Task<Void, Never>?
    private var warmupTask: Task<Void, Never>?
    private var keyMonitor: Any?
    private var previousApplication: NSRunningApplication?
    private var settingsWindow: NSWindow?
    /// 本次会话里被临时收起的设置窗口：呼出切换器时它不该跟着一起被提到前台。
    private var stashedSettingsWindow = false
    private var settingsCloseObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var pendingInitialBackward = false
    /// 本次会话的列表范围：主快捷键「全部」、第二快捷键「仅指示灯亮的」。
    private var currentScope: ListScope = .all
    /// 当前会话的完整列表（未经输入过滤），过滤后才是面板上显示的 model.items。
    private var allItems: [WindowItem] = []
    /// 呼出面板前焦点窗口的标识（pid|标题），用于「不显示当前窗口」。
    private var frontWindowKey: String?
    /// 呼出面板前焦点窗口的窗口号：标题不可靠时用它精确判断当前窗口。
    private var frontWindowID: CGWindowID?
    /// 用户一旦用键盘移动过焦点，就不再补发悬停事件，避免把焦点抢回指针位置。
    private var hoverNudgeSuspended = false

    var onSessionEnd: (() -> Void)?
    /// 本次会话是否已经呼出（面板可能还没真正显示出来）。
    private var sessionPending = false
    /// 面板呈现（激活自己、显示窗口）的延迟任务；快速点按时会被取消，直接切换。
    private var presentTask: Task<Void, Never>?
    /// 本次会话是否已经用「真实枚举结果」排过版。
    /// 首次呈现用的是缓存条目数（可能是占位 6 条），那次排版的尺寸不代表最终大小；
    /// 枚举结果回来改尺寸时必须重新居中，否则面板会保留旧左上角、看起来偏离屏幕中心。
    private var sessionOriginLocked = false
    /// 「跟随桌面焦点」用的屏幕：在呼出瞬间按当前焦点窗口算好，整个会话沿用它。
    /// 不能每次排版现算——面板激活后前台应用已经变成 TabCraft，焦点窗口也就变了。
    private var focusScreen: NSScreen?

    init() {
        SwitcherController.shared = self
        hostingView = NSHostingView(rootView: SwitcherView(model: model))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        model.onActivate = { [weak self] index in self?.commit(at: index) }
        model.onMinimize = { [weak self] index in self?.minimize(at: index) }
        model.onClose = { [weak self] index in self?.closeWindow(at: index) }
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
        warmCacheSoon()
    }

    // MARK: - 显示与隐藏

    func show(initialBackward: Bool = false, scope: ListScope = .all, combo: HotkeyCombo? = nil) {
        // 正在看尺寸预览时直接按快捷键：先收起预览，按正常流程呼出。
        if isPreviewing { endPreview() }
        guard !panel.isVisible, !sessionPending else { return }
        warmupTask?.cancel()
        warmupTask = nil
        sessionPending = true

        currentScope = scope
        pendingInitialBackward = initialBackward
        hoverNudgeSuspended = false
        didDragPanel = false
        sessionOriginLocked = false
        // 每次呼出都是新会话：清掉上次的输入过滤，并把当前焦点窗口记为最近使用。
        model.query = ""
        quickKeyFilterLetter = nil
        noteFrontmostWindow()
        previousApplication = NSWorkspace.shared.frontmostApplication
        let settings = SettingsStore.shared.settings
        model.settings = settings
        // 「跟随桌面焦点」要在激活自己之前算好目标屏幕，否则前台应用已经变成本程序。
        focusScreen = settings.panelScreenMode == .focusedScreen ? screenOfFocusedWindow() : nil
        // 右下角显示本次实际按下的快捷键，而不是设置里的主快捷键。
        model.activeHotkeyLabel = Localized.hotkey(combo ?? settings.hotkey)
        model.items = []
        model.thumbnails = [:]

        // 上次枚举结果足够新时直接渲染，省掉一次完整等待；随后仍会后台刷新校准。
        // 缓存可能是几十秒前的：先按当前 MRU 重排，快速连切时第二项才是真正的「上一个窗口」。
        let cachedItems = filtered(orderedByMRU(enumerator.recentItems() ?? []), scope: scope)
        allItems = cachedItems
        if !cachedItems.isEmpty {
            model.items = cachedItems
            model.isLoading = false
            model.showsLoadingSpinner = false
            model.selectedIndex = pendingInitialBackward ? max(cachedItems.count - 1, 0) : initialSelection(cachedItems.count)
            fillMemoryThumbnails(for: cachedItems)
            loadingIndicatorTask?.cancel()
            loadingIndicatorTask = nil
        } else {
            model.isLoading = true
            model.showsLoadingSpinner = false
            model.selectedIndex = 0

            // 枚举通常几十毫秒就回来；转圈延迟久一点再显示，避免偶尔慢一拍的
            // 「正在读取窗口…」在面板上闪一下。
            loadingIndicatorTask?.cancel()
            loadingIndicatorTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, !Task.isCancelled, self.model.isLoading else { return }
                self.model.showsLoadingSpinner = true
            }
        }

        positionPanel(rows: model.items.count > 0 ? model.items.count : 6, settings: settings)
        assignQuickKeys()
        panel.alphaValue = 0
        // 延迟呈现面板：快速点按快捷键时用户只是想在最近两个窗口间切换，
        // 如果在延迟内就松手，则完全不弹面板、也不把自己激活到前台，直接切过去。
        presentTask?.cancel()
        presentTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard let self, !Task.isCancelled, self.sessionPending else { return }
            self.presentPanel()
        }

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refresh()
        }
    }

    // MARK: - 尺寸预览

    /// 设置页需要在调尺寸时唤起预览面板，这里留一个弱引用入口。
    static weak var shared: SwitcherController?
    private var previewTask: Task<Void, Never>?
    private var isPreviewing = false

    /// 所见即所得的尺寸预览：按当前设置现场排版真实面板，放在设置窗口那一屏的右下角，
    /// 不吃焦点、不响应鼠标，调参停手 2 秒后自动收起；继续拖动滑杆会重新计时。
    func previewPanel() {
        guard !sessionPending, !panel.isVisible || isPreviewing else { return }
        let settings = SettingsStore.shared.settings
        model.settings = settings
        if !isPreviewing {
            guard let settingsWindow, settingsWindow.isVisible else { return }
            isPreviewing = true
            model.query = ""
            quickKeyFilterLetter = nil
            focusScreen = nil
            let cached = filtered(orderedByMRU(enumerator.recentItems() ?? []), scope: .all)
            allItems = cached
            model.items = cached
            model.isLoading = false
            model.showsLoadingSpinner = false
            model.selectedIndex = 0
            fillMemoryThumbnails(for: cached)
            assignQuickKeys()
        }
        positionPanel(rows: max(model.items.count, 1), settings: settings)
        placePreviewPanel()
        panel.ignoresMouseEvents = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        previewTask?.cancel()
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.endPreview()
        }
    }

    /// 预览固定在设置窗口所在屏幕的右下角：面板在屏幕中央会盖住正在拖动的滑杆。
    private func placePreviewPanel() {
        guard let screen = settingsWindow?.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrame(
            NSRect(x: area.maxX - size.width - 40, y: area.minY + 40, width: size.width, height: size.height),
            display: true
        )
    }

    func endPreview() {
        guard isPreviewing else { return }
        previewTask?.cancel()
        previewTask = nil
        isPreviewing = false
        panel.ignoresMouseEvents = false
        panel.orderOut(nil)
        model.items = []
        model.thumbnails = [:]
        model.isLoading = false
        model.showsLoadingSpinner = false
    }

    /// 用当前 MRU 记录重排缓存列表：应用级按 AppMRU，应用内按窗口级 MRU。
    /// 缓存列表是枚举时排好的，快速连切时它是过期的；这里在内存里按最新顺序重排，
    /// 保证「再点一次」选到的是上一个窗口，而不是刚切过去的那个。
    private func orderedByMRU(_ items: [WindowItem]) -> [WindowItem] {
        guard model.settings.sortMode == .recent, items.count > 1 else { return items }
        // 没记录过的应用退回它在列表里的原始位置，避免所有未知应用挤在末尾
        // 互相比较窗口级排名，把不同应用的窗口交错排乱。
        var appFallback: [pid_t: Int] = [:]
        for (offset, item) in items.enumerated() where appFallback[item.pid] == nil {
            appFallback[item.pid] = 10_000 + offset
        }
        var appRank: [pid_t: Int] = [:]
        for item in items where appRank[item.pid] == nil {
            let tracked = AppMRUTracker.shared.rank(of: item.pid)
            appRank[item.pid] = tracked == Int.max ? (appFallback[item.pid] ?? Int.max) : tracked
        }
        var windowRank: [String: Int] = [:]
        for item in items {
            windowRank[item.id] = WindowMRUTracker.shared.rank(pid: item.pid, title: item.displayTitle)
        }
        return items.enumerated().sorted { lhs, rhs in
            let leftApp = appRank[lhs.element.pid] ?? Int.max
            let rightApp = appRank[rhs.element.pid] ?? Int.max
            if leftApp != rightApp { return leftApp < rightApp }
            let leftWindow = windowRank[lhs.element.id] ?? Int.max
            let rightWindow = windowRank[rhs.element.id] ?? Int.max
            if leftWindow != rightWindow { return leftWindow < rightWindow }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// 真正把面板显示出来：激活自己、成为 key window、淡入并补发悬停事件。
    private func presentPanel() {
        // 设置窗口开着但不是当前焦点窗口时，激活本应用会把本 App 的所有窗口一起提到前台，
        // 表现就是「一按 ⌘Tab，设置面板跟着一起冒出来」。先把它临时收起，会话结束后原样放回。
        if let settingsWindow, settingsWindow.isVisible, !settingsWindow.isKeyWindow {
            stashedSettingsWindow = true
            settingsWindow.orderOut(nil)
        }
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

        // 只有本次真的拖动过才写位置记忆，避免其它模式开关面板就把已记住的位置覆盖成居中。
        if didDragPanel {
            rememberPanelCenter()
            didDragPanel = false
        }
        if isPreviewing { endPreview() }
        endPanelDrag()
        presentTask?.cancel()
        presentTask = nil
        sessionPending = false
        focusScreen = nil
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
        quickKeyFilterLetter = nil
        model.items = []
        model.thumbnails = [:]
        model.isLoading = false
        model.showsLoadingSpinner = false
        // 把临时藏起来的设置窗口放回去。此时本应用还在前台，窗口回到原位置；
        // 紧接着若切换到别的应用，它会自然落到目标应用后面，不会盖住别人。
        if stashedSettingsWindow {
            stashedSettingsWindow = false
            settingsWindow?.orderFront(nil)
        }
        onSessionEnd?()
        warmCacheSoon()
    }

    /// 面板收起后预热一次窗口列表，下次唤起可以直接用缓存渲染首帧。
    private func warmCacheSoon() {
        warmupTask?.cancel()
        warmupTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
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
        // 面板可能还没呈现出来（快速连按），这里按会话状态放行，保证按键不丢。
        guard sessionPending else { return }
        hoverNudgeSuspended = true
        model.move(by: backward ? -1 : 1)
    }

    /// 按住 Tab / 反向键时的连续移动：和触控板滚动一样到底就停，不绕回另一端。
    /// 返回是否真的挪动了一格，没挪动（已到两端）时由调用方停止重复。
    func moveSelectionRepeating(backward: Bool) -> Bool {
        guard sessionPending, !model.items.isEmpty else { return false }
        hoverNudgeSuspended = true
        let before = model.selectedIndex
        model.moveClamped(by: backward ? -1 : 1)
        return model.selectedIndex != before
    }

    /// 触控板 / 滚轮移动焦点：横向布局按左右、纵向布局按上下，另一轴作兜底。
    /// 方向遵循「内容跟手」——滑动方向与列表滚动方向一致；到列表两端就停住，不循环。
    func handleScroll(stepsX: Int, stepsY: Int) {
        guard sessionPending else { return }
        let horizontal = model.settings.layout == .horizontal
        let primary = horizontal ? stepsX : stepsY
        let secondary = horizontal ? stepsY : stepsX
        let steps = primary != 0 ? primary : secondary
        guard steps != 0 else { return }
        hoverNudgeSuspended = true
        // 一次手势最多走 3 项，到边界就停，不再从另一端绕回来。
        // 正向滚动（内容向上走）＝ 往列表后面翻，与滚动文档时的观感一致。
        let delta = (steps > 0 ? 1 : -1) * min(abs(steps), 3)
        let before = model.selectedIndex
        model.moveClamped(by: delta)
        // 到列表两端没挪动就不震，避免用户贴着边界滑时一直空震。
        if model.selectedIndex != before, model.settings.scrollHapticFeedback {
            HapticFeedback.step()
        }
    }

    func commitSelection() {
        guard sessionPending else { return }
        // 冷启动第一次呼出时列表可能还没枚举完：等一次再切，避免快速点按丢事件。
        guard !model.items.isEmpty else {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard let self, self.sessionPending else { return }
                if self.model.items.isEmpty {
                    self.cancel()
                } else {
                    self.commitSelection()
                }
            }
            return
        }
        // 面板已经弹出时尊重用户的选择；还没弹出（快速点按）则直接挑「不是当前窗口」的那一项，
        // 不再依赖缓存列表的顺序，避免选到当前窗口导致看起来没切换。
        let index = panel.isVisible ? model.selectedIndex : quickTapTargetIndex()
        commit(at: index)
    }

    /// 快速点按的目标窗口：跳过当前窗口/当前应用，保证每次点按都能产生一次可见的切换。
    private func quickTapTargetIndex() -> Int {
        let items = model.items
        guard items.count > 1 else { return 0 }
        if pendingInitialBackward { return items.count - 1 }
        // 优先按窗口号跳过当前窗口：AX 标题与 CGWindowList 标题常不一致，
        // 用标题比较会把当前窗口当成目标，切过去等于没切。
        if let windowID = frontWindowID,
           let index = items.firstIndex(where: { $0.windowID != windowID }) {
            return index
        }
        if let key = frontWindowKey,
           let index = items.firstIndex(where: { Self.windowKey(pid: $0.pid, title: $0.displayTitle) != key }) {
            return index
        }
        let frontPid = frontWindowKey.flatMap { pid_t($0.split(separator: "|").first ?? "") }
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontPid, frontPid != getpid(),
           let index = items.firstIndex(where: { $0.pid != frontPid }) {
            return index
        }
        return min(1, items.count - 1)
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
            window.title = Localized.text("TabCraft 偏好设置")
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
            NSApp.setActivationPolicy(.regular)
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.title = Localized.text("TabCraft 偏好设置")
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    /// 界面语言变化后刷新设置窗口标题（AppKit 的文字不跟 SwiftUI 的 locale 走）。
    func refreshSettingsWindowTitle() {
        settingsWindow?.title = Localized.text("TabCraft 偏好设置")
    }

    var isSettingsVisible: Bool {
        settingsWindow?.isVisible == true
    }

    private func restoreAccessoryPolicy() {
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
        // 面板是延迟呈现的，枚举可能先于它完成；这里按会话状态判断，
        // 否则会把结果丢掉，面板呈现后一直停在「加载中」。
        guard !Task.isCancelled, sessionPending else { return }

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
        allItems = items
        let visibleItems = filteredItems(from: items)
        model.items = visibleItems
        model.isLoading = false
        model.showsLoadingSpinner = false
        if pendingInitialBackward {
            model.selectedIndex = max(visibleItems.count - 1, 0)
            pendingInitialBackward = false
        } else if let previousSelectedID,
                  let index = visibleItems.firstIndex(where: { $0.id == previousSelectedID }) {
            model.selectedIndex = index
        } else {
            model.selectedIndex = initialSelection(visibleItems.count)
        }
        positionPanel(rows: visibleItems.count, settings: model.settings)
        // 真实列表已经排过版：此后再改尺寸（关闭 / 最小化 / 隐藏条目）只钉住顶边，不再重新居中。
        sessionOriginLocked = true
        assignQuickKeys()
        loadThumbnails()
    }

    /// 按呼出方式过滤列表：.all 全部；.litOnly 只保留前台指示灯亮的窗口。
    /// 开启「不显示当前窗口」时再排除呼出前的焦点窗口；若它是唯一窗口则保留，避免空面板。
    private func filtered(_ items: [WindowItem], scope: ListScope) -> [WindowItem] {
        let result = scope.apply(to: items)
        guard model.settings.hideCurrentWindow else { return result }
        let kept: [WindowItem]
        if let windowID = frontWindowID {
            kept = result.filter { $0.windowID != windowID }
        } else if let key = frontWindowKey {
            kept = result.filter { Self.windowKey(pid: $0.pid, title: $0.displayTitle) != key }
        } else {
            return result
        }
        return kept.isEmpty ? result : kept
    }

    /// 默认选中项：隐藏当前窗口时第一项就是「上一个窗口」，不必再跳过首位。
    private func initialSelection(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        return model.settings.hideCurrentWindow ? 0 : (count > 1 ? 1 : 0)
    }

    // MARK: - 输入即过滤

    /// 字母直达按下字母后收窄到的字母；nil 表示没有处于字母筛选状态。
    private var quickKeyFilterLetter: String?

    /// 按应用名首字母筛候选；不同应用可以共用同一字母，之后再走 1…9 的二级候选。
    /// 窗口标题的首字母也算命中：角标用的是应用名（中文按拼音），但用户往往直接按
    /// 眼前窗口标题的首字母，只认应用名会让这些按键「按了没反应」。
    private func items(withInitial letter: String, in items: [WindowItem]) -> [WindowItem] {
        items.filter { item in
            if QuickKeyAssigner.initialLetter(of: item.appName).map(String.init) == letter { return true }
            return QuickKeyAssigner.initialLetter(of: item.displayTitle).map(String.init) == letter
        }
    }

    /// 当前应显示的条目：先按关键词筛选，再按字母直达选中的字母筛选。
    private func filteredItems(from items: [WindowItem]) -> [WindowItem] {
        let searched = WindowSearch.filter(items, query: model.query)
        guard let letter = quickKeyFilterLetter else { return searched }
        return self.items(withInitial: letter, in: searched)
    }

    /// 分配字母用的条目池：只按关键词筛选，不受字母筛选影响，保证收窄后角标字母不变。
    private var quickKeyPoolItems: [WindowItem] {
        WindowSearch.filter(allItems, query: model.query)
    }

    /// 按当前关键词重新筛选，并尽量保持选中项不跳。
    private func applyQuery() {
        let previousSelectedID = model.selectedID
        let items = filteredItems(from: allItems)
        model.items = items
        if let previousSelectedID, let index = items.firstIndex(where: { $0.id == previousSelectedID }) {
            model.selectedIndex = index
        } else {
            model.selectedIndex = 0
        }
        positionPanel(rows: items.count, settings: model.settings)
    }

    func appendQuery(_ text: String) {
        model.query += text
        applyQuery()
    }

    func deleteQueryCharacter() {
        guard !model.query.isEmpty else { return }
        model.query.removeLast()
        applyQuery()
    }

    func clearQuery() {
        guard !model.query.isEmpty else { return }
        model.query = ""
        applyQuery()
    }

    /// 字母直达模式下为当前列表分配按键：一级按应用首字母，二级候选按 1…9；
    /// 搜索模式下清空。
    private func assignQuickKeys() {
        guard model.settings.inputMode == .quickKey else {
            if !model.quickKeys.isEmpty { model.quickKeys = [:] }
            return
        }
        model.quickKeys = quickKeyFilterLetter == nil
            ? QuickKeyAssigner.assign(to: quickKeyPoolItems)
            : QuickKeyAssigner.assignSubKeys(to: model.items)
    }

    /// 字母直达的第一阶段：先把列表收窄到该字母的候选（可能跨应用），
    /// 之后松开 ⌘ 或按 Return 才真正进入，期间还能用方向键在候选里挑。
    /// 该字母只有一个候选时不必再走这一步，直接切换过去。
    private func previewQuickKey(_ letter: String) {
        guard model.settings.inputMode == .quickKey else { return }
        let candidates = items(withInitial: letter, in: quickKeyPoolItems)
        guard !candidates.isEmpty else { return }

        // 唯一候选即直达：省掉二级筛选，也不需要再按一次 Return。
        // 关掉该设置后，唯一候选也先收窄到列表，松开 ⌘ 或按 Return 才进入。
        if candidates.count == 1, model.settings.quickKeyDirectSwitch {
            quickKeyFilterLetter = letter
            let items = filteredItems(from: allItems)
            model.items = items
            model.selectedIndex = 0
            commitSelection()
            return
        }

        let previousID = model.selectedID
        quickKeyFilterLetter = letter
        let items = filteredItems(from: allItems)
        model.items = items
        if let previousIndex = items.firstIndex(where: { $0.id == previousID }) {
            model.selectedIndex = previousIndex
        } else {
            model.selectedIndex = 0
        }
        // 二级候选换成 1…9，直接按键就能进入对应窗口。
        assignQuickKeys()
        // 列表收窄会重新触发行悬停，这里锁住键盘选中的目标。
        model.holdKeyboardSelection()
        positionPanel(rows: items.count, settings: model.settings)
    }

    /// 撤销字母筛选，回到完整列表。
    private func clearQuickKeyFilter() {
        guard quickKeyFilterLetter != nil else { return }
        quickKeyFilterLetter = nil
        let items = filteredItems(from: allItems)
        model.items = items
        model.selectedIndex = 0
        assignQuickKeys()
        model.holdKeyboardSelection()
        positionPanel(rows: items.count, settings: model.settings)
    }

    /// 唤出时把当前焦点窗口记为最近使用：用户刚离开的那个窗口应该排在最前。
    /// 顺带记下它的标识，供「不显示当前窗口」过滤使用。
    private func noteFrontmostWindow() {
        frontWindowKey = nil
        frontWindowID = nil
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = AXBridge.element(element, kAXFocusedWindowAttribute as CFString),
              let title = AXBridge.string(window, kAXTitleAttribute as CFString) else { return }
        // AX 标题与 CGWindowList 的标题经常不一致（例如 Chrome 会多出「 - 内存用量高 …」后缀），
        // 窗口号才是判断「是不是同一个窗口」的可靠依据。
        frontWindowID = AXBridge.windowID(of: window)
        WindowMRUTracker.shared.note(pid: app.processIdentifier, title: title)
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        frontWindowKey = Self.windowKey(
            pid: app.processIdentifier,
            title: trimmed.isEmpty ? (app.localizedName ?? "") : trimmed
        )
    }

    private static func windowKey(pid: pid_t, title: String) -> String {
        "\(pid)|\(title)"
    }

    /// 同时从可见列表与完整列表里移除，避免过滤后残留已关闭的条目。
    private func removeItem(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let id = model.items[index].id
        model.removeItem(at: index)
        allItems.removeAll { $0.id == id }
        assignQuickKeys()
    }

    private func loadThumbnails() {
        thumbnailTask?.cancel()
        guard model.settings.displayStyle == .thumbnail else { return }

        let items = model.items
        // 截图宽度跟随面板里实际的显示宽度（网格会把卡片放大到接近面板宽），
        // 避免按固定卡片宽度截出来再放大发虚；上限防止内存被撑大。
        let displayed = panel.frame.width > 0
            ? panel.frame.width - 32
            : DisplayMetrics(percent: model.settings.displayScalePercent).cardWidth
        let width = min(max(displayed, 160), 480)

        // 内存缓存立即填上：最小化、刚关掉又重开的窗口也能显示最后一帧。
        // 首帧只查内存，磁盘兜底交给后台任务，避免呼出时主线程卡在解码上。
        let pending = fillMemoryThumbnails(for: items)

        let targets = items.filter { !$0.isAppOnly }
        guard !targets.isEmpty else { return }

        thumbnailTask = Task { [weak self] in
            guard let self else { return }
            // 内存里没有的先从磁盘补（后台解码），再开始新的截图。
            for item in pending {
                if Task.isCancelled { return }
                let stableKey = self.stableThumbnailKey(for: item)
                if let cached = await self.thumbnailStore.diskImage(windowID: item.windowID, stableKey: stableKey) {
                    self.model.thumbnails[item.id] = cached
                }
            }
            // 列表先显示，SCK 的窗口对象和截图在后台补。
            guard let windows = await self.thumbnails.shareableWindows() else {
                // 没有屏幕录制权限时只剩缓存可用，明确告诉用户原因。
                if self.model.thumbnails.isEmpty {
                    self.showStatus("需要屏幕录制权限才能显示预览图")
                }
                return
            }
            guard !Task.isCancelled else { return }

            for start in stride(from: 0, to: targets.count, by: 4) {
                if Task.isCancelled { return }
                let slice = Array(targets[start..<min(start + 4, targets.count)])

                await withTaskGroup(of: (String, String, CGWindowID, NSImage?).self) { group in
                    for item in slice {
                        group.addTask { @MainActor in
                            let image = await self.thumbnails.capture(
                                windowID: item.windowID,
                                window: windows[item.windowID],
                                targetWidth: width
                            )
                            return (item.id, self.stableThumbnailKey(for: item), item.windowID, image)
                        }
                    }
                    for await (id, stableKey, windowID, image) in group {
                        guard let image else { continue }
                        self.thumbnailStore.save(image, windowID: windowID, stableKey: stableKey)
                        self.model.thumbnails[id] = image
                    }
                }
            }
        }
    }

    /// 用内存里的缩略图回填面板，返回还没命中的条目（交给后台从磁盘与截图补）。
    @discardableResult
    private func fillMemoryThumbnails(for items: [WindowItem]) -> [WindowItem] {
        var pending: [WindowItem] = []
        for item in items {
            if let cached = thumbnailStore.memoryImage(windowID: item.windowID) {
                model.thumbnails[item.id] = cached
            } else {
                pending.append(item)
            }
        }
        return pending
    }

    private func stableThumbnailKey(for item: WindowItem) -> String {
        ThumbnailStore.stableKey(
            bundleID: item.app?.bundleIdentifier,
            appName: item.appName,
            title: item.displayTitle
        )
    }

    // MARK: - 操作

    private func commit(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let item = model.items[index]

        // 缓存列表可能已经过期（窗口刚被关闭）：切换前确认目标仍在，
        // 否则会收起面板却什么都没发生，看起来像切换失败。
        guard windowStillExists(item) else {
            removeItem(at: index)
            showStatus("该窗口已关闭")
            positionPanel(rows: model.items.count, settings: model.settings)
            if model.items.isEmpty {
                refreshTask?.cancel()
                refreshTask = Task { [weak self] in await self?.refresh() }
            }
            return
        }

        // 先记账再激活：快速连切时下一次呼出必须立刻看到正确顺序，
        // 系统激活通知会晚一拍，不能依赖它。
        WindowMRUTracker.shared.note(pid: item.pid, title: item.displayTitle)
        AppMRUTracker.shared.note(pid: item.pid)

        hidePanel()
        // 主动放弃前台身份，否则切换器会一直占着激活状态，目标应用拿不到键盘焦点。
        NSApp.deactivate()
        // 等切换器面板完全收起后再激活目标，避免目标应用被仍处于 key 状态的窗口压制。
        Task { @MainActor in
            let succeeded = WindowActions.activate(item)
            if succeeded { return }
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
        // 合成窗口号来自 AX、WindowServer 里查不到，进程还活着就按存在处理，
        // 否则没有真实窗口号的窗口点一下只会提示「该窗口已关闭」。
        if WindowEnumerator.isSynthetic(windowID: item.windowID) { return true }
        return WindowEnumerator.containsWindow(id: item.windowID)
    }

    private func showStatus(_ key: String) {
        showLocalizedStatus(Localized.text(key))
    }

    private func showStatus(_ key: String, _ argument: String) {
        showLocalizedStatus(Localized.format(key, argument))
    }

    private func showLocalizedStatus(_ message: String) {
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
            showStatus("无法最小化")
            return
        }
        removeItem(at: index)
        positionPanel(rows: model.items.count, settings: model.settings)
        scheduleReconcile()
    }

    /// ⌃⌘W：只关窗口，绝不退出应用（要退出用 ⌘⌫）。
    private func closeWindowOnly(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let item = model.items[index]
        guard !item.isAppOnly else {
            showStatus("已无窗口")
            return
        }
        guard WindowActions.close(item) else {
            showStatus("无法关闭")
            return
        }
        removeItem(at: index)
        positionPanel(rows: model.items.count, settings: model.settings)
        scheduleReconcile()
    }

    private func closeWindow(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let item = model.items[index]
        // 不透明应用（拿不到辅助功能窗口）没有可点的关闭按钮；单窗口应用关掉唯一窗口也只剩空壳。
        // 这两种都直接退出应用，避免「第一次只关窗口、再按一次才退出」。
        // 窗口数必须用应用真实窗口数：面板里的条目可能因为「仅指示灯亮的窗口」呼出范围、
        // 不显示最小化/已隐藏/其它 Space 等显示偏好而被砍到只剩一条，
        // 那种情况关掉一条并不等于关掉应用的最后一个窗口。
        let windowCount = max(item.appWindowCount, allItems.filter { $0.pid == item.pid }.count)
        // 按应用分组时一行就代表整个应用，没有「当前窗口」可选，沿用整应用退出的行为。
        if item.isStateUnverified || model.settings.grouping == .app || windowCount <= 1 {
            quitApplication(item)
            return
        }
        guard WindowActions.close(item) else {
            showStatus("无法关闭")
            return
        }
        removeItem(at: index)
        positionPanel(rows: model.items.count, settings: model.settings)
        scheduleReconcile()
    }

    /// 退出整个应用：先发正常退出请求让应用自己保存状态，没响应再强制结束；
    /// 只有确认进程真的退出后才移除条目，避免列表空了、应用还在后台跑。
    private func quitApplication(_ item: WindowItem) {
        guard let app = item.app, !app.isTerminated else {
            showStatus("无法关闭")
            return
        }
        Task { [weak self] in
            app.terminate()
            try? await Task.sleep(for: .milliseconds(700))
            if !app.isTerminated { app.forceTerminate() }
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, self.panel.isVisible else { return }
            guard app.isTerminated else {
                self.showStatus("无法退出 %@", item.appName)
                return
            }
            self.allItems.removeAll { $0.pid == item.pid }
            let items = self.filteredItems(from: self.allItems)
            self.model.items = items
            self.model.selectedIndex = min(self.model.selectedIndex, max(items.count - 1, 0))
            self.assignQuickKeys()
            self.showStatus("已退出 %@", item.appName)
            self.positionPanel(rows: items.count, settings: self.model.settings)
            self.scheduleReconcile()
        }
    }

    /// ⌃⌘H：隐藏选中条目所属的整个应用，把它从列表里移除。
    private func hideApplication(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let item = model.items[index]
        Task { [weak self] in
            guard let self else { return }
            guard await WindowActions.hide(item) else {
                self.showStatus("无法隐藏")
                return
            }
            guard self.panel.isVisible else { return }
            self.showStatus("已隐藏 %@", item.appName)
            self.allItems.removeAll { $0.pid == item.pid }
            let items = self.filteredItems(from: self.allItems)
            self.model.items = items
            self.model.selectedIndex = min(self.model.selectedIndex, max(items.count - 1, 0))
            self.assignQuickKeys()
            self.positionPanel(rows: items.count, settings: self.model.settings)
            self.scheduleReconcile()
        }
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
    /// 正在输入关键词时，⌘Delete 先当作退格用，避免误关窗口。
    func quickCloseSelected() {
        guard panel.isVisible else { return }
        // 正在筛选时先退一步，不要直接把窗口关掉。
        if quickKeyFilterLetter != nil {
            clearQuickKeyFilter()
            return
        }
        if !model.query.isEmpty {
            deleteQueryCharacter()
            return
        }
        guard model.items.indices.contains(model.selectedIndex) else { return }
        let index = model.selectedIndex
        if model.items[index].isAppOnly {
            quitApplication(model.items[index])
        } else {
            closeWindow(at: index)
        }
    }

    // MARK: - 面板尺寸与位置

    private func positionPanel(rows: Int, settings: AppSettings) {
        // 跟随桌面焦点用呼出瞬间记下的屏幕；本程序激活后前台应用变了，现算会算错。
        let focusTarget = settings.panelScreenMode == .focusedScreen ? focusScreen : nil
        let screen = focusTarget ?? screenUnderMouse()
        let visible = screen.visibleFrame

        var width: CGFloat
        var height: CGFloat

        if rows == 0 {
            // 空状态（没有窗口 / 关键词无匹配）：里面是一段说明文字，不能按「一个条目」的高度算，
            // 否则图标和说明会被面板上下边缘裁掉。这里按两行正文的高度留出空间。
            let metrics = DisplayMetrics.resolve(settings)
            if settings.layout == .horizontal && settings.displayStyle == .icon {
                let bar = IconBarMetrics.resolve(settings)
                width = settings.iconCustomSizeEnabled
                    ? min(CGFloat(settings.iconCustomWidth), visible.width - 80)
                    : max(bar.idealWidth(count: 1), 340 * CGFloat(settings.displayScalePercent) / 100)
                height = max(bar.barHeight(iconSize: bar.iconSize(forWidth: width, count: 1)), 130)
            } else if settings.layout == .horizontal {
                let layout = metrics.thumbnailGrid(
                    count: 1,
                    maxWidth: visible.width * 0.8,
                    maxHeight: visible.height - DisplayMetrics.screenMargin,
                    verticalChrome: DisplayMetrics.footerChrome(for: settings)
                )
                width = layout.width
                height = max(layout.height, 150)
            } else {
                width = DisplayMetrics.verticalWidth(settings)
                height = DisplayMetrics.footerChrome(for: settings) + metrics.iconRowHeight * 2
            }
        } else if settings.layout == .horizontal && settings.displayStyle == .icon {
            // 横向图标条：宽度按数量自适应，超出屏幕时由视图缩小图标，不滚动。
            let bar = IconBarMetrics.resolve(settings)
            let count = max(rows, 1)
            // 自定义尺寸时宽度用用户给的值，否则按条目数量自适应。
            width = settings.iconCustomSizeEnabled
                ? min(CGFloat(settings.iconCustomWidth), visible.width - 80)
                : min(bar.idealWidth(count: count), visible.width - 80)
            let iconSize = bar.iconSize(forWidth: width, count: count)
            height = bar.barHeight(iconSize: iconSize)
        } else if settings.layout == .horizontal {
            // 横向缩略图：一行放不下自动换行，整体高度超出时再缩小卡片，始终在一个面板内放下。
            // 宽度最多占屏幕可见宽度的 80%，避免铺满整屏。
            let layout = DisplayMetrics(percent: settings.displayScalePercent).thumbnailGrid(
                count: rows,
                maxWidth: visible.width * 0.8,
                maxHeight: visible.height - DisplayMetrics.screenMargin,
                verticalChrome: DisplayMetrics.footerChrome(for: settings)
            )
            width = layout.width
            height = layout.height
        } else {
            // 纵向：高度随条目数量自适应，行高不足时在视图内等比缩小，不滚动。
            let metrics = DisplayMetrics.resolve(settings)
            let baseRowHeight = settings.displayStyle == .icon
                ? metrics.iconRowHeight
                : metrics.thumbnailRowHeight
            let desired = DisplayMetrics.footerChrome(for: settings) + CGFloat(max(rows, 1)) * baseRowHeight
            width = DisplayMetrics.verticalWidth(settings)
            height = desired
        }

        width = min(width, visible.width - DisplayMetrics.screenMargin)
        height = min(height, visible.height - DisplayMetrics.screenMargin)

        // 面板已经在屏幕上时（关闭 / 最小化一条之后的重排），只改尺寸、钉住顶边：
        // 否则每次都按屏幕中心重新摆，剩下的条目会整体位移，指针下的目标被悄悄挪走。
        // 但首次排版用的是缓存条目数，枚举结果回来时尺寸会变，这时必须重新居中。
        if panel.isVisible && sessionOriginLocked {
            let current = panel.frame
            let union = NSScreen.screens.reduce(CGRect.null) { $0.union($1.visibleFrame) }
            var origin = CGPoint(x: current.minX, y: current.maxY - height)
            origin.x = min(max(origin.x, union.minX), max(union.maxX - width, union.minX))
            origin.y = min(max(origin.y, union.minY), max(union.maxY - height, union.minY))
            panel.setFrame(NSRect(origin: origin, size: CGSize(width: width, height: height)), display: true)
            return
        }

        // 出现位置：跟随鼠标所在屏幕、跟随焦点窗口所在屏幕，或回到上次拖动的位置。
        var target = screen
        var centerX = visible.midX
        var centerY = visible.midY
        switch settings.panelScreenMode {
        case .mouse, .focusedScreen:
            // 目标屏幕已经在上面选好，居中摆放即可。
            break
        case .lastPosition:
            if let stored = PanelPosition.center(for: settings.layout) {
                centerX = stored.x
                centerY = stored.y
                target = NSScreen.screens.first {
                    $0.visibleFrame.contains(CGPoint(x: stored.x, y: stored.y))
                } ?? screen
            }
        }
        let area = target.visibleFrame
        if width < area.width {
            centerX = min(max(centerX, area.minX + width / 2), area.maxX - width / 2)
        } else {
            centerX = area.midX
        }
        if height < area.height {
            centerY = min(max(centerY, area.minY + height / 2), area.maxY - height / 2)
        } else {
            centerY = area.midY
        }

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
    /// 本次会话是否真的拖动过面板：只有拖动过才在收起时写入位置记忆。
    private var didDragPanel = false
    /// 当前指示线所在的屏幕，跨屏拖动时用来判断是否需要重建覆盖窗。
    private var draggingScreenID: Int?
    /// 上一帧的吸附状态：从「未贴合」变成「贴合辅助线」时给一次触感反馈。
    private var dragSnappedX = false
    private var dragSnappedY = false
    private let guideOverlay = PanelGuideOverlay()

    private func screenID(of screen: NSScreen) -> Int {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
    }

    private func screenContaining(_ point: CGPoint) -> NSScreen {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
            ?? panel.screen
            ?? screenUnderMouse()
    }

    /// 按住面板拖动：只移动窗口，拖动期间显示屏幕中心的虚线指示线。
    /// 允许跨显示器拖动：拖动范围按所有屏幕的并集限制，吸附与指示线跟随鼠标所在屏幕。
    func dragPanel() {
        guard panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        if let startMouse = dragStartMouse, let startOrigin = dragStartOrigin {
            if mouse != startMouse { didDragPanel = true }
            var origin = CGPoint(
                x: startOrigin.x + mouse.x - startMouse.x,
                y: startOrigin.y + mouse.y - startMouse.y
            )
            let targetScreen = screenContaining(mouse)
            let visible = targetScreen.visibleFrame
            let size = panel.frame.size

            // 靠近当前屏幕中心 8pt 内吸附，再由指示线变亮做反馈。
            let snapTolerance: CGFloat = 8
            let centerX = origin.x + size.width / 2
            let centerY = origin.y + size.height / 2
            let snapsX = abs(centerX - visible.midX) <= snapTolerance
            let snapsY = abs(centerY - visible.midY) <= snapTolerance
            if snapsX { origin.x = visible.midX - size.width / 2 }
            if snapsY { origin.y = visible.midY - size.height / 2 }

            // 只在所有屏幕的并集范围内限制，跨显示器时不会被夹回原屏幕。
            let union = NSScreen.screens.reduce(CGRect.null) { $0.union($1.visibleFrame) }
            origin.x = min(max(origin.x, union.minX), max(union.maxX - size.width, union.minX))
            origin.y = min(max(origin.y, union.minY), max(union.maxY - size.height, union.minY))
            panel.setFrameOrigin(origin)

            // 刚贴到中线时给一次触感，和滚动走一格的反馈一致。
            if (snapsX && !dragSnappedX) || (snapsY && !dragSnappedY),
               SettingsStore.shared.settings.scrollHapticFeedback {
                HapticFeedback.step()
            }
            dragSnappedX = snapsX
            dragSnappedY = snapsY

            // 跨屏时把指示线换到鼠标所在的屏幕。
            if draggingScreenID != screenID(of: targetScreen) {
                draggingScreenID = screenID(of: targetScreen)
                guideOverlay.show(on: targetScreen)
            }
            guideOverlay.setSnapped(x: snapsX, y: snapsY)
        } else {
            dragStartMouse = mouse
            dragStartOrigin = panel.frame.origin
            let targetScreen = screenContaining(mouse)
            draggingScreenID = screenID(of: targetScreen)
            guideOverlay.show(on: targetScreen)
        }
    }

    func endPanelDrag() {
        dragStartMouse = nil
        dragStartOrigin = nil
        draggingScreenID = nil
        dragSnappedX = false
        dragSnappedY = false
        guideOverlay.hide()
        keepPanelOnScreen()
    }

    /// 松手后如果面板大部分落在屏幕之外（例如拖到显示器之间的空档），把它收回最近的屏幕。
    private func keepPanelOnScreen() {
        guard panel.isVisible else { return }
        let frame = panel.frame
        let panelArea = max(frame.width * frame.height, 1)
        let visiblePart = NSScreen.screens.map { screen -> (NSScreen, CGFloat) in
            let overlap = screen.visibleFrame.intersection(frame)
            return (screen, overlap.isNull ? 0 : overlap.width * overlap.height)
        }
        guard let best = visiblePart.max(by: { $0.1 < $1.1 }) else { return }
        guard best.1 / panelArea < 0.6 else { return }

        let area = best.0.visibleFrame
        let origin = CGPoint(
            x: min(max(frame.minX, area.minX), max(area.maxX - frame.width, area.minX)),
            y: min(max(frame.minY, area.minY), max(area.maxY - frame.height, area.minY))
        )
        panel.setFrameOrigin(origin)
    }

    /// 拖动过面板后，收起时记住面板中心（全局坐标），「位置记忆」下次直接回到这里。
    private func rememberPanelCenter() {
        guard panel.isVisible else { return }
        let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        PanelPosition.setCenter(center, for: model.settings.layout)
    }

    /// 当前焦点窗口所在的屏幕：多显示器时让面板出现在正在使用的那块屏上。
    /// 先看 WindowServer 里该应用最前面的上屏窗口（本地查询、很快），
    /// 再看 AX 焦点窗口，都拿不到（或窗口横跨多屏，例如 Finder 桌面）时用系统认定的焦点屏兜底。
    private func screenOfFocusedWindow() -> NSScreen? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return NSScreen.main
        }
        let pid = app.processIdentifier

        if let frame = frontWindowFrame(of: pid), let screen = dominantScreen(for: frame) {
            return screen
        }
        let element = AXUIElementCreateApplication(pid)
        if let window = AXBridge.element(element, kAXFocusedWindowAttribute as CFString),
           let frame = AXBridge.frame(of: window),
           let screen = dominantScreen(for: frame) {
            return screen
        }
        return NSScreen.main ?? screenUnderMouse()
    }

    /// 该应用在 WindowServer 里最前面的上屏窗口（不含桌面元素）。
    private func frontWindowFrame(of pid: pid_t) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        // CGWindowList 是前后顺序：第一个命中该应用的窗口就是它最前面的窗口。
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width >= 80, frame.height >= 40 else { continue }
            return frame
        }
        return nil
    }

    /// 窗口重心所在的屏幕：与它重叠面积最大、且占窗口面积六成以上的那块屏。
    /// 横跨多块屏幕的窗口（桌面、全屏铺满）没有重心可言，返回 nil 交给上层兜底。
    private func dominantScreen(for windowFrame: CGRect) -> NSScreen? {
        guard let primary = NSScreen.screens.first else { return nil }
        let area = windowFrame.width * windowFrame.height
        guard area > 0 else { return nil }
        var best: (screen: NSScreen, ratio: CGFloat)?
        for screen in NSScreen.screens {
            let frame = screen.frame
            // AX 与 WindowServer 用左上角原点，NSScreen 用左下角原点，换算后再求交集。
            let flipped = CGRect(
                x: frame.minX,
                y: primary.frame.height - frame.maxY,
                width: frame.width,
                height: frame.height
            )
            let overlap = flipped.intersection(windowFrame)
            guard !overlap.isNull else { continue }
            let ratio = overlap.width * overlap.height / area
            if ratio > (best?.ratio ?? 0) {
                best = (screen, ratio)
            }
        }
        guard let best, best.ratio >= 0.6 else { return nil }
        return best.screen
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
        // 事件点击不可用（Carbon 降级）时靠本地监听处理面板按键；
        // 事件点击可用时按键在点击层就被吞掉并转给 handlePanelKey，不会走到这里。
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            let handled = self.handlePanelKey(
                keyCode: event.keyCode,
                characters: event.charactersIgnoringModifiers,
                modifierFlags: event.modifierFlags
            )
            return handled ? nil : event
        }
    }

    /// 处理面板内的按键。返回 false 表示这条按键不归面板管、要交回系统。
    @discardableResult
    func handlePanelKey(
        keyCode: UInt16,
        characters: String?,
        modifierFlags: NSEvent.ModifierFlags
    ) -> Bool {
        guard panel.isVisible else { return false }

        // 面板显示时按 ⌘, 直接切到偏好设置。
        // 呼出用的修饰键（⌥Tab 时是 ⌥）会一直按着，判定时忽略 ⌥，否则 ⌥Tab 用户的窗口操作全部失效。
        let commandFlags = modifierFlags.intersection([.command, .control])
        if keyCode == 43, commandFlags == .command {
            hidePanel()
            showSettings()
            return true
        }

        // ⌃⌘W / ⌃⌘M / ⌃⌘H：对当前选中条目关闭窗口、最小化窗口、隐藏整个应用。
        // 不用单纯的 ⌘W/⌘M/⌘H：呼出后 ⌘ 一直按着，字母直达和搜索输入都会被它抢走。
        if model.settings.panelWindowActionsEnabled, commandFlags == [.command, .control] {
            switch keyCode {
            case 13: // W
                closeWindowOnly(at: model.selectedIndex)
                return true
            case 46: // M
                minimize(at: model.selectedIndex)
                return true
            case 4: // H
                hideApplication(at: model.selectedIndex)
                return true
            default:
                break
            }
        }

        switch keyCode {        case 53: // Esc
            if quickKeyFilterLetter != nil {
                clearQuickKeyFilter()
            } else if !model.query.isEmpty {
                clearQuery()
            } else {
                cancel()
            }
            return true
        case 36, 76: // Return / Enter
            commitSelection()
            return true
        case 51, 117: // Delete / Forward Delete
            // 有筛选时先回退一步：字母筛选 → 关键词 → 都不存在才做 ⌘Delete 快速关闭，
            // 否则刚筛完想退一步就会误关掉选中的窗口。
            if quickKeyFilterLetter != nil {
                clearQuickKeyFilter()
            } else if !model.query.isEmpty {
                deleteQueryCharacter()
            } else if model.settings.quickCloseEnabled,
                      modifierFlags.intersection([.command, .control]) == .command {
                quickCloseSelected()
            }
            return true
        case 123, 126: // ← / ↑
            model.move(by: -1)
            return true
        case 124, 125: // → / ↓
            model.move(by: 1)
            return true
        case 48: // Tab
            model.move(by: modifierFlags.contains(.shift) ? -1 : 1)
            return true
        default:
            // 输入已关闭：字母与数字都不再处理，只保留方向键 / Tab / Return 等导航键。
            if model.settings.inputMode == .off {
                return true
            }

            // 字母直达：唯一候选直接切换；多个候选先收窄，松开 ⌘ 或按 Return 才进入。
            if model.settings.inputMode == .quickKey {
                guard let key = characters?.lowercased().first else { return true }
                // 二级候选已经换成数字：直接按键打开对应窗口。
                if quickKeyFilterLetter != nil, key.isNumber,
                   let index = model.items.firstIndex(where: { model.quickKeys[$0.id] == String(key) }) {
                    model.activate(index)
                    return true
                }
                previewQuickKey(String(key))
                return true
            }

            // 直接输入即过滤：呼出后 ⌘ 往往还按着，所以只排除 ⌥ / ⌃，
            // ⌘ 与 ⇧ 下的可打印字符都当作关键词输入。
            let blockedModifiers = modifierFlags.intersection([.option, .control])
            if blockedModifiers.isEmpty,
               let characters,
               !characters.isEmpty,
               characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                appendQuery(characters)
                return true
            }
            return false
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
