import SwiftUI
import Observation

@Observable
final class SwitcherModel {
    var items: [WindowItem] = []
    var selectedIndex: Int = 0
    /// 本次呼出实际按下的快捷键，用于面板右下角实时显示。
    var activeHotkeyLabel: String = ""
    var thumbnails: [String: NSImage] = [:]
    var settings = AppSettings()
    var isLoading = true
    /// 加载超过一小段时间才显示转圈，避免快速完成时闪烁。
    var showsLoadingSpinner = false
    /// 面板内的临时状态提示（例如切换失败）。
    var statusMessage: String?
    /// 输入即过滤的关键词，空串表示不过滤。
    var query: String = ""
    /// 字母直达模式下每个条目的字母（item.id → 字母）。
    var quickKeys: [String: String] = [:]

    /// 最近一次悬停位置，用于区分指针真实移动与视图重建导致的重复 hover。
    private var lastHoverPoint: CGPoint?
    /// 键盘导航后暂时忽略鼠标位置，直到指针再次真实移动。
    private var keyboardNavigated = false

    var onActivate: ((Int) -> Void)?
    var onMinimize: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    /// 纵向排列下拖动面板：进行中与结束。
    var onPanelDrag: (() -> Void)?
    var onPanelDragEnd: (() -> Void)?

    func dragPanel() {
        onPanelDrag?()
    }

    func endPanelDrag() {
        onPanelDragEnd?()
    }

    var selectedID: String? {
        items.indices.contains(selectedIndex) ? items[selectedIndex].id : nil
    }

    func move(by delta: Int) {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + items.count) % items.count
        keyboardNavigated = true
    }

    /// 触控板滚动用：到头就停，不绕回另一端，避免一路滑下去又从最上面开始。
    func moveClamped(by delta: Int) {
        guard !items.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), items.count - 1)
        keyboardNavigated = true
    }

    /// 悬停选中：只在指针真实移动（或首次进入）时生效。
    /// 缩略图加载、列表刷新都会重建条目视图，若只看 hover 状态会把焦点从键盘选择抢回鼠标位置。
    func hoverSelect(_ index: Int, at point: CGPoint) {
        // 3pt 死区：键盘选中后鼠标轻微抖动不至于把焦点抢回去。
        let moved = lastHoverPoint.map { hypot($0.x - point.x, $0.y - point.y) > 3 } ?? true
        lastHoverPoint = point
        guard !keyboardNavigated || moved else { return }
        keyboardNavigated = false
        select(index)
    }

    func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        selectedIndex = index
    }

    /// 键盘已经定位好选中项时调用：列表收窄会触发一堆 hover，
    /// 在指针真正移动之前不允许鼠标把选中项抢走。
    func holdKeyboardSelection() {
        keyboardNavigated = true
    }

    func activate(_ index: Int) {
        guard items.indices.contains(index) else { return }
        selectedIndex = index
        onActivate?(index)
    }

    func minimize(_ index: Int) {
        guard items.indices.contains(index) else { return }
        onMinimize?(index)
    }

    func close(_ index: Int) {
        guard items.indices.contains(index) else { return }
        onClose?(index)
    }

    func removeItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
        if items.isEmpty {
            selectedIndex = 0
        } else {
            selectedIndex = min(selectedIndex, items.count - 1)
        }
    }
}
