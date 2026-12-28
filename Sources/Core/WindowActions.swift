import AppKit
import ApplicationServices

@MainActor
enum WindowActions {
    /// 每次切换的代号：快速连切时，旧的「补激活」任务必须作废，
    /// 否则它会在下一次切换之后把焦点抢回上一个目标，看起来像切不过去。
    private static var activationGeneration = 0

    /// 激活成功返回 true；找不到目标窗口 / 应用已退出等同步失败返回 false，供调用方提示用户。
    @discardableResult
    static func activate(_ item: WindowItem) -> Bool {
        activationGeneration += 1
        let generation = activationGeneration
        // 本程序窗口：直接按窗口号把对应窗口提到最前。
        if item.pid == getpid() {
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.windowNumber == Int(item.windowID) }) {
                window.makeKeyAndOrderFront(nil)
                return true
            }
            return false
        }

        guard let app = item.app else { return false }

        app.unhide()

        // 枚举时没拿到 AX 句柄的窗口（多个应用并发查询超时、窗口刚创建）激活前再解析一次，
        // 否则这类条目只能退回点击 Dock，切换结果会变成应用最前面的窗口而不是选中的那一个。
        let element = item.axElement ?? resolveWindow(for: item)

        switch AppCompatibility.activationStrategy(hasAXElement: element != nil) {
        case .accessibility:
            guard let element else { return false }
            // 先恢复最小化窗口，否则后续设置焦点会被系统忽略。
            AXBridge.setBool(element, kAXMinimizedAttribute as CFString, false)
            app.activate()
            focus(element, on: app)
            verifyLater(app: app, element: element, generation: generation)
            return true

        case .dockItem:
            // 拿不到 AX 窗口的应用（如微信）：unhide 后模拟点击 Dock 图标，
            // 由 Dock 完成最小化恢复与跨 Space / 跨显示器切换，与用户点击 Dock 行为一致。
            app.activate()
            var succeeded = pressDockItem(for: app)
            var fallbackElement: AXUIElement?
            if !succeeded, let window = resolveWindow(for: item) {
                focus(window, on: app)
                fallbackElement = window
                succeeded = true
            }
            verifyLater(app: app, element: fallbackElement, generation: generation)
            return succeeded
        }
    }

    /// 激活由系统异步完成：稍后再确认前台应用与焦点窗口，
    /// 避免切换后焦点仍停留在切换器或上一个应用上。
    /// 只补一次、且必须是最近一次切换，防止快速连切时互相打架。
    private static func verifyLater(app: NSRunningApplication, element: AXUIElement?, generation: Int) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            guard generation == activationGeneration else { return }
            ensureFrontmost(app)
            if let element {
                focus(element, on: app)
            }
        }
    }

    /// 按 WindowServer 窗口号或唯一标题，从应用当前的 AX 窗口列表里找回目标窗口。
    private static func resolveWindow(for item: WindowItem) -> AXUIElement? {
        guard let app = item.app else { return nil }
        let result = AXBridge.windowsWithStatus(of: app.processIdentifier)
        guard result.succeeded else { return nil }

        if let matched = result.windows.first(where: { AXBridge.windowID(of: $0) == item.windowID }) {
            return matched
        }

        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let titled = result.windows.filter {
            (AXBridge.string($0, kAXTitleAttribute as CFString) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines) == title
        }
        return titled.count == 1 ? titled[0] : nil
    }

    /// 把焦点交给指定窗口：优先设置应用级焦点窗口，再补主窗口 / 焦点 / 置顶。
    private static func focus(_ window: AXUIElement, on app: NSRunningApplication) {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, window)
        AXBridge.setBool(window, kAXMainAttribute as CFString, true)
        AXBridge.setBool(window, kAXFocusedAttribute as CFString, true)
        AXBridge.raise(window)
    }

    /// 系统有时会忽略第一次激活请求，这里补一次，确保目标应用真的到前台。
    /// 不使用 activateAllWindows：它会把应用最近使用的窗口提到前面，覆盖刚设置的焦点窗口。
    private static func ensureFrontmost(_ app: NSRunningApplication) {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier else { return }
        app.unhide()
        app.activate()
    }

    /// 通过 Dock 的辅助功能项模拟点击应用图标，用于没有 AX 窗口的应用。
    private static func pressDockItem(for app: NSRunningApplication) -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return false
        }

        let dockApp = AXUIElementCreateApplication(dock.processIdentifier)
        // Dock 无响应时不要把切换卡住：用与窗口查询一致的短超时。
        AXUIElementSetMessagingTimeout(dockApp, 0.5)
        let targetPath = app.bundleURL?.standardizedFileURL.path
        let targetName = app.localizedName

        var queue = AXBridge.elements(dockApp, kAXChildrenAttribute as CFString)
        var next = 0
        // 按下标推进而不是不断 removeFirst：Dock 的 AX 树节点很多，移除会反复搬移数组。
        while next < queue.count, next < 2000 {
            let element = queue[next]
            next += 1

            if AXBridge.string(element, kAXSubroleAttribute as CFString) == "AXApplicationDockItem" {
                let title = AXBridge.string(element, kAXTitleAttribute as CFString)
                let url = AXBridge.attribute(element, "AXURL" as CFString) as? NSURL
                if let targetPath, let path = url?.path, path == targetPath {
                    AXBridge.press(element)
                    return true
                }
                if let targetName, title == targetName {
                    AXBridge.press(element)
                    return true
                }
            }

            queue.append(contentsOf: AXBridge.elements(element, kAXChildrenAttribute as CFString))
        }
        return false
    }

    @discardableResult
    static func minimize(_ item: WindowItem) -> Bool {
        guard let element = item.axElement ?? resolveWindow(for: item) else { return false }
        AXBridge.setBool(element, kAXMinimizedAttribute as CFString, true)
        return true
    }

    /// 隐藏整个应用（等同 ⌘H），失败返回 false。
    @discardableResult
    static func hide(_ item: WindowItem) async -> Bool {
        guard let app = item.app, !app.isTerminated else { return false }
        if app.hide() { return true }
        // Electron 等应用对 hide() 返回 false，但请求其实已经生效，
        // 等一拍再读 isHidden 兜底确认，避免把成功的操作报成失败。
        try? await Task.sleep(for: .milliseconds(150))
        return app.isHidden
    }

    /// 关闭成功返回 true；拿不到窗口或关闭按钮时返回 false，调用方据此保留条目并提示。
    @discardableResult
    static func close(_ item: WindowItem) -> Bool {
        guard let element = item.axElement ?? resolveWindow(for: item),
              let closeButton = AXBridge.element(element, kAXCloseButtonAttribute as CFString) else {
            return false
        }
        AXBridge.press(closeButton)
        return true
    }
}
