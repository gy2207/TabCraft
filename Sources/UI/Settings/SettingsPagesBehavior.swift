import SwiftUI

extension SettingsView {
    // MARK: - 行为

    var behaviorPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("窗口列表") {
                SettingRow(title: "显示最小化窗口") {
                    Toggle("", isOn: $store.settings.showMinimized)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(title: "显示已隐藏的应用窗口") {
                    Toggle("", isOn: $store.settings.showHiddenApps)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "不显示当前窗口",
                    info: "排除呼出前正在用的窗口；它是唯一窗口时仍会显示。"
                ) {
                    Toggle("", isOn: $store.settings.hideCurrentWindow)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(title: "排序方式") {
                    SettingsDropdown(
                        selection: $store.settings.sortMode,
                        options: SortMode.allCases,
                        label: { $0.title }
                    )
                }
            }

            group("输入") {
                SettingRow(
                    title: "呼出后输入",
                    info: "搜索：输入即筛选；字母直达：按首字母（中文按拼音）；关闭：只用方向键与 Return。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.inputMode,
                        options: InputMode.allCases,
                        label: { $0.title }
                    )
                }
                // 只在字母直达下有意义，其它输入方式下不显示这一行。
                if store.settings.inputMode == .quickKey {
                    CardDivider()
                    SettingRow(
                        title: "唯一候选直接切换",
                        info: "开启：单候选字母按下即切换；关闭：先收窄列表再确认。"
                    ) {
                        Toggle("", isOn: $store.settings.quickKeyDirectSwitch)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }
            }

            group("快捷操作") {
                SettingRow(
                    title: "⌘⌫ 快速关闭",
                    info: "面板内 ⌘⌫ 关窗口 / 退出无窗口应用；筛选时先当退格。"
                ) {
                    Toggle("", isOn: $store.settings.quickCloseEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "面板内窗口操作",
                    info: "开启 ⌃⌘W 关窗、⌃⌘M 最小化、⌃⌘H 隐藏；关掉则不再响应。"
                ) {
                    Toggle("", isOn: $store.settings.panelWindowActionsEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }

            group("启动") {
                SettingRow(title: "显示在菜单栏") {
                    Toggle("", isOn: $store.settings.showInMenuBar)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(title: "显示在 Dock") {
                    Toggle("", isOn: $store.settings.showInDock)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "开机自启动",
                    info: "若系统要求批准，请在「登录项」中允许。"
                ) {
                    Toggle("", isOn: launchAtLoginBinding)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
        }
    }

    var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { store.settings.launchAtLogin },
            set: { enabled in
                do {
                    try LaunchAtLogin.set(enabled)
                    store.settings.launchAtLogin = enabled
                } catch {
                    launchError = error.localizedDescription
                }
            }
        )
    }
}
