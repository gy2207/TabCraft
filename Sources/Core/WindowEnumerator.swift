import AppKit
import ScreenCaptureKit
import ApplicationServices

struct EnumerationResult {
    let items: [WindowItem]
    let windows: [CGWindowID: SCWindow]
}

@MainActor
final class WindowEnumerator {
    private let excludedBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowManager",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.systemuiserver",
        "com.apple.Spotlight",
        "com.apple.loginwindow",
        "com.apple.universalcontrol",
        "com.apple.wallpaper.agent"
    ]

    private struct AXWindowRecord {
        let element: AXUIElement
        let windowID: CGWindowID?
        let title: String
        let subrole: String?
        let frame: CGRect?
        let isMinimized: Bool
    }

    func enumerate() async -> EnumerationResult {
        let usableApplications = regularApplications()
        let applicationByPID = Dictionary(uniqueKeysWithValues: usableApplications.map { ($0.processIdentifier, $0) })

        var shareableWindows: [SCWindow] = []
        var windowsByID: [CGWindowID: SCWindow] = [:]
        let settings = SettingsStore.shared.settings
        // 仅图标模式不需要缩略图，未授权屏幕录制时直接走 AX，避免弹出授权框。
        let canUseScreenCapture = settings.displayStyle == .thumbnail || CGPreflightScreenCaptureAccess()
        var sckAvailable = false

        if canUseScreenCapture,
           let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) {
            sckAvailable = true
            for window in content.windows {
                guard window.windowLayer == 0, window.windowID != 0 else { continue }
                guard window.frame.width >= 80, window.frame.height >= 40 else { continue }
                guard let owner = window.owningApplication else { continue }
                if owner.processID == getpid(), (window.title ?? "").isEmpty { continue }
                guard !excludedBundleIDs.contains(owner.bundleIdentifier) else { continue }
                guard applicationByPID[owner.processID] != nil else { continue }

                shareableWindows.append(window)
                windowsByID[window.windowID] = window
            }
        }

        let axRecordsByPID = axWindowsByPID(for: usableApplications)

        // 按应用探测窗口能力：AX 能映射到真实窗口的应用视为 AX 可信，否则为不透明应用。
        let capabilitiesByPID: [pid_t: AppWindowCapability] = axRecordsByPID.reduce(into: [:]) { result, entry in
            let hasMapped = entry.value.contains { record in
                guard let id = record.windowID else { return false }
                return windowsByID[id] != nil
            }
            result[entry.key] = AppWindowCapability(hasMappedAXWindow: hasMapped)
        }

        var itemsByPID: [pid_t: [WindowItem]] = [:]
        var representedFingerprints = Set<String>()

        // 1) ScreenCaptureKit 提供的窗口（包含其它 Space）。
        for window in shareableWindows {
            guard let owner = window.owningApplication else { continue }
            let pid = owner.processID
            guard let application = applicationByPID[pid] else { continue }

            let record = axRecordsByPID[pid]?.first(where: {
                if let id = $0.windowID { return id == window.windowID }
                guard let frame = $0.frame else { return false }
                return fingerprint(pid: pid, title: $0.title, frame: frame) == fingerprint(pid: pid, title: window.title ?? "", frame: window.frame)
            })

            let capability = capabilitiesByPID[pid] ?? .screenCaptureOnly
            if AppCompatibility.isHiddenAuxiliaryWindow(
                capability: capability,
                hasAXRecord: record != nil,
                isOnScreen: window.isOnScreen
            ) {
                continue
            }

            let sckTitle = (window.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = sckTitle.isEmpty ? (record?.title ?? "") : sckTitle

            // 无标题窗口只有在能对应到正常层的 AX 标准窗口或对话框时才保留，避免列出工具面板与浮层。
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !AppCompatibility.keepsUntitledWindow(
                   hasAXRecord: record != nil,
                   subrole: record?.subrole,
                   windowLayer: window.windowLayer
               ) {
                continue
            }

            let item = WindowItem(
                id: "\(pid)-\(window.windowID)",
                windowID: window.windowID,
                pid: pid,
                title: title,
                appName: application.localizedName ?? owner.applicationName,
                appIcon: application.icon,
                frame: window.frame,
                isOnScreen: window.isOnScreen,
                isMinimized: record?.isMinimized ?? false,
                axElement: record?.element,
                app: application
            )

            if item.isMinimized {
                if !settings.showMinimized { continue }
            } else if !item.isOnScreen {
                if application.isHidden {
                    if !settings.showHiddenApps { continue }
                } else if !settings.showOtherSpaces {
                    continue
                }
            }

            itemsByPID[pid, default: []].append(item)
            representedFingerprints.insert(fingerprint(pid: pid, title: title, frame: window.frame))
        }

        // 2) AX 补充：最小化窗口或 SCK 未返回的窗口。
        for (pid, records) in axRecordsByPID {
            guard let application = applicationByPID[pid] else { continue }
            for record in records {
                if let id = record.windowID, windowsByID[id] != nil { continue }
                if record.isMinimized {
                    if !settings.showMinimized { continue }
                } else {
                    if application.isHidden && !settings.showHiddenApps { continue }
                    if sckAvailable && !settings.showOtherSpaces { continue }
                }

                let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if title.isEmpty && record.subrole != "AXStandardWindow" { continue }
                // 本程序只列出设置窗口，排除无标题的切换器面板。
                if pid == getpid() && title.isEmpty { continue }

                // 保持原有行为：AX 补充的未知/系统弹窗/浮动窗口始终不显示。
                if let subrole = record.subrole,
                   ["AXUnknown", "AXSystemDialog", "AXFloatingWindow", "AXDialog", "AXSheet"].contains(subrole) {
                    continue
                }

                let frame = record.frame ?? .zero
                let key = fingerprint(pid: pid, title: title, frame: frame)
                if representedFingerprints.contains(key) { continue }

                let windowID = record.windowID ?? syntheticWindowID(pid: pid)
                let item = WindowItem(
                    id: "\(pid)-\(windowID)-ax",
                    windowID: windowID,
                    pid: pid,
                    title: title,
                    appName: application.localizedName ?? "未知应用",
                    appIcon: application.icon,
                    frame: frame,
                    isOnScreen: sckAvailable ? false : !record.isMinimized,
                    isMinimized: record.isMinimized,
                    axElement: record.element,
                    app: application
                )
                itemsByPID[pid, default: []].append(item)
                representedFingerprints.insert(key)
            }
        }

        // 2.5) 合并同名窗口：只针对拿不到 AX 窗口的应用（如微信）。
        // 同名窗口里若已有上屏项，丢弃离屏的幽灵项；全部离屏时只保留面积最大的一个。
        for (pid, windows) in itemsByPID {
            guard AppCompatibility.mergesSameTitleGhosts(capability: capabilitiesByPID[pid] ?? .screenCaptureOnly) else {
                continue
            }

            let candidates = windows.map { item in
                AppCompatibility.CompatibleWindow(
                    id: item.id,
                    title: item.title,
                    isOnScreen: item.isOnScreen,
                    hasAXElement: item.axElement != nil,
                    area: item.frame.width * item.frame.height
                )
            }
            let drop = AppCompatibility.ghostWindowIDsToDrop(candidates)
            if !drop.isEmpty {
                itemsByPID[pid] = windows.filter { !drop.contains($0.id) }
            }
        }

        // 3) 按应用 MRU / 名称排序。
        let appOrder: [pid_t]
        if settings.sortMode == .name {
            appOrder = itemsByPID.keys.sorted {
                appName(for: $0, applications: applicationByPID) < appName(for: $1, applications: applicationByPID)
            }
        } else {
            appOrder = itemsByPID.keys.sorted { AppMRUTracker.shared.rank(of: $0) < AppMRUTracker.shared.rank(of: $1) }
        }

        var items: [WindowItem] = []
        for pid in appOrder {
            var windows = itemsByPID[pid] ?? []
            if settings.sortMode == .name {
                windows.sort { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
            }
            items.append(contentsOf: windows)
        }

        let activeRules = settings.filterRules.filter {
            $0.enabled && !$0.pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if !activeRules.isEmpty {
            items.removeAll { item in
                activeRules.contains { matches($0, item: item) }
            }
        }

        if settings.grouping == .app {
            var groups: [pid_t: [WindowItem]] = [:]
            var order: [pid_t] = []
            for item in items {
                if groups[item.pid] == nil { order.append(item.pid) }
                groups[item.pid, default: []].append(item)
            }
            items = order.compactMap { pid in
                guard let group = groups[pid] else { return nil }
                let representative = group.first(where: { !$0.isMinimized }) ?? group[0]
                return WindowItem(
                    id: "app-\(pid)",
                    windowID: representative.windowID,
                    pid: pid,
                    title: "",
                    appName: representative.appName,
                    appIcon: representative.appIcon,
                    frame: representative.frame,
                    isOnScreen: representative.isOnScreen,
                    isMinimized: representative.isMinimized,
                    axElement: representative.axElement,
                    app: representative.app
                )
            }
        }

        return EnumerationResult(items: items, windows: windowsByID)
    }

    private func regularApplications() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { application in
            application.activationPolicy == .regular
                && application.bundleIdentifier.map { !excludedBundleIDs.contains($0) } ?? true
        }
    }

    private func axWindowsByPID(for applications: [NSRunningApplication]) -> [pid_t: [AXWindowRecord]] {
        var result: [pid_t: [AXWindowRecord]] = [:]
        for application in applications {
            let pid = application.processIdentifier
            let windows = AXBridge.windows(of: pid)
            guard !windows.isEmpty else { continue }

            var records: [AXWindowRecord] = []
            for window in windows {
                if let role = AXBridge.string(window, kAXRoleAttribute as CFString), role != kAXWindowRole as String {
                    continue
                }

                let title = AXBridge.string(window, kAXTitleAttribute as CFString) ?? ""
                let frame = AXBridge.frame(of: window)
                if let frame, frame.width < 80 || frame.height < 40 { continue }

                records.append(
                    AXWindowRecord(
                        element: window,
                        windowID: AXBridge.windowID(of: window),
                        title: title,
                        subrole: AXBridge.string(window, kAXSubroleAttribute as CFString),
                        frame: frame,
                        isMinimized: AXBridge.bool(window, kAXMinimizedAttribute as CFString) ?? false
                    )
                )
            }
            if !records.isEmpty {
                result[pid] = records
            }
        }
        return result
    }

    private func appName(for pid: pid_t, applications: [pid_t: NSRunningApplication]) -> String {
        applications[pid]?.localizedName ?? ""
    }

    private func fingerprint(pid: pid_t, title: String, frame: CGRect) -> String {
        "\(pid)|\(title)|\(Int(frame.origin.x.rounded()))|\(Int(frame.origin.y.rounded()))|\(Int(frame.width.rounded()))|\(Int(frame.height.rounded()))"
    }

    private func syntheticWindowID(pid: pid_t) -> CGWindowID {
        // 仅用于 SwiftUI 身份与缩略图缓存键，不会用于截图。
        CGWindowID(UInt32(truncatingIfNeeded: pid) &* 1000 &+ CGWindowID.random(in: 1...999))
    }

    private func matches(_ rule: FilterRule, item: WindowItem) -> Bool {
        let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty else { return false }

        let value: String
        switch rule.kind {
        case .appName:
            value = item.appName
        case .bundleID:
            value = item.app?.bundleIdentifier ?? ""
        case .windowTitle:
            value = item.title
        }

        return value.localizedCaseInsensitiveContains(pattern)
    }
}
