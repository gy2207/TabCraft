import SwiftUI
import AppKit

extension SettingsView {
    // MARK: - 快捷键

    var hotkeyPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("主快捷键") {
                FieldRow(
                    title: "快捷键",
                    info: "默认 ⌥⇥：按住 Option 连按 Tab 循环，松开 Option 激活。"
                ) {
                    HotkeyRecorderView(combo: $store.settings.hotkey)
                }
                if let warning = mainHotkeyWarning {
                    CardDivider()
                    SettingWarningRow(text: warning)
                }
                CardDivider()
                SettingRow(
                    title: "呼出范围",
                    info: "「全部窗口」包含其它空间、隐藏与最小化的窗口；「仅指示灯」只列未被 ⌘M 最小化、未被 ⌘H 隐藏的窗口。"
                ) {
                    Picker("", selection: $store.settings.hotkeyScope) {
                        ForEach(ListScope.allCases) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }
                    .labelsHidden()
                }
            }

            group("第二快捷键") {
                SettingRow(
                    title: "启用",
                    info: "默认左 ⌘Tab 显示全部窗口，右 ⌘Tab 只显示指示灯亮的窗口。两个快捷键和各自的范围都可以更改。"
                ) {
                    Toggle("", isOn: $store.settings.secondaryHotkeyEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                if store.settings.secondaryHotkeyEnabled {
                    CardDivider()
                    FieldRow(
                        title: "快捷键",
                        info: "可以设成任意组合，和主快捷键互不影响；呼出时使用右侧单独设置的窗口范围。"
                    ) {
                        HotkeyRecorderView(
                            combo: $store.settings.secondaryHotkey,
                            defaultCombo: .rightCommandTab
                        )
                    }
                    if let warning = secondaryHotkeyWarning {
                        CardDivider()
                        SettingWarningRow(text: warning)
                    }
                    CardDivider()
                    SettingRow(
                        title: "呼出范围",
                        info: "这一项只影响第二快捷键；「仅指示灯」只列未被 ⌘M 最小化、未被 ⌘H 隐藏的窗口。"
                    ) {
                        Picker("", selection: $store.settings.secondaryScope) {
                            ForEach(ListScope.allCases) { scope in
                                Text(scope.title).tag(scope)
                            }
                        }
                        .labelsHidden()
                    }
                }
            }

            group("反向与接管") {
                FieldRow(info: "沿用主快捷键的修饰键：按住修饰键时，Tab 向下切换，反向键向上切换。") {
                    ReverseKeyRecorderView(
                        keyCode: $store.settings.reverseKeyCode,
                        modifiers: store.settings.hotkey.modifierFlags,
                        mainKeyCode: store.settings.hotkey.keyCode
                    )
                }
                if let warning = reverseKeyWarning {
                    CardDivider()
                    SettingWarningRow(text: warning)
                }
                CardDivider()
                SettingRow(
                    title: "接管 ⌘Tab",
                    info: "开启后会把主快捷键改为左 ⌘Tab 并关闭系统切换器；需要重启 Dock 或重新登录 macOS 才能生效，期间请保持本 App 运行。"
                ) {
                    Toggle("", isOn: Binding(
                        get: { takeoverEnabled },
                        set: { applyTakeover($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                if takeoverEnabled {
                    CardDivider()
                    SettingRow(title: "生效状态") {
                        HStack(spacing: 8) {
                            Text("已接管 ⌘Tab")
                                .font(.system(size: 11))
                                .foregroundStyle(.green)
                            Button("重启 Dock") {
                                SystemCmdTabTakeover.restartDock()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 冲突提示

    var mainHotkeyWarning: String? {
        hotkeyWarning(store.settings.hotkey)
    }

    var secondaryHotkeyWarning: String? {
        guard store.settings.secondaryHotkeyEnabled else { return nil }
        if store.settings.secondaryHotkey == store.settings.hotkey {
            return "与主快捷键相同，实际只会触发主快捷键。"
        }
        return hotkeyWarning(store.settings.secondaryHotkey)
    }

    var reverseKeyWarning: String? {
        guard store.settings.reverseKeyCode == store.settings.hotkey.keyCode else { return nil }
        return "与主快捷键的按键相同，反向切换不会生效。"
    }

    /// 系统级的按键占用无法枚举，只能拦下几类一定会出问题的组合。
    func hotkeyWarning(_ combo: HotkeyCombo) -> String? {
        if combo.isCommandTab, !takeoverEnabled {
            return "⌘Tab 由系统占用，需要在「反向与接管」里开启接管，否则会调起系统切换器。"
        }
        if combo.modifierFlags.isEmpty {
            return "没有修饰键，容易与日常输入冲突。"
        }
        return nil
    }

    func applyTakeover(_ enabled: Bool) {        guard SystemCmdTabTakeover.setDisabled(enabled) else {
            NSSound.beep()
            return
        }
        takeoverEnabled = enabled

        if enabled {
            store.settings.hotkey = .leftCommandTab
        } else if store.settings.hotkey.isCommandTab {
            store.settings.hotkey = .default
        }

        showRestartAlert = true
    }
}
