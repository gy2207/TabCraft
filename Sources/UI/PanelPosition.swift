import CoreGraphics
import Foundation

/// 纵向排列下拖动面板后记住的位置偏移（相对屏幕中心）。
enum PanelPosition {
    private static let xKey = "verticalPanelCenterOffsetX"
    private static let yKey = "verticalPanelCenterOffsetY"

    static var offset: CGPoint {
        get {
            let defaults = UserDefaults.standard
            return CGPoint(
                x: defaults.double(forKey: xKey),
                y: defaults.double(forKey: yKey)
            )
        }
        set {
            let defaults = UserDefaults.standard
            defaults.set(newValue.x, forKey: xKey)
            defaults.set(newValue.y, forKey: yKey)
        }
    }

    static var isCentered: Bool {
        offset == .zero
    }

    static func reset() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: xKey)
        defaults.removeObject(forKey: yKey)
    }
}
