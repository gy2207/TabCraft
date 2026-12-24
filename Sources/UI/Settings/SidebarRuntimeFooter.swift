import AppKit
import SwiftUI

/// 侧边栏底部的运行信息卡片。
/// 单独成视图，运行数据每秒变化时只重绘这一小块，不会让整个设置页跟着重新布局。
struct SidebarRuntimeFooter: View {
    @Bindable var store = SettingsStore.shared
    private let stats = RuntimeStats.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Circle()
                    .fill(store.settings.isEnabled ? Color.green : Color.secondary)
                    .frame(width: 6, height: 6)
                Text(store.settings.isEnabled ? "运行中" : "已暂停")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(store.settings.isEnabled ? Color.primary : Color.secondary)
                Spacer(minLength: 0)
                Text(stats.uptimeText)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }

            VStack(alignment: .leading, spacing: 3) {
                metricRow(icon: "memorychip", text: stats.memoryText)
                metricRow(icon: "cpu", text: stats.cpuText)
            }

            HStack(spacing: 6) {
                Button(store.settings.isEnabled ? "暂停" : "继续") {
                    store.settings.isEnabled.toggle()
                }
                .frame(maxWidth: .infinity)
                Button("退出") {
                    NSApp.terminate(nil)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .padding(.top, 1)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .padding(.top, 8)
    }

    private func metricRow(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 10)
            Text(text)
                .font(.system(size: 9.5, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
