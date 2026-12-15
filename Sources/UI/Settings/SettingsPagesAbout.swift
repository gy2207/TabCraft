import SwiftUI
import AppKit

extension SettingsView {
    // MARK: - 关于

    var aboutPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                        .resizable()
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("TabCraft")
                                .font(.system(size: 16, weight: .semibold))
                            Text(UpdateChecker.currentVersion)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        Text("macOS 14+ 原生窗口切换器")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(updateStatusText)
                            .font(.system(size: 11))
                            .foregroundStyle(updateStatusColor)
                        HStack(spacing: 8) {
                            if updateStatus == .checking {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Button("检查更新") {
                                Task { await checkForUpdates() }
                            }
                            .controlSize(.small)
                            .disabled(isUpdating)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }

            if hasUpdateDetail {
                group("更新") {
                    updateDetailRow
                }
            }
        }
    }

    var updateStatusText: String {
        switch updateStatus {
        case .idle: return "尚未检查更新"
        case .checking: return "正在检查…"
        case .upToDate: return "已是最新版本"
        case .available(let release): return "可更新到 \(release.version)"
        case .downloading: return "正在下载…"
        case .installing: return "正在安装…"
        case .failed: return "检查更新失败"
        }
    }

    var updateStatusColor: Color {
        switch updateStatus {
        case .failed: return .orange
        case .available: return .accentColor
        default: return Color.secondary
        }
    }

    var hasUpdateDetail: Bool {
        switch updateStatus {
        case .available, .downloading, .installing, .failed: return true
        default: return false
        }
    }

    @ViewBuilder
    var updateDetailRow: some View {
        switch updateStatus {
        case .available(let release):
            SettingRow(title: "发现 \(release.version)") {
                HStack(spacing: 10) {
                    if release.downloadURL != nil {
                        Button("下载并安装") {
                            Task { await downloadAndInstall(release) }
                        }
                        .controlSize(.small)
                    }
                    Button("前往下载") {
                        NSWorkspace.shared.open(release.pageURL)
                    }
                    .buttonStyle(.link)
                }
            }
        case .downloading(let release):
            SettingRow(title: "正在下载 \(release.version)") {
                ProgressView()
                    .controlSize(.small)
            }
        case .installing:
            SettingRow(title: "正在安装") {
                ProgressView()
                    .controlSize(.small)
            }
        case .failed(let message):
            SettingRow(title: "更新失败") {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        default:
            EmptyView()
        }
    }

    var isUpdating: Bool {
        switch updateStatus {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    @MainActor
    func downloadAndInstall(_ release: UpdateChecker.Release) async {
        updateStatus = .downloading(release)
        do {
            let zipURL = try await UpdateChecker.download(release)
            try UpdateChecker.installDownloadedUpdate(zipURL: zipURL)
            updateStatus = .installing
            try? await Task.sleep(nanoseconds: 400_000_000)
            NSApp.terminate(nil)
        } catch let error as UpdateChecker.CheckError {
            updateStatus = .failed(error.errorDescription ?? "安装更新失败")
        } catch {
            updateStatus = .failed("安装更新失败：\(error.localizedDescription)")
        }
    }

    @MainActor
    func checkForUpdates() async {
        updateStatus = .checking
        do {
            let release = try await UpdateChecker.fetchLatestRelease()
            if UpdateChecker.isNewer(release.version, than: UpdateChecker.currentVersion) {
                updateStatus = .available(release)
            } else {
                updateStatus = .upToDate
            }
        } catch let error as UpdateChecker.CheckError {
            updateStatus = .failed(error.errorDescription ?? "检查更新失败")
        } catch {
            updateStatus = .failed("检查更新失败：\(error.localizedDescription)")
        }
    }
}
