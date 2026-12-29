import SwiftUI

extension SettingsView {
    // MARK: - 外观

    var appearancePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("玻璃") {
                SettingRow(
                    title: "玻璃类型",
                    info: "液态玻璃需要 macOS 26 或更高版本，其它系统自动使用毛玻璃。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.glassKind,
                        options: GlassKind.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(
                    title: "Clear 变体",
                    info: "液态玻璃的透明版本，背景越单调差异越明显。"
                ) {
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
                SettingRow(
                    title: "焦点样式",
                    info: "选中窗口的描边风格：浅色更轻，深色更醒目；「跟随系统」会按系统当前是浅色还是深色外观自动选用前两种。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.focusStyle,
                        options: FocusStyle.allCases,
                        label: { $0.title }
                    )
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
                SettingRow(title: "圆角", info: "面板与窗口卡片的圆角半径。") {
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
                    info: "Dock 与关于页显示的图标，运行时可切换，Finder 里的 .app 文件图标不受影响。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.appIconStyle,
                        options: AppIconStyle.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(
                    title: "菜单栏图标",
                    info: "菜单栏显示的小图标，18pt 模板图，跟随系统深浅色。"
                ) {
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
                    InfoBadge(text: "这里只呈现圆角、色调与描边；玻璃实际的透明度取决于面板背后的桌面内容。")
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
                SettingRow(
                    title: "显示内容",
                    info: "「仅图标」只显示应用图标与窗口标题，不加载缩略图，速度更快。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.displayStyle,
                        options: DisplayStyle.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(
                    title: "切换单位",
                    info: "「按应用」每个应用只出现一次，激活它最前面的窗口。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.grouping,
                        options: GroupingMode.allCases,
                        label: { $0.title }
                    )
                }
            }

            group("缩放") {
                SettingRow(
                    title: "显示大小",
                    info: "横向和纵向都按窗口数量自动适配；百分比同时影响图标、文字与面板尺寸。"
                ) {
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
                SettingRow(
                    title: "出现位置",
                    info: "「跟随鼠标」总在指针所在屏幕居中；「屏幕记忆」同样跟随指针，但沿用这块屏上次拖动后的位置；「主屏幕」固定在主屏；「上次位置」回到上次拖到的屏幕与位置。"
                ) {
                    SettingsDropdown(
                        selection: $store.settings.panelScreenMode,
                        options: PanelScreenMode.allCases,
                        label: { $0.title }
                    )
                }
                CardDivider()
                SettingRow(
                    title: "重置位置",
                    info: "清掉拖动记忆，面板回到目标屏幕中央。"
                ) {
                    Button("恢复居中") {
                        PanelPosition.reset()
                    }
                    .controlSize(.small)
                }
            }
        }
    }
}
