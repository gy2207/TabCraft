import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: - 过滤规则

    var filterPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group(
                "忽略的应用",
                info: "被忽略的应用不会出现在切换器中，修改在下次唤起时生效。"
            ) {
                if appRules.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                        Text("还没有忽略任何应用")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        addAppButton
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                } else {
                    ForEach(appRules) { rule in
                        appRuleRow(rule)
                        CardDivider()
                    }
                    HStack {
                        Text("已忽略 \(appRules.count) 个应用")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        addAppButton
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                }
            }
        }
    }

    var addAppButton: some View {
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

    var appRules: [FilterRule] {
        store.settings.filterRules.filter { $0.kind == .appName || $0.kind == .bundleID }
    }

    func appRuleRow(_ rule: FilterRule) -> some View {
        let app = appMatching(rule)
        let name = app?.localizedName ?? rule.pattern
        let bundleID = rule.bundleIdentifier ?? app?.bundleIdentifier
            ?? (rule.kind == .bundleID ? rule.pattern : "")
        let icon = app?.icon ?? iconForBundleID(bundleID)
            ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()

        return HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                if !bundleID.isEmpty {
                    Text(bundleID)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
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
                    .font(.system(size: 10, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
            .help("移除")
            .focusEffectDisabled()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    func appMatching(_ rule: FilterRule) -> NSRunningApplication? {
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

    func iconForBundleID(_ bundleID: String) -> NSImage? {
        guard !bundleID.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    var filterableApplications: [NSRunningApplication] {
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

    func addFilterRule(for app: NSRunningApplication) {
        guard let name = app.localizedName, !name.isEmpty else { return }
        addFilterRule(name: name, bundleID: app.bundleIdentifier)
    }

    func addFilterRule(name: String, bundleID: String?) {
        let exists = store.settings.filterRules.contains {
            ($0.kind == .appName && $0.pattern.caseInsensitiveCompare(name) == .orderedSame)
                || (bundleID != nil && $0.bundleIdentifier == bundleID)
        }
        guard !exists else { return }
        store.settings.filterRules.append(
            FilterRule(kind: .appName, pattern: name, bundleIdentifier: bundleID)
        )
    }

    var appPickerPopover: some View {
        let apps = filterableApplications
        let listHeight = min(max(CGFloat(apps.count) * 40 + 8, 60), 320)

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
    func chooseApplicationsFromFinder() {
        let panel = NSOpenPanel()
        panel.title = Localized.text("选择要忽略的应用")
        panel.prompt = Localized.text("添加")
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
}
