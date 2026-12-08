import Foundation
import CoreGraphics

/// 应用窗口能力分类。按运行时能力自动探测，不按 Bundle ID 硬编码，
/// 后续出现的同类应用会自动套用相同策略。
enum AppWindowCapability: Equatable {
    /// 辅助功能能映射到真实窗口：以 AX 为权威来源。
    case accessibility
    /// 拿不到辅助功能窗口（如微信）：只能依赖 ScreenCaptureKit 枚举。
    case screenCaptureOnly

    init(hasMappedAXWindow: Bool) {
        self = hasMappedAXWindow ? .accessibility : .screenCaptureOnly
    }
}

/// 集中放置「特殊应用」的通用处理规则。
/// 目前归纳为两类，新增同类应用无需再改代码：
/// 1. AX 可信型：AX 能映射真实窗口，离屏且不在 AX 中的窗口视为隐藏辅助窗口。
/// 2. 不透明型：拿不到 AX 窗口，合并同名的离屏幽灵窗口，激活时走 Dock 点击。
enum AppCompatibility {
    enum ActivationStrategy: Equatable {
        /// 有 AX 窗口句柄：精确取消最小化、聚焦并提升窗口。
        case accessibility
        /// 无 AX 窗口句柄（如微信）：模拟点击 Dock 图标。
        case dockItem
    }

    /// 同名幽灵窗口合并所需的轻量描述，便于独立单测。
    struct CompatibleWindow: Equatable {
        let id: String
        let title: String
        let isOnScreen: Bool
        let hasAXElement: Bool
        let area: CGFloat
    }

    static func activationStrategy(hasAXElement: Bool) -> ActivationStrategy {
        hasAXElement ? .accessibility : .dockItem
    }

    /// 是否为隐藏的辅助窗口：AX 可信应用中，离屏且不在 AX 列表里的窗口。
    static func isHiddenAuxiliaryWindow(
        capability: AppWindowCapability,
        hasAXRecord: Bool,
        isOnScreen: Bool
    ) -> Bool {
        capability == .accessibility && !hasAXRecord && !isOnScreen
    }

    /// 是否需要合并同名的幽灵窗口；仅适用于拿不到 AX 窗口的应用。
    static func mergesSameTitleGhosts(capability: AppWindowCapability) -> Bool {
        capability == .screenCaptureOnly
    }

    /// 无标题窗口是否值得展示：必须有 AX 记录、位于普通层，且是标准窗口或对话框。
    /// 用于过滤工具面板 / 浮层，同时保留像 muda 这类没有标题的正常窗口。
    static func keepsUntitledWindow(hasAXRecord: Bool, subrole: String?, windowLayer: Int) -> Bool {
        guard hasAXRecord, windowLayer == 0 else { return false }
        return subrole == "AXStandardWindow" || subrole == "AXDialog"
    }

    /// 返回需要丢弃的同名幽灵窗口 ID。
    /// 只处理没有 AX 元素、标题非空的窗口；同一标题下：
    /// - 存在上屏窗口时，丢弃所有离屏窗口；
    /// - 全部离屏时，只保留面积最大的一个。
    static func ghostWindowIDsToDrop(_ windows: [CompatibleWindow]) -> Set<String> {
        var groups: [String: [CompatibleWindow]] = [:]
        for window in windows where !window.hasAXElement {
            let title = window.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            groups[title, default: []].append(window)
        }

        var drop = Set<String>()
        for (_, group) in groups where group.count > 1 {
            let onscreen = group.filter { $0.isOnScreen }
            if onscreen.isEmpty {
                if let keep = group.max(by: { $0.area < $1.area }) {
                    drop.formUnion(group.filter { $0.id != keep.id }.map { $0.id })
                }
            } else {
                drop.formUnion(group.filter { !$0.isOnScreen }.map { $0.id })
            }
        }
        return drop
    }
}
