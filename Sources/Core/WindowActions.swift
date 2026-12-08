import AppKit
import ApplicationServices

@MainActor
enum WindowActions {
    static func activate(_ item: WindowItem) {
        // 本程序窗口：直接按窗口号把对应窗口提到最前。
        if item.pid == getpid() {
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.windowNumber == Int(item.windowID) }) {
                window.makeKeyAndOrderFront(nil)
                return
            }
        }

        guard let app = item.app else { return }

        switch AppCompatibility.activationStrategy(hasAXElement: item.axElement != nil) {
        case .accessibility:
            guard let element = item.axElement else { return }
            AXBridge.setBool(element, kAXMinimizedAttribute as CFString, false)
            app.unhide()
            app.activate(options: [.activateAllWindows])
            AXBridge.setBool(element, kAXMainAttribute as CFString, true)
            AXBridge.setBool(element, kAXFocusedAttribute as CFString, true)
            AXBridge.raise(element)

        case .dockItem:
            // 拿不到 AX 窗口的应用（如微信）：unhide 后模拟点击 Dock 图标，
            // 由 Dock 完成最小化恢复与跨 Space / 跨显示器切换，与用户点击 Dock 行为一致。
            app.unhide()
            app.activate(options: [.activateAllWindows])
            _ = pressDockItem(for: app)
        }
    }

    /// 通过 Dock 的辅助功能项模拟点击应用图标，用于没有 AX 窗口的应用。
    private static func pressDockItem(for app: NSRunningApplication) -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return false
        }

        let dockApp = AXUIElementCreateApplication(dock.processIdentifier)
        let targetPath = app.bundleURL?.standardizedFileURL.path
        let targetName = app.localizedName

        var queue = AXBridge.elements(dockApp, kAXChildrenAttribute as CFString)
        var visited = 0
        while !queue.isEmpty, visited < 2000 {
            visited += 1
            let element = queue.removeFirst()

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

    static func minimize(_ item: WindowItem) {
        guard let element = item.axElement else { return }
        AXBridge.setBool(element, kAXMinimizedAttribute as CFString, true)
    }

    static func close(_ item: WindowItem) {
        guard let element = item.axElement,
              let closeButton = AXBridge.element(element, kAXCloseButtonAttribute as CFString) else { return }
        AXBridge.press(closeButton)
    }
}
