import CoreGraphics
import Foundation

/// 拖动面板后记住的屏幕坐标（全局坐标系里的面板中心），纵向与横向各存一份。
/// 存绝对坐标而不是相对偏移，才能记住面板落在哪块显示器上。
enum PanelPosition {
    private static func keys(for layout: LayoutOrientation) -> (x: String, y: String) {
        switch layout {
        case .vertical:
            return ("verticalPanelCenterX", "verticalPanelCenterY")
        case .horizontal:
            return ("horizontalPanelCenterX", "horizontalPanelCenterY")
        }
    }

    static func center(for layout: LayoutOrientation) -> CGPoint? {
        let defaults = UserDefaults.standard
        let keys = keys(for: layout)
        guard defaults.object(forKey: keys.x) != nil, defaults.object(forKey: keys.y) != nil else {
            return nil
        }
        return CGPoint(x: defaults.double(forKey: keys.x), y: defaults.double(forKey: keys.y))
    }

    static func setCenter(_ point: CGPoint, for layout: LayoutOrientation) {
        let defaults = UserDefaults.standard
        let keys = keys(for: layout)
        defaults.set(point.x, forKey: keys.x)
        defaults.set(point.y, forKey: keys.y)
    }

    /// 「跟随鼠标·记住位置」用的偏移：相对某块屏幕可见区域中心的位移，按屏幕分别记录。
    static func screenOffset(for layout: LayoutOrientation, screenID: Int) -> CGPoint? {
        let defaults = UserDefaults.standard
        let keys = offsetKeys(for: layout, screenID: screenID)
        guard defaults.object(forKey: keys.x) != nil, defaults.object(forKey: keys.y) != nil else {
            return nil
        }
        return CGPoint(x: defaults.double(forKey: keys.x), y: defaults.double(forKey: keys.y))
    }

    static func setScreenOffset(_ point: CGPoint, for layout: LayoutOrientation, screenID: Int) {
        let defaults = UserDefaults.standard
        let keys = offsetKeys(for: layout, screenID: screenID)
        defaults.set(point.x, forKey: keys.x)
        defaults.set(point.y, forKey: keys.y)
    }

    private static func offsetKeys(for layout: LayoutOrientation, screenID: Int) -> (x: String, y: String) {
        ("panelOffset.\(layout.rawValue).\(screenID).x", "panelOffset.\(layout.rawValue).\(screenID).y")
    }

    /// 恢复居中：清掉绝对坐标、按屏幕记录的偏移，以及旧版本按偏移记录的键。
    static func reset() {
        let defaults = UserDefaults.standard
        for layout in LayoutOrientation.allCases {
            let keys = keys(for: layout)
            defaults.removeObject(forKey: keys.x)
            defaults.removeObject(forKey: keys.y)
        }
        for legacy in [
            "verticalPanelCenterOffsetX", "verticalPanelCenterOffsetY",
            "horizontalPanelCenterOffsetX", "horizontalPanelCenterOffsetY"
        ] {
            defaults.removeObject(forKey: legacy)
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("panelOffset.") {
            defaults.removeObject(forKey: key)
        }
    }
}
