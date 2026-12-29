import SwiftUI
import AppKit

extension SettingsView {
    // MARK: - 快捷键

    var hotkeyPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("主快捷键") {
                // 直接用 HStack 而不是 FieldRow：FieldRow 自带尾部 Spacer，
                // 会和行内的 Spacer 分摊剩余空间，把控件留在行中间而不是靠右。
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Text("快捷键")
                            .font(.system(size: 13))
                        InfoBadge(text: "默认 ⌥⇥：按住 Option 连按 Tab 循环，松开 Option 激活。")
                    }
                    .frame(width: 100, alignment: .leading)
                    Spacer(minLength: 10)
                    HotkeyRecorderView(combo: $store.settings.hotkey)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                if let warning = mainHotkeyWarning {
                    CardDivider()
                    SettingWarningRow(text: warning)
                }
                CardDivider()
                SettingRow(
                    title: "呼出范围",
                    info: "「全部窗口」包含其它空间、隐藏与最小化的窗口；「仅指示灯」只列未被 ⌘M 最小化、未被 ⌘H 隐藏的窗口。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.hotkeyScope,
                        options: ListScope.allCases,
                        label: { Localized.text($0.title) }
                    )
                }
            }

            group("第二快捷键") {
                // 启用开关与快捷键录在同一行，少一行空白。
                FieldRow {
                    HStack(spacing: 6) {
                        Toggle("启用", isOn: $store.settings.secondaryHotkeyEnabled)
                            .toggleStyle(.switch)
                            .font(.system(size: 13))
                        InfoBadge(text: "默认左 ⌘Tab 显示全部窗口，右 ⌘Tab 只显示指示灯亮的窗口。两个快捷键和各自的范围都可以更改。")
                        Spacer(minLength: 12)
                        HotkeyRecorderView(
                            combo: $store.settings.secondaryHotkey,
                            defaultCombo: .rightCommandTab
                        )
                        .disabled(!store.settings.secondaryHotkeyEnabled)
                        .opacity(store.settings.secondaryHotkeyEnabled ? 1 : 0.4)
                    }
                }
                if let warning = secondaryHotkeyWarning {
                    CardDivider()
                    SettingWarningRow(text: warning)
                }
                if store.settings.secondaryHotkeyEnabled {
                    CardDivider()
                    SettingRow(
                        title: "呼出范围",
                        info: "这一项只影响第二快捷键；「仅指示灯」只列未被 ⌘M 最小化、未被 ⌘H 隐藏的窗口。"
                    ) {
                        SettingsDropdown(
                            selection: $store.settings.secondaryScope,
                            options: ListScope.allCases,
                            label: { Localized.text($0.title) }
                        )
                    }
                }
            }

            group("反向切换") {
                FieldRow {
                    HStack(spacing: 6) {
                        Text("反向切换键")
                            .font(.system(size: 13))
                        InfoBadge(text: "沿用主快捷键的修饰键：按住修饰键时，Tab 向下切换，反向键向上切换。")
                        Spacer(minLength: 12)
                        ReverseKeyRecorderView(
                            keyCode: $store.settings.reverseKeyCode,
                            modifiers: store.settings.hotkey.modifierFlags,
                            mainKeyCode: store.settings.hotkey.keyCode
                        )
                    }
                }
                if let warning = reverseKeyWarning {
                    CardDivider()
                    SettingWarningRow(text: warning)
                }
            }
        }
    }

    // MARK: - 冲突提示

    var mainHotkeyWarning: LocalizedStringKey? {
        hotkeyWarning(store.settings.hotkey)
    }

    var secondaryHotkeyWarning: LocalizedStringKey? {
        guard store.settings.secondaryHotkeyEnabled else { return nil }
        if store.settings.secondaryHotkey == store.settings.hotkey {
            return "与主快捷键相同，实际只会触发主快捷键。"
        }
        return hotkeyWarning(store.settings.secondaryHotkey)
    }

    var reverseKeyWarning: LocalizedStringKey? {
        guard store.settings.reverseKeyCode == store.settings.hotkey.keyCode else { return nil }
        return "与主快捷键的按键相同，反向切换不会生效。"
    }

    /// 系统级的按键占用无法枚举，只能拦下几类一定会出问题的组合。
    func hotkeyWarning(_ combo: HotkeyCombo) -> LocalizedStringKey? {
        if combo.modifierFlags.isEmpty {
            return "没有修饰键，容易与日常输入冲突。"
        }
        return nil
    }
}
