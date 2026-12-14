import SwiftUI
import AppKit
import ApplicationServices
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable private var store = SettingsStore.shared

    @State private var permissionTick = 0
    @State private var takeoverEnabled = SystemCmdTabTakeover.isDisabled()
    @State private var showRestartAlert = false
    @State private var launchError: String?
    @State private var updateStatus: UpdateStatus = .idle
    @State private var showAppPicker = false
    @State private var showFilterHelp = false
    @State private var selectedTab: SettingsTab? = .appearance

    private var accessibilityGranted: Bool {
        _ = permissionTick
        return AXBridge.isTrusted(prompt: false)
    }

    private var screenRecordingGranted: Bool {
        _ = permissionTick
        return CGPreflightScreenCaptureAccess()
    }

    var body: some View {
        HStack(spacing: 0) {
            List(selection: $selectedTab) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.icon)
                        .padding(.vertical, 2)
                        .tag(tab)
                }
            }
            .listStyle(.sidebar)
            .frame(width: 170)

            Divider()

            Form {
                switch selectedTab ?? .appearance {
                case .appearance:
                    appearanceSection
                case .layout:
                    sizeSection
                case .hotkey:
                    hotkeySection
                case .behavior:
                    behaviorSection
                case .filter:
                    filterSection
                case .permissions:
                    permissionSection
                case .about:
                    aboutSection
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 700, minHeight: 300)
        .alert("系统快捷键已修改", isPresented: $showRestartAlert) {
            Button("重启 Dock") {
                SystemCmdTabTakeover.restartDock()
            }
            Button("稍后", role: .cancel) {}
        } message: {
            Text("重启 Dock 后生效；如果 ⌘Tab 仍被系统占用，请重新登录 macOS。接管期间请保持本 App 运行。")
        }
        .alert("无法更新开机自启动", isPresented: Binding(
            get: { launchError != nil },
            set: { if !$0 { launchError = nil } }
        )) {
            Button("好", role: .cancel) { launchError = nil }
        } message: {
            Text(launchError ?? "")
        }
    }

    // MARK: - 外观

    private var appearanceSection: some View {
        Section("外观") {
            Picker("玻璃类型", selection: $store.settings.glassKind) {
                ForEach(GlassKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            Toggle("使用 Clear 液态玻璃", isOn: $store.settings.liquidStyleClear)
                .disabled(store.settings.glassKind == .frosted)

            Picker("色调", selection: $store.settings.tint) {
                ForEach(GlassTint.allCases) { tint in
                    Text(tint.title).tag(tint)
                }
            }

            Picker("焦点样式", selection: $store.settings.focusStyle) {
                ForEach(FocusStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("圆角")
                Slider(value: $store.settings.cornerRadius, in: 8...36, step: 1)
                Text("\(Int(store.settings.cornerRadius)) pt")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 46, alignment: .trailing)
            }

            GlassContainer(
                kind: store.settings.glassKind,
                liquidClear: store.settings.liquidStyleClear,
                cornerRadius: CGFloat(store.settings.cornerRadius),
                tint: store.settings.tint.color
            ) {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.on.rectangle")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("预览效果")
                            .font(.system(size: 12, weight: .semibold))
                        Text("毛玻璃 / 液态玻璃实时切换")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
            }
            .frame(height: 86)
            .id("preview-\(store.settings.glassKind.rawValue)-\(store.settings.liquidStyleClear)-\(store.settings.tint.rawValue)")
        }
    }

    // MARK: - 尺寸

    private var sizeSection: some View {
        Section("排列与尺寸") {
            Picker("排列方向", selection: $store.settings.layout) {
                ForEach(LayoutOrientation.allCases) { orientation in
                    Text(orientation.title).tag(orientation)
                }
            }
            .pickerStyle(.segmented)

            Picker("显示内容", selection: $store.settings.displayStyle) {
                ForEach(DisplayStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)

            Picker("切换单位", selection: $store.settings.grouping) {
                ForEach(GroupingMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text("「按应用」每个应用只出现一次，激活其最前面的窗口。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            Text("「仅图标」只显示应用图标与窗口标题，不加载窗口缩略图。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Text("显示大小")
                Slider(
                    value: Binding(
                        get: { Double(store.settings.displayScalePercent) },
                        set: { store.settings.displayScalePercent = Int($0.rounded()) }
                    ),
                    in: 70...150,
                    step: 5
                )
                Text("\(store.settings.displayScalePercent)%")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
                Button("重置") {
                    store.settings.displayScalePercent = 100
                }
                .buttonStyle(.link)
                .disabled(store.settings.displayScalePercent == 100)
            }

            Text("横向和纵向都根据窗口数量自动适配；百分比同时影响图标、文字和面板尺寸。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 快捷键

    private var filterSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("过滤规则")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button {
                    showFilterHelp.toggle()
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("过滤规则说明")
                .focusEffectDisabled()
                .popover(isPresented: $showFilterHelp, arrowEdge: .bottom) {
                    Text("被忽略的应用不会出现在切换器中。修改后下次唤起切换器时生效。")
                        .font(.system(size: 11))
                        .frame(width: 210)
                        .padding(12)
                }
            }

            Divider()

            Text("忽略的应用列表")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            ignoredAppsCard
        }
        .padding(.vertical, 4)
    }

    private var appRules: [FilterRule] {
        store.settings.filterRules.filter { $0.kind == .appName || $0.kind == .bundleID }
    }

    private var ignoredAppsCard: some View {
        VStack(spacing: 0) {
            ForEach(appRules) { rule in
                appRuleRow(rule)
                Divider().padding(.leading, 58)
            }

            HStack {
                Text("已忽略 \(appRules.count) 个应用")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    showAppPicker.toggle()
                } label: {
                    Label("添加应用…", systemImage: "plus")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $showAppPicker, arrowEdge: .bottom) {
                    appPickerPopover
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func appRuleRow(_ rule: FilterRule) -> some View {
        let app = appMatching(rule)
        let name = app?.localizedName ?? rule.pattern
        let bundleID = rule.bundleIdentifier ?? app?.bundleIdentifier
            ?? (rule.kind == .bundleID ? rule.pattern : "")
        let icon = app?.icon ?? iconForBundleID(bundleID)
            ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()

        return HStack(spacing: 12) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 15, weight: .semibold))
                if !bundleID.isEmpty {
                    Text(bundleID)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            Button {
                let ruleID = rule.id
                DispatchQueue.main.async {
                    store.settings.filterRules.removeAll { $0.id == ruleID }
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
            .help("移除")
            .focusEffectDisabled()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func appMatching(_ rule: FilterRule) -> NSRunningApplication? {
        let apps = filterableApplications
        if let bundleID = rule.bundleIdentifier,
           let app = apps.first(where: { $0.bundleIdentifier == bundleID }) {
            return app
        }
        switch rule.kind {
        case .bundleID:
            return apps.first { $0.bundleIdentifier == rule.pattern }
        case .appName:
            return apps.first { $0.localizedName?.caseInsensitiveCompare(rule.pattern) == .orderedSame }
        case .windowTitle:
            return nil
        }
    }

    private func iconForBundleID(_ bundleID: String) -> NSImage? {
        guard !bundleID.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    private var filterableApplications: [NSRunningApplication] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let candidates = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID
        }

        var seen = Set<String>()
        return candidates
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
            .filter { app in
                let key = app.bundleIdentifier ?? app.localizedName ?? "\(app.processIdentifier)"
                return seen.insert(key).inserted
            }
    }

    private func addFilterRule(for app: NSRunningApplication) {
        guard let name = app.localizedName, !name.isEmpty else { return }
        addFilterRule(name: name, bundleID: app.bundleIdentifier)
    }

    private func addFilterRule(name: String, bundleID: String?) {
        let exists = store.settings.filterRules.contains {
            ($0.kind == .appName && $0.pattern.caseInsensitiveCompare(name) == .orderedSame)
                || (bundleID != nil && $0.bundleIdentifier == bundleID)
        }
        guard !exists else { return }
        store.settings.filterRules.append(
            FilterRule(kind: .appName, pattern: name, bundleIdentifier: bundleID)
        )
    }

    private var appPickerPopover: some View {
        let apps = filterableApplications
        let listHeight = min(max(CGFloat(apps.count) * 44 + 8, 60), 320)

        return VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 2) {
                    if apps.isEmpty {
                        Text("没有正在运行的应用")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(apps, id: \.processIdentifier) { app in
                            AppPickerRow(app: app) {
                                addFilterRule(for: app)
                                showAppPicker = false
                            }
                        }
                    }
                }
                .padding(6)
            }
            .frame(height: listHeight)

            Divider()

            Button {
                chooseApplicationsFromFinder()
            } label: {
                Label("从访达选择应用…", systemImage: "folder")
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 240)
        .focusEffectDisabled()
    }

    /// 从访达选择未运行的应用加入过滤规则。
    private func chooseApplicationsFromFinder() {
        let panel = NSOpenPanel()
        panel.title = "选择要忽略的应用"
        panel.prompt = "添加"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

        guard panel.runModal() == .OK else { return }

        let ownBundleID = Bundle.main.bundleIdentifier
        for url in panel.urls {
            let bundleID = Bundle(url: url)?.bundleIdentifier
            if let bundleID, bundleID == ownBundleID { continue }
            let name = FileManager.default.displayName(atPath: url.path)
            addFilterRule(name: name, bundleID: bundleID)
        }
        showAppPicker = false
    }

    private var hotkeySection: some View {
        Section("快捷键") {
            Text("主快捷键")
                .font(.system(size: 11, weight: .semibold))
            HotkeyRecorderView(combo: $store.settings.hotkey)
            Picker("呼出范围", selection: $store.settings.hotkeyScope) {
                ForEach(ListScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }

            Divider()

            Toggle("启用第二快捷键", isOn: $store.settings.secondaryHotkeyEnabled)
            if store.settings.secondaryHotkeyEnabled {
                Text("第二快捷键")
                    .font(.system(size: 11, weight: .semibold))
                HotkeyRecorderView(
                    combo: $store.settings.secondaryHotkey,
                    defaultCombo: .rightCommandTab
                )
                Picker("呼出范围", selection: $store.settings.secondaryScope) {
                    ForEach(ListScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                Text("默认左 ⌘Tab 显示全部窗口，右 ⌘Tab 只显示指示灯亮的窗口（未被 ⌘M 最小化、未被 ⌘H 隐藏）。两个快捷键和各自的范围都可以更改。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            ReverseKeyRecorderView(
                keyCode: $store.settings.reverseKeyCode,
                modifiers: store.settings.hotkey.modifierFlags,
                mainKeyCode: store.settings.hotkey.keyCode
            )

            Text("反向切换键沿用主快捷键的修饰键：按住修饰键时，Tab 向下切换，反向键向上切换。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(
                "接管系统 ⌘Tab（关闭 macOS 应用切换器）",
                isOn: Binding(
                    get: { takeoverEnabled },
                    set: { applyTakeover($0) }
                )
            )

            Text("开启后会自动把主快捷键改为左 ⌘Tab，并关闭系统自带切换器；需要重启 Dock 或重新登录 macOS 才能生效。接管期间请保持本 App 运行。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if takeoverEnabled {
                HStack {
                    Button("重启 Dock 立即生效") {
                        SystemCmdTabTakeover.restartDock()
                    }
                    Spacer()
                    Text("已接管 ⌘Tab")
                        .font(.system(size: 10))
                        .foregroundStyle(.green)
                }
            }

            Text("默认 ⌥⇥：按住 Option 连按 Tab 循环，松开 Option 激活。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func applyTakeover(_ enabled: Bool) {
        guard SystemCmdTabTakeover.setDisabled(enabled) else {
            NSSound.beep()
            return
        }
        takeoverEnabled = enabled

        if enabled {
            store.settings.hotkey = .leftCommandTab
        } else if store.settings.hotkey.isCommandTab {
            store.settings.hotkey = .default
        }

        showRestartAlert = true
    }

    // MARK: - 行为

    private var launchAtLoginBinding: Binding<Bool> {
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

    private var behaviorSection: some View {
        Section("行为") {
            Toggle("显示最小化窗口", isOn: $store.settings.showMinimized)
            Toggle("显示已隐藏的应用窗口", isOn: $store.settings.showHiddenApps)
            Toggle("显示其它 Space 的窗口", isOn: $store.settings.showOtherSpaces)
            Toggle("显示前台指示灯", isOn: $store.settings.showFrontmostIndicator)

            Text("在未被 ⌘M 最小化、也未被 ⌘H 隐藏的窗口上显示一个小圆点，类似 Dock 的运行指示灯。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("⌘Delete 快速关闭", isOn: $store.settings.quickCloseEnabled)
            Text("面板打开时按住 ⌘ 再按 Delete，关闭当前选中的窗口；选中的是无窗口应用时直接退出该应用。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("显示在菜单栏", isOn: $store.settings.showInMenuBar)
            Toggle("显示在 Dock", isOn: $store.settings.showInDock)

            Text("两个位置可同时开启；都关闭时仍可通过快捷键使用。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("开机自启动", isOn: launchAtLoginBinding)

            Text("首次开启后，如系统提示需要批准，请在「系统设置 → 通用 → 登录项」中允许。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("排序方式", selection: $store.settings.sortMode) {
                ForEach(SortMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        }
    }

    // MARK: - 权限

    private var permissionSection: some View {
        Section("权限") {
            permissionRow(title: "辅助功能", granted: accessibilityGranted) {
                _ = AXBridge.isTrusted(prompt: true)
                openSystemSettings(path: "Privacy_Accessibility")
            }

            permissionRow(title: "屏幕录制", granted: screenRecordingGranted) {
                CGRequestScreenCaptureAccess()
                openSystemSettings(path: "Privacy_ScreenCapture")
            }

            HStack {
                Button("刷新权限状态") {
                    permissionTick &+= 1
                }
                Button("在访达中显示 App") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
                Spacer()
                Text("授权后请重启 App；若仍显示未授权，请先在系统设置中移除旧条目，再添加当前 App。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private func permissionRow(title: String, granted: Bool, request: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? Color.green : Color.orange)
            Text(title)
            Spacer()
            Text(granted ? "已授权" : "未授权")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if !granted {
                Button("去授权", action: request)
                    .buttonStyle(.bordered)
            }
        }
    }

    private func openSystemSettings(path: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(path)") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - 关于

    private var aboutSection: some View {
        Section("关于") {
            HStack {
                Text("TabCraft")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(UpdateChecker.currentVersion)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text("macOS 14+ 原生窗口切换器 · 纵向窗口列表 · 液态 / 毛玻璃外观")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("检查更新") {
                    Task { await checkForUpdates() }
                }
                .disabled(isUpdating)

                if updateStatus == .checking {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()
            }

            updateStatusView
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateStatus {
        case .idle, .checking:
            EmptyView()
        case .upToDate:
            Text("已是最新版本")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        case .available(let release):
            HStack(spacing: 8) {
                Text("发现新版本 \(release.version)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                if release.downloadURL != nil {
                    Button("下载并安装") {
                        Task { await downloadAndInstall(release) }
                    }
                    .buttonStyle(.link)
                }

                Button("前往下载") {
                    NSWorkspace.shared.open(release.pageURL)
                }
                .buttonStyle(.link)
            }
        case .downloading(let release):
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("正在下载 \(release.version)…")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        case .installing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("正在安装，应用即将重启…")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Text(message)
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var isUpdating: Bool {
        switch updateStatus {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    @MainActor
    private func downloadAndInstall(_ release: UpdateChecker.Release) async {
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
    private func checkForUpdates() async {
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

private enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case available(UpdateChecker.Release)
    case downloading(UpdateChecker.Release)
    case installing
    case failed(String)
}

private struct AppPickerRow: View {
    let app: NSRunningApplication
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon = app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: "app")
                        .frame(width: 20, height: 20)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(app.localizedName ?? "未知应用")
                        .font(.system(size: 12))
                        .lineLimit(1)

                    if let bundleID = app.bundleIdentifier {
                        Text(bundleID)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}

private enum SettingsTab: String, CaseIterable, Hashable, Identifiable {
    case appearance
    case layout
    case hotkey
    case behavior
    case filter
    case permissions
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "外观"
        case .layout: return "排列与尺寸"
        case .hotkey: return "快捷键"
        case .behavior: return "行为"
        case .filter: return "过滤规则"
        case .permissions: return "权限"
        case .about: return "关于"
        }
    }

    var icon: String {
        switch self {
        case .appearance: return "paintbrush"
        case .layout: return "rectangle.3.group"
        case .hotkey: return "keyboard"
        case .behavior: return "slider.horizontal.3"
        case .filter: return "line.3.horizontal.decrease.circle"
        case .permissions: return "lock.shield"
        case .about: return "info.circle"
        }
    }
}
