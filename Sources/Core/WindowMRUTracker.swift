import Foundation

/// 窗口级最近使用排行：只记录「pid|标题」，窗口重建后仍能对上。
/// 记录点有两处——切换成功时、下次呼出面板时（把当时的焦点窗口记为最近）。
final class WindowMRUTracker {
    static let shared = WindowMRUTracker()

    private let defaultsKey = "WindowSwitcher.WindowMRU.v1"
    private let capacity = 80
    private var order: [String] = []

    init() {
        order = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
    }

    private static func key(pid: pid_t, title: String) -> String {
        "\(pid)|\(title)"
    }

    func note(pid: pid_t, title: String) {
        guard !title.isEmpty else { return }
        let key = Self.key(pid: pid, title: title)
        order.removeAll { $0 == key }
        order.insert(key, at: 0)
        if order.count > capacity {
            order.removeLast(order.count - capacity)
        }
        UserDefaults.standard.set(order, forKey: defaultsKey)
    }

    /// 没记录过的窗口返回 Int.max，排序时保持原有相对顺序。
    func rank(pid: pid_t, title: String) -> Int {
        order.firstIndex(of: Self.key(pid: pid, title: title)) ?? Int.max
    }
}
