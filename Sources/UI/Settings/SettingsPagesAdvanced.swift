import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: - 高级

    var advancedPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("滚动") {
                SettingRow(
                    title: "滚动速度",
                    info: "100% 为默认手感；到头停住，不会绕回另一端。"
                ) {
                    HStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { store.settings.scrollSpeed * 100 },
                                set: { store.settings.scrollSpeed = (($0 / 5).rounded() * 5) / 100 }
                            ),
                            in: 50...200
                        )
                        .frame(width: 150)
                        Text("\(Int((store.settings.scrollSpeed * 100).rounded()))%")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                        Button("重置") {
                            store.settings.scrollSpeed = 1.0
                        }
                        .buttonStyle(.link)
                        .disabled(store.settings.scrollSpeed == 1.0)
                    }
                }
                CardDivider()
                SettingRow(
                    title: "触控板触感反馈",
                    info: "每走一格轻震一次；需系统开启「用力点按和触感反馈」。"
                ) {
                    HStack(spacing: 10) {
                        Button("测试") { HapticFeedback.step() }
                            .controlSize(.small)
                        Toggle("", isOn: $store.settings.scrollHapticFeedback)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }
                // 系统层面关掉触感时，任何 App 都震不动，这里直接点破原因并给入口。
                if systemHapticsDisabled, store.settings.scrollHapticFeedback {
                    CardDivider()
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                        Text("系统已关闭「用力点按和触感反馈」，所有 App 都无法让触控板震动。")
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("打开触控板设置") { openTrackpadSettings() }
                            .buttonStyle(.link)
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }

            group("兼容性") {
                SettingRow(
                    title: "显示其它 Space 的窗口",
                    info: "不在当前桌面、未最小化、未被隐藏的窗口归此；关掉后不列出，但仍计入窗口总数。"
                ) {
                    Toggle("", isOn: $store.settings.showOtherSpaces)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(
                    title: "双 ⌘ 保持面板",
                    info: "左右 ⌘ 同时按下后松手不收起面板，按 Esc 取消、Return 确认。"
                ) {
                    Toggle("", isOn: $store.settings.holdPanelWithBothCommands)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }

            group("图标模式尺寸") {
                SettingRow(
                    title: "自定义图标尺寸",
                    info: "只对「仅图标」显示模式生效；开启后忽略外观页的「显示大小」百分比。宽度只影响纵向列表，横向图标条仍按数量自适应。调参时会弹出真实面板预览。"
                ) {
                    Toggle("", isOn: $store.settings.iconCustomSizeEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                CardDivider()
                SettingRow(title: "面板宽度") {
                    HStack(spacing: 10) {
                        Slider(value: $store.settings.iconCustomWidth, in: 240...1400, step: 10)
                            .frame(width: 150)
                        Text(verbatim: "\(Int(store.settings.iconCustomWidth)) pt")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                .disabled(!store.settings.iconCustomSizeEnabled)
                CardDivider()
                SettingRow(title: "图标大小") {
                    HStack(spacing: 10) {
                        Slider(value: $store.settings.iconCustomIconSize, in: 24...120, step: 2)
                            .frame(width: 150)
                        Text(verbatim: "\(Int(store.settings.iconCustomIconSize)) pt")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                .disabled(!store.settings.iconCustomSizeEnabled)
            }
            .onChange(of: store.settings.iconCustomWidth) { previewIconSize() }
            .onChange(of: store.settings.iconCustomIconSize) { previewIconSize() }
            .onChange(of: store.settings.iconCustomSizeEnabled) { previewIconSize() }

            group("配置同步") {
                SettingRow(
                    title: "导入 / 导出",
                    info: "导出文件包含全部设置（快捷键、外观、过滤规则等），可在另一台设备导入；导入会覆盖当前全部设置。"
                ) {
                    HStack(spacing: 8) {
                        Button("导出…") { exportSettings() }
                            .controlSize(.small)
                        Button("导入…") { importSettings() }
                            .controlSize(.small)
                    }
                }
            }

            group("快捷键放行") {
                SettingsCard {
                    HStack(spacing: 5) {
                        Text("面板打开时放行的快捷键")
                            .font(.system(size: 13))
                        InfoBadge(text: "面板打开时这些组合放行给系统；⌘⇧3/4/5/6 与 F1–F12 已自动放行。")
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                    CardDivider()
                    FieldRow {
                        HotkeyRecorderView(
                            combo: passthroughDraftBinding,
                            defaultCombo: screenshotPlaceholderCombo
                        )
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
                            SettingRow(title: LocalizedStringKey(Localized.hotkey(pair.element))) {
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

    /// 系统「用力点按和触感反馈」关闭后，NSHapticFeedbackManager 不会产生任何震动。
    /// 内置触控板与蓝牙触控板各存一份偏好，任意一份被关闭即视为关闭。
    var systemHapticsDisabled: Bool {
        let builtIn = UserDefaults(suiteName: "com.apple.AppleMultitouchTrackpad")
        let bluetooth = UserDefaults(suiteName: "com.apple.driver.AppleBluetoothMultitouch.trackpad")
        return (builtIn?.bool(forKey: "ForceSuppressed") ?? false)
            || (bluetooth?.bool(forKey: "ForceSuppressed") ?? false)
    }

    /// 导出全部设置到 JSON，方便在另一台设备导入。
    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "TabCraft-Settings.json"
        panel.title = Localized.text("导出配置")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try JSONEncoder().encode(store.settings)
            try data.write(to: url, options: .atomic)
        } catch {
            presentSettingsFileError(error.localizedDescription)
        }
    }

    /// 从 JSON 导入设置并立即生效；格式不对时提示，不覆盖现有配置。
    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = Localized.text("导入配置")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: url))
            store.settings = imported
        } catch {
            presentSettingsFileError(error.localizedDescription)
        }
    }

    private func presentSettingsFileError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = Localized.text("配置处理失败")
        alert.informativeText = message
        alert.runModal()
    }

    /// 调尺寸时弹出真实面板预览，所见即所得；缩略图模式下这项设置不生效，不弹预览。
    func previewIconSize() {
        guard store.settings.displayStyle == .icon else { return }
        SwitcherController.shared?.previewPanel()
    }

    func openTrackpadSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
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
}
