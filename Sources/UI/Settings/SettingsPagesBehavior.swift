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
                    title: "显示其它 Space 的窗口",
                    info: "只对普通窗口生效：其它桌面或全屏空间里的窗口会列进列表。最小化窗口、已隐藏应用的窗口由上面两项单独控制；微信、剪映这类读不到窗口信息的应用，在任何桌面上都只显示一条应用名条目。"
                ) {
                    Toggle("", isOn: $store.settings.showOtherSpaces)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "不显示当前窗口",
                    info: "列表里排除呼出面板前正在使用的那个窗口；如果它是唯一的窗口，仍然会显示，避免面板空着。"
                ) {
                    Toggle("", isOn: $store.settings.hideCurrentWindow)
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
                    info: "「搜索」输入关键词即时筛选窗口；「字母直达」按应用名首字母（中文按拼音首字母）筛选候选：只有一个候选时按下字母直接切换（可在下方关闭），多个候选时角标变成 1…9，再按数字即可进入；「关闭」则只响应方向键、Tab、Return 等导航键。"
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
                        info: "开启后，某个字母只对应一个窗口时按下字母立即切换过去，不再多停一步；关闭后所有字母都先收窄列表，松开 ⌘ 或按 Return 才进入，避免按错字母就切走。"
                    ) {
                        Toggle("", isOn: $store.settings.quickKeyDirectSwitch)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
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
                CardDivider()
                SettingRow(
                    title: "面板内窗口操作",
                    info: "面板打开时对选中项生效：⌃⌘W 关闭窗口、⌃⌘M 最小化、⌃⌘H 隐藏所属应用。用 ⌃⌘ 而不是 ⌘ 是为了不和字母直达 / 搜索输入的首字母抢键。"
                ) {
                    Text("⌃⌘W · ⌃⌘M · ⌃⌘H")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                CardDivider()
                SettingRow(
                    title: "双 ⌘ 保持面板",
                    info: "左右 ⌘ 同时按下后，松开按键不再收起面板，可以脱手再用鼠标或键盘选择；Esc 取消、Return 或点击条目仍然立即生效。"
                ) {
                    Toggle("", isOn: $store.settings.holdPanelWithBothCommands)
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

            advancedGroup
        }
    }

    // MARK: - 高级（默认收起）

    var advancedGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showAdvanced.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Text("高级")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showAdvanced ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()

            if showAdvanced {
                SettingsCard {
                    FieldRow {
                        HStack(spacing: 6) {
                            Text("面板打开时放行的快捷键")
                                .font(.system(size: 13))
                            InfoBadge(text: "面板打开时会拦截系统按键。这里加进来的组合会放行给系统，用来配合第三方截图工具的自定义快捷键。系统自带的截图键（⌘⇧3/4/5/6）和单独按下的 F1–F12 已经自动放行，不需要重复添加。")
                            Spacer(minLength: 12)
                            HotkeyRecorderView(
                                combo: passthroughDraftBinding,
                                defaultCombo: screenshotPlaceholderCombo
                            )
                        }
                    }
                    if store.settings.passthroughHotkeys.isEmpty {
                        CardDivider()
                        HStack(spacing: 6) {
                            Text("还没有额外放行的快捷键")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    } else {
                        ForEach(Array(store.settings.passthroughHotkeys.enumerated()), id: \.offset) { pair in
                            CardDivider()
                            SettingRow(title: pair.element.displayString) {
                                Button("移除") {
                                    guard store.settings.passthroughHotkeys.indices.contains(pair.offset) else { return }
                                    store.settings.passthroughHotkeys.remove(at: pair.offset)
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 11))
                            }
                        }
                    }
                }
            }
        }
    }

    /// 录制器写入时直接追加：去重，并忽略面板自己的呼出快捷键（放行它会让快捷键失效）。
    var passthroughDraftBinding: Binding<HotkeyCombo> {
        Binding(
            get: { store.settings.passthroughHotkeys.last ?? screenshotPlaceholderCombo },
            set: { combo in
                let ownHotkeys = [store.settings.hotkey, store.settings.secondaryHotkey]
                guard !ownHotkeys.contains(where: { $0.keyCode == combo.keyCode && $0.modifiers == combo.modifiers }) else { return }
                guard !store.settings.passthroughHotkeys.contains(where: { $0.keyCode == combo.keyCode && $0.modifiers == combo.modifiers }) else { return }
                store.settings.passthroughHotkeys.append(combo)
            }
        )
    }

    /// 占位组合：⌘⇧3 本身已经默认放行，误加也不会改变行为。
    var screenshotPlaceholderCombo: HotkeyCombo {
        HotkeyCombo(
            keyCode: 20,
            modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue,
            keyLabel: "3"
        )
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
