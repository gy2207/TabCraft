import AppKit
import Darwin
import Observation

/// 运行状态采样：运行时长、常驻内存、进程 CPU 占用。
/// 每秒采样一次，供设置页底部展示。
@Observable
@MainActor
final class RuntimeStats {
    static let shared = RuntimeStats()

    private(set) var uptime: TimeInterval = 0
    private(set) var memoryBytes: UInt64 = 0
    /// 单核百分比：0 表示空闲，100 表示占满一个核心。
    private(set) var cpuPercent: Double = 0

    private let startedAt = Date()
    private var lastThreadTimes: (user: UInt64, system: UInt64, at: Date)?
    private var timer: Timer?

    private init() {}

    var uptimeText: String {
        let total = Int(uptime)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    var memoryText: String {
        ByteCountFormatter.string(fromByteCount: Int64(memoryBytes), countStyle: .memory)
    }

    var cpuText: String {
        String(format: "%.1f%%", cpuPercent)
    }

    /// 只在设置窗口可见时开启采样，避免后台无谓唤醒。
    func start() {
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        cpuPercent = 0
        // 保留上一次采样时间，菜单栏再次打开时可以继续算出平均占用。
    }

    /// 菜单打开等需要即时数值的场景：立刻采样一次，不依赖定时器。
    func refreshNow() {
        sample()
    }

    /// 让统计随 App 启动就初始化，运行时长从启动算起。
    func prime() {}

    private func sample() {
        uptime = Date().timeIntervalSince(startedAt)
        memoryBytes = Self.residentMemory()

        guard let times = Self.threadTimes() else { return }
        let now = Date()
        if let last = lastThreadTimes {
            let elapsed = now.timeIntervalSince(last.at)
            // 线程退出会让累计时间变小（只统计存活线程），这时直接重置基线，
            // 否则无符号相减会回绕成天文数字。
            if elapsed > 0, times.user >= last.user, times.system >= last.system {
                let userDelta = Double(times.user - last.user) / 1_000_000
                let systemDelta = Double(times.system - last.system) / 1_000_000
                let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
                cpuPercent = min(max(0, (userDelta + systemDelta) / elapsed * 100), cores * 100)
            } else {
                cpuPercent = 0
            }
        }
        lastThreadTimes = (times.user, times.system, now)
    }

    private static func residentMemory() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.resident_size : 0
    }

    private static func threadTimes() -> (user: UInt64, system: UInt64)? {
        var info = task_thread_times_info()
        var count = mach_msg_type_number_t(MemoryLayout<task_thread_times_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_THREAD_TIMES_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = UInt64(info.user_time.seconds) * 1_000_000 + UInt64(info.user_time.microseconds)
        let system = UInt64(info.system_time.seconds) * 1_000_000 + UInt64(info.system_time.microseconds)
        return (user, system)
    }
}
