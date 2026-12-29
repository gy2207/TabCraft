import SwiftUI
import AppKit

struct SettingsView: View {
    @Bindable var store = SettingsStore.shared

    @State var permissionTick = 0
    @State var launchError: String?
    @State var updateStatus: UpdateStatus = .idle
    @State var showAppPicker = false
    @State var selectedTab: SettingsTab = .appearance
    @State var authorAvatarImage: NSImage?
    @State var showDonateSheet = false
    /// 「高级」折叠区是否展开：默认收起，避免技术选项挤占常用设置。
    @State var showAdvanced = false


    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1)
            contentScroll
        }
        .frame(minWidth: 700, minHeight: 440)
        .appLocale(store.settings.appLanguage)
        .onAppear { RuntimeStats.shared.start() }
        .onDisappear { RuntimeStats.shared.stop() }
        .alert("无法更新开机自启动", isPresented: Binding(
            get: { launchError != nil },
            set: { if !$0 { launchError = nil } }
        )) {
            Button("好", role: .cancel) { launchError = nil }
        } message: {
            Text(launchError ?? "")
        }
    }

    // MARK: - 骨架

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                Button {
                    selectedTab = tab
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 16)
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: selectedTab == tab ? .medium : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(selectedTab == tab ? Color.primary : Color.secondary)
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(selectedTab == tab ? Color.primary.opacity(0.10) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }
            Spacer(minLength: 0)
            SidebarRuntimeFooter(store: store)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(width: 150)
    }

    var contentScroll: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 20) {
                    pageContent
                }
                .frame(maxWidth: 520, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    var pageContent: some View {
        switch selectedTab {
        case .appearance: appearancePage
        case .layout: layoutPage
        case .hotkey: hotkeyPage
        case .behavior: behaviorPage
        case .filter: filterPage
        case .permissions: permissionPage
        case .about: aboutPage
        }
    }

    /// 一组设置：小标题 + 一张卡片。
    func group<Content: View>(
        _ title: LocalizedStringKey,
        info: LocalizedStringKey? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                if let info {
                    InfoBadge(text: info)
                }
                Spacer(minLength: 0)
            }
            SettingsCard(content: content)
        }
    }
}
