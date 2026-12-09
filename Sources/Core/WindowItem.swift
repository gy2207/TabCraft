import AppKit
import ApplicationServices

struct WindowItem: Identifiable {
    let id: String
    let windowID: CGWindowID
    let pid: pid_t
    let title: String
    let appName: String
    let appIcon: NSImage?
    let frame: CGRect
    let isOnScreen: Bool
    let isMinimized: Bool
    let axElement: AXUIElement?
    let app: NSRunningApplication?
    /// 应用级条目：应用仍在运行，但已经没有任何窗口（例如 ⌘W 关闭了最后一个窗口）。
    var isAppOnly: Bool = false

    var displayTitle: String {
        title.isEmpty ? appName : title
    }

    /// 仍留在桌面上的窗口：没有被 ⌘M 最小化，所属应用也没有被 ⌘H 隐藏。
    /// 应用级条目没有窗口，不参与前台指示灯。
    var isOpenOnDesktop: Bool {
        !isAppOnly && !isMinimized && !(app?.isHidden ?? false)
    }
}
