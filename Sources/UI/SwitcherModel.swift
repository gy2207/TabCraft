import SwiftUI
import Observation

@Observable
final class SwitcherModel {
    var items: [WindowItem] = []
    var selectedIndex: Int = 0
    var thumbnails: [String: NSImage] = [:]
    var settings = AppSettings()
    var isLoading = true
    /// 加载超过一小段时间才显示转圈，避免快速完成时闪烁。
    var showsLoadingSpinner = false

    var onActivate: ((Int) -> Void)?
    var onMinimize: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onCancel: (() -> Void)?

    var selectedID: String? {
        items.indices.contains(selectedIndex) ? items[selectedIndex].id : nil
    }

    func move(by delta: Int) {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + items.count) % items.count
    }

    func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        selectedIndex = index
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

    func cancel() {
        onCancel?()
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
