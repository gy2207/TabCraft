import SwiftUI

extension SettingsView {
    // MARK: - 外观

    var appearancePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("玻璃") {
                SettingRow(title: "玻璃类型") {
                    SettingsDropdown(
                        selection: $store.settings.glassKind,
                        options: GlassKind.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(title: "Clear 变体") {
                    Toggle("", isOn: $store.settings.liquidStyleClear)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .disabled(store.settings.glassKind == .frosted)
                }
                CardDivider()
                SettingRow(title: "色调") {
                    SettingsDropdown(
                        selection: $store.settings.tint,
                        options: GlassTint.allCases,
                        label: { $0.title }
                    )
                }
            }

            group("外观细节") {
                SettingRow(title: "焦点样式") {
                    SettingsDropdown(
                        selection: $store.settings.focusStyle,
                        options: FocusStyle.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(title: "显示前台指示灯") {
                    Toggle("", isOn: $store.settings.showFrontmostIndicator)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(title: "显示底部提示栏") {
                    Toggle("", isOn: $store.settings.showPanelFooter)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "标题与应用名同行",
                    info: "仅图标模式下，把窗口标题和应用名放在同一行，列表更紧凑；长标题末尾省略。"
                ) {
                    Toggle("", isOn: $store.settings.inlinePanelTitles)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(title: "圆角") {
                    HStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { store.settings.cornerRadius },
                                set: { store.settings.cornerRadius = $0.rounded() }
                            ),
                            in: 8...36
                        )
                        .frame(width: 190)
                        Text("\(Int(store.settings.cornerRadius)) pt")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                    }
                }
                CardDivider()
                SettingRow(
                    title: "App 图标",
                    info: "Dock 与关于页的图标；Finder 里的 .app 图标不变。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.appIconStyle,
                        options: AppIconStyle.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(title: "菜单栏图标") {
                    SettingsDropdown(
                        selection: $store.settings.menuBarIconStyle,
                        options: IconStyle.allCases,
                        label: { $0.title }
                    )
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Text("预览")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    InfoBadge(text: "只呈现圆角、色调与描边；实际透明度取决于背后的桌面。")
                    Spacer(minLength: 0)
                }
                GlassContainer(
                    kind: store.settings.glassKind,
                    liquidClear: store.settings.liquidStyleClear,
                    cornerRadius: CGFloat(store.settings.cornerRadius),
                    tint: store.settings.tint.color
                ) {
                    HStack(spacing: 10) {
                        Image(systemName: "rectangle.on.rectangle")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("预览效果")
                                .font(.system(size: 12, weight: .semibold))
                            Text("圆角 \(Int(store.settings.cornerRadius)) pt · \(store.settings.glassKind.title)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                }
                .frame(height: 82)
                .overlay(
                    RoundedRectangle(cornerRadius: CGFloat(store.settings.cornerRadius), style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .id("preview-\(store.settings.glassKind.rawValue)-\(store.settings.liquidStyleClear)-\(store.settings.tint.rawValue)-\(Int(store.settings.cornerRadius))")
            }
        }
    }

    // MARK: - 排列与尺寸

    var layoutPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("排列") {
                SettingRow(title: "排列方向") {
                    SettingsDropdown(
                        selection: $store.settings.layout,
                        options: LayoutOrientation.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(title: "显示内容") {
                    SettingsDropdown(
                        selection: $store.settings.displayStyle,
                        options: DisplayStyle.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(
                    title: "切换单位",
                    info: "「按应用」每个应用只出现一次，激活最前面的窗口。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.grouping,
                        options: GroupingMode.allCases,
                        label: { $0.title }
                    )
                }
            }

            group("缩放") {
                SettingRow(title: "显示大小") {
                    HStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { Double(store.settings.displayScalePercent) },
                                set: { store.settings.displayScalePercent = Int(($0 / 5).rounded()) * 5 }
                            ),
                            in: 70...150
                        )
                        .frame(width: 150)
                        Text("\(store.settings.displayScalePercent)%")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                        Button("重置") {
                            store.settings.displayScalePercent = 100
                        }
                        .buttonStyle(.link)
                        .disabled(store.settings.displayScalePercent == 100)
                    }
                }
            }

            group("位置") {
                SettingRow(title: "出现位置") {
                    SettingsDropdown(
                        selection: $store.settings.panelScreenMode,
                        options: PanelScreenMode.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(title: "重置位置") {
                    Button("恢复居中") {
                        PanelPosition.reset()
                    }
                    .controlSize(.small)
                }
            }
        }
    }
}
