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
    /// 状态不可判定：拿不到辅助功能记录的不透明应用（微信、Telegram 等），
    /// 窗口离屏时无法区分它是最小化还是停在其它的桌面，此时不显示「最小化 / 其它空间」标签。
    var isStateUnverified: Bool = false
    /// 该应用真实拥有的窗口总数，不受「显示最小化窗口 / 已隐藏的应用窗口 / 其它 Space」
    /// 这些显示偏好与呼出范围影响。⌘⌫ 判断「是不是单窗口应用」必须用它，
    /// 否则用第二快捷键（仅指示灯亮的窗口）呼出时，多窗口应用会只剩一条，
    /// 被误判成单窗口应用而整个退出。
    var appWindowCount: Int = 0

    var displayTitle: String {
        title.isEmpty ? appName : title
    }

    /// 仍留在桌面上的窗口：没有被 ⌘M 最小化，所属应用也没有被 ⌘H 隐藏。
    /// 应用级条目没有窗口，不参与前台指示灯；状态不可判定的窗口也不点亮，避免把最小化的窗口标成没最小化。
    var isOpenOnDesktop: Bool {
        !isAppOnly && !isStateUnverified && !isMinimized && !(app?.isHidden ?? false)
    }
}
