import Foundation
import SwiftUI

/// AppKit 层的文案本地化入口：菜单项、NSAlert、面板状态提示、下拉菜单标题。
/// 这些地方拿不到 SwiftUI 的 `\.locale`，所以按设置里的界面语言自己取对应 lproj 的 bundle。
/// 键仍然是代码里的中文原文，只有 `en.lproj/Localizable.strings` 提供译文。
enum Localized {
    static func text(_ key: String) -> String {
        switch SettingsStore.shared.settings.appLanguage {
        case .system:
            return NSLocalizedString(key, comment: "")
        case .chinese:
            // 键就是中文原文，直接返回：系统语言是英文时也不会被 en.lproj 顶掉。
            return key
        case .english:
            guard let english = englishBundle else { return key }
            return english.localizedString(forKey: key, value: key, table: nil)
        }
    }

    /// 带插值的文案：`Localized.format("已退出 %@", appName)`。
    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), arguments: arguments)
    }

    /// 快捷键展示文本：⌘ 的左右侧别（左⌘ / 右⌘）需要跟随界面语言。
    static func hotkey(_ combo: HotkeyCombo) -> String {
        switch combo.commandSide {
        case .left: return combo.displayString.replacingOccurrences(of: "左⌘", with: text("左⌘"))
        case .right: return combo.displayString.replacingOccurrences(of: "右⌘", with: text("右⌘"))
        case .any: return combo.displayString
        }
    }

    private static let englishBundle: Bundle? = {
        guard let path = Bundle.main.path(forResource: "en", ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }()
}

extension View {
    /// 把设置里的界面语言注入 SwiftUI 环境；`.system` 时用当前系统 locale，不做覆盖。
    func appLocale(_ language: AppLanguage) -> some View {
        environment(\.locale, language.locale ?? .current)
    }
}
