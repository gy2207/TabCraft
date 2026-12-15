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
                SettingRow(title: "显示其它 Space 的窗口") {
                    Toggle("", isOn: $store.settings.showOtherSpaces)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "显示前台指示灯",
                    info: "在未被 ⌘M 最小化、也未被 ⌘H 隐藏的窗口上显示一个小圆点，类似 Dock 的运行指示灯。"
                ) {
                    Toggle("", isOn: $store.settings.showFrontmostIndicator)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(title: "排序方式") {
                    Picker("", selection: $store.settings.sortMode) {
                        ForEach(SortMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                }
            }

            group("快捷操作") {
                SettingRow(
                    title: "⌘Delete 快速关闭",
                    info: "面板打开时按住 ⌘ 再按 Delete，关闭当前选中的窗口；选中的是无窗口应用时直接退出该应用。"
                ) {
                    Toggle("", isOn: $store.settings.quickCloseEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }

            group("启动与位置") {
                SettingRow(title: "显示在菜单栏") {
                    Toggle("", isOn: $store.settings.showInMenuBar)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "显示在 Dock",
                    info: "两个位置可以同时开启；都关闭时仍可通过快捷键使用。"
                ) {
                    Toggle("", isOn: $store.settings.showInDock)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "开机自启动",
                    info: "首次开启后，如系统提示需要批准，请在「系统设置 → 通用 → 登录项」中允许。"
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
