import SwiftUI
import AppKit

/// 每次启动只自动检查一次更新：打开「关于」就能直接看到有没有新版，
/// 同时避免反复开关设置页把 GitHub 的匿名调用额度耗尽。
@MainActor private var didAutoCheckUpdateOnce = false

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
                        Text("⌘Tab 接管 · 缩略图预览 · 字母直达 · 窗口操作")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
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

            group("语言", info: "切换后界面文案立即更新，无需重启。") {
                SettingRow(title: "界面语言") {
                    SettingsDropdown(
                        selection: $store.settings.appLanguage,
                        options: AppLanguage.allCases,
                        label: { $0.title }
                    )
                }
            }

            if hasUpdateDetail {
                group("更新") {
                    updateDetailRow
                }
            }

            group("作者") {
                HStack(spacing: 12) {
                    authorAvatar
                    VStack(alignment: .leading, spacing: 2) {
                        Text("gy2207")
                            .font(.system(size: 13, weight: .semibold))
                        Text("TabCraft 的作者")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("请我喝杯咖啡") {
                        showDonateSheet = true
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                CardDivider()
                SettingRow(title: "GitHub") {
                    Link("https://github.com/gy2207", destination: URL(string: "https://github.com/gy2207")!)
                        .font(.system(size: 11))
                }
                CardDivider()
                SettingRow(title: "项目主页") {
                    Link("https://github.com/gy2207/TabCraft", destination: URL(string: "https://github.com/gy2207/TabCraft")!)
                        .font(.system(size: 11))
                }
            }
        }
        .task {
            await loadAuthorAvatar()
            await autoCheckUpdatesIfNeeded()
        }
        .sheet(isPresented: $showDonateSheet) {
            donateSheet
        }
    }

    /// GitHub 头像：先用内置默认图（或上次拉取的缓存），随后联网刷新。
    var authorAvatar: some View {
        Group {
            if let avatar = authorAvatarImage {
                Image(nsImage: avatar)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.crop.circle")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    @MainActor
    func loadAuthorAvatar() async {
        // 先贴内置图或上次缓存，不等网络；能连上 GitHub 再替换成最新头像。
        if authorAvatarImage == nil {
            authorAvatarImage = AuthorAvatarStore.immediate()
        }
        guard let remote = await AuthorAvatarStore.refresh() else { return }
        authorAvatarImage = remote
    }

    var donateSheet: some View {
        VStack(spacing: 14) {
            Text("请作者喝杯咖啡")
                .font(.system(size: 14, weight: .semibold))
            Text("扫码即可，感谢支持")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 16) {
                donateCode(title: "微信支付", resource: "wechat")
                donateCode(title: "支付宝", resource: "alipay")
            }

            Button("关闭") {
                showDonateSheet = false
            }
            .controlSize(.small)
            .padding(.top, 2)
        }
        .padding(20)
        .frame(width: 420)
    }

    func donateCode(title: LocalizedStringKey, resource: String) -> some View {
        VStack(spacing: 6) {
            Group {
                if let url = Bundle.main.url(forResource: resource, withExtension: "jpg"),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.06))
                        .overlay(Text("缺少收款码").font(.system(size: 10)).foregroundStyle(.secondary))
                }
            }
            .frame(width: 176, height: 176)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    var updateStatusText: LocalizedStringKey {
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
            try await UpdateChecker.installDownloadedUpdate(zipURL: zipURL)
            updateStatus = .installing
            try? await Task.sleep(nanoseconds: 400_000_000)
            NSApp.terminate(nil)
        } catch let error as UpdateChecker.CheckError {
            updateStatus = .failed(Localized.text(error.errorDescription ?? "安装更新失败"))
        } catch {
            updateStatus = .failed(Localized.format("安装更新失败：%@", error.localizedDescription))
        }
    }

    /// 打开「关于」页时后台静默检查一次；已经有结果（可用 / 已是最新 / 失败）就不覆盖。
    @MainActor
    func autoCheckUpdatesIfNeeded() async {
        guard !didAutoCheckUpdateOnce else { return }
        didAutoCheckUpdateOnce = true
        guard case .idle = updateStatus else { return }
        await checkForUpdates()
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
            updateStatus = .failed(Localized.text(error.errorDescription ?? "检查更新失败"))
        } catch {
            updateStatus = .failed(Localized.format("检查更新失败：%@", error.localizedDescription))
        }
    }
}
