import SwiftUI
import AppKit
import ApplicationServices

extension SettingsView {
    var accessibilityGranted: Bool {
        _ = permissionTick
        return AXBridge.isTrusted(prompt: false)
    }

    var screenRecordingGranted: Bool {
        _ = permissionTick
        return CGPreflightScreenCaptureAccess()
    }

    // MARK: - 权限

    var permissionPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group(
                "系统权限",
                info: "授权后请重启 App；若仍显示未授权，请先在系统设置中移除旧条目，再添加当前 App。"
            ) {
                permissionRow(
                    title: "辅助功能",
                    info: "读取窗口列表、激活窗口所必需。",
                    granted: accessibilityGranted
                ) {
                    _ = AXBridge.isTrusted(prompt: true)
                    openSystemSettings(path: "Privacy_Accessibility")
                }
                CardDivider()
                permissionRow(
                    title: "屏幕录制",
                    info: "生成窗口缩略图所必需；未授权时列表会退化为纯文字。",
                    granted: screenRecordingGranted
                ) {
                    CGRequestScreenCaptureAccess()
                    openSystemSettings(path: "Privacy_ScreenCapture")
                }
            }

            HStack(spacing: 10) {
                Button("刷新权限状态") {
                    permissionTick &+= 1
                }
                .controlSize(.small)
                Button("在访达中显示 App") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
                .controlSize(.small)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 2)
        }
    }

    func permissionRow(
        title: LocalizedStringKey,
        info: LocalizedStringKey,
        granted: Bool,
        request: @escaping () -> Void
    ) -> some View {
        SettingRow(title: title, info: info) {
            // 状态文字与按钮都占固定槽位，授权前后右侧内容不会左右跳动。
            HStack(spacing: 8) {
                Text(Localized.text(granted ? "已授权" : "未授权"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(granted ? Color.green : Color.orange)
                    .frame(width: 44, alignment: .trailing)
                Button("去授权", action: request)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .opacity(granted ? 0 : 1)
                    .disabled(granted)
            }
        }
    }

    func openSystemSettings(path: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(path)") else { return }
        NSWorkspace.shared.open(url)
    }
}
