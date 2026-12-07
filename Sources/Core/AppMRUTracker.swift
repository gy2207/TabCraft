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
            let pid = application.processIdentifier
            guard pid != getpid() else { return }
            self?.order.removeAll { $0 == pid }
            self?.order.insert(pid, at: 0)
            if self?.order.count ?? 0 > 80 {
                self?.order.removeLast()
            }
        }
    }

    func rank(of pid: pid_t) -> Int {
        order.firstIndex(of: pid) ?? Int.max
    }
}
