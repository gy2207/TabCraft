import AppKit

/// 触控板触感反馈：滚动走一格时触发，设置页的「测试」按钮复用同一条路径。
enum HapticFeedback {
    /// 轻触一下。必须回到主队列执行：在事件点击回调里直接调用会被系统丢掉，用户感受不到。
    static func step() {
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }
}
