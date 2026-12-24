import AppKit

final class AppMRUTracker {
    static let shared = AppMRUTracker()

    private(set) var order: [pid_t] = []
    private var observer: NSObjectProtocol?

    private init() {}

    func start() {
        if let frontmost = NSWorkspace.shared.frontmostApplication {
            order = [frontmost.processIdentifier]
        }

        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.note(pid: application.processIdentifier)
        }
    }

    /// 主动记账：切换成功后立即生效，不必等系统激活通知——快速连切时通知会晚一拍。
    func note(pid: pid_t) {
        guard pid != getpid() else { return }
        order.removeAll { $0 == pid }
        order.insert(pid, at: 0)
        if order.count > 80 {
            order.removeLast()
        }
    }

    func rank(of pid: pid_t) -> Int {
        order.firstIndex(of: pid) ?? Int.max
    }
}
