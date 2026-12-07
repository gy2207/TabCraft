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

        if let element = item.axElement {
            AXBridge.setBool(element, kAXMinimizedAttribute as CFString, false)
        }

        item.app?.activate(options: [.activateAllWindows])

        if let element = item.axElement {
            AXBridge.setBool(element, kAXMainAttribute as CFString, true)
            AXBridge.setBool(element, kAXFocusedAttribute as CFString, true)
            AXBridge.raise(element)
        }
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
