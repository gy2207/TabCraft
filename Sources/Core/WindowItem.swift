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

    var displayTitle: String {
        title.isEmpty ? appName : title
    }
}
