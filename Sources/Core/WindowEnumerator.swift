import AppKit
import ApplicationServices

struct EnumerationResult {
    let items: [WindowItem]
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

    private struct CGWindowInfo {
        let id: CGWindowID
        let pid: pid_t
        let title: String
        let frame: CGRect
        let isOnScreen: Bool
    }

    private struct AXWindowRecord: @unchecked Sendable {
        let element: AXUIElement
        let windowID: CGWindowID?
        let title: String
        let subrole: String?
        let frame: CGRect?
        let isMinimized: Bool
    }

    private var cachedItems: [WindowItem] = []
    private var cachedAt: Date?

    /// 最近一次枚举结果，用于下次唤起时先渲染，再后台校准。
    /// 缓存有效期给得比较长：列表只是首帧的占位，后台枚举回来立刻校准，
    /// 过期得太快会让闲置一分钟后的每次唤起都退回「正在读取窗口…」。
    func recentItems(maxAge: TimeInterval = 600) -> [WindowItem]? {
        guard let cachedAt, Date().timeIntervalSince(cachedAt) <= maxAge, !cachedItems.isEmpty else { return nil }
        return cachedItems
    }

    /// 合成窗口号的最高位标记：真实窗口号不会出现这一位。
    private nonisolated static let syntheticIDFlag: CGWindowID = 0x8000_0000

    /// 该窗口号是否仍存在于 WindowServer（包括最小化与其它 Space 的窗口）。
    /// 查询失败时按存在处理，避免因系统瞬时异常拦截正常切换。
    nonisolated static func containsWindow(id: CGWindowID) -> Bool {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return true
        }
        return list.contains { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
    }

    /// 本程序自己无标题的窗口（切换器面板）：需要排除，设置窗口有标题所以仍会列出。
    private func isOwnUntitledWindow(pid: pid_t, title: String) -> Bool {
        pid == getpid() && title.isEmpty
    }

    func enumerate() async -> EnumerationResult {
        let settings = SettingsStore.shared.settings
        let usableApplications = regularApplications()
        let applicationByPID = Dictionary(
            usableApplications.map { ($0.processIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // CGWindowList 是本地 WindowServer 查询，不需要 ScreenCaptureKit 冷启动，列表可以立即出来。
        var surfaces: [CGWindowInfo] = []
        for window in cgWindows() {
            guard let application = applicationByPID[window.pid] else { continue }
            if isOwnUntitledWindow(pid: window.pid, title: window.title) { continue }
            guard !excludedBundleIDs.contains(application.bundleIdentifier ?? "") else { continue }
            surfaces.append(window)
        }
        let surfacesByID = Dictionary(surfaces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let surfacesAvailable = !surfaces.isEmpty

        // 辅助功能查询放到后台并发执行，避免阻塞主线程；只查有真实窗口的应用。
        let axCandidatePIDs = Array(Set(surfaces.map { $0.pid }))
        let axResult = await Self.fetchAXRecords(pids: axCandidatePIDs)
        let axRecordsByPID = axResult.records

        // AX 对所有候选应用都“成功返回空窗口”，同时 WindowServer 里没有任何上屏窗口，
        // 更像是锁屏、空间切换期间的系统性异常，而不是真的所有窗口都被关闭。
        // 这种情况下不能把离屏窗口整批当幽灵删掉，否则面板会出现「没有可切换的窗口」。
        let suspectAXUnavailable = !axCandidatePIDs.isEmpty
            && axCandidatePIDs.allSatisfy { axResult.emptyPIDs.contains($0) }
            && !surfaces.contains { $0.isOnScreen }

        // 按应用探测窗口能力：AX 能映射到真实窗口的应用视为 AX 可信，否则为不透明应用。
        let capabilitiesByPID: [pid_t: AppWindowCapability] = axRecordsByPID.reduce(into: [:]) { result, entry in
            let hasMapped = entry.value.contains { record in
                guard let id = record.windowID else { return false }
                return surfacesByID[id] != nil
            }
            result[entry.key] = AppWindowCapability(hasMappedAXWindow: hasMapped)
        }

        var itemsByPID: [pid_t: [WindowItem]] = [:]
        /// 每个应用真实拥有的窗口数：在所有显示偏好过滤之前统计，
        /// 供 ⌘⌫ 判断「单窗口应用」使用，避免显示偏好把多窗口应用变窄成一条。
        var realWindowCountByPID: [pid_t: Int] = [:]
        var representedFingerprints = Set<String>()
        /// 每个应用里已经被 CG 窗口占用的 AX 记录下标，避免同一条记录被匹配给多个窗口。
        var claimedAXIndices: [pid_t: Set<Int>] = [:]

        // 1) CGWindowList 提供的窗口（包含其它 Space）。
        for window in surfaces {
            guard let application = applicationByPID[window.pid] else { continue }

            // AX 明确返回没有窗口时，WindowServer 里残留的离屏条目是 ⌘W 关闭后的幽灵窗口，直接丢弃。
            // 但 AX 不透明应用（剪映、微信等）本来就永远返回空窗口，它们停在其它桌面的窗口不是幽灵：
            // 只有 AX 可信应用的离屏窗口、或者连标题都没有的离屏窗口，才按幽灵处理。
            if !window.isOnScreen, !application.isHidden, !suspectAXUnavailable,
               axResult.emptyPIDs.contains(window.pid),
               capabilitiesByPID[window.pid] == .accessibility
                   || window.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }

            let records = axRecordsByPID[window.pid] ?? []
            var claimedIndices = claimedAXIndices[window.pid] ?? []
            let recordIndex = AXWindowMatcher.matchIndex(
                windowID: window.id,
                title: window.title,
                frame: window.frame,
                records: records.map {
                    AXWindowMatcher.Record(windowID: $0.windowID, title: $0.title, frame: $0.frame)
                },
                claimed: claimedIndices
            )
            if let index = recordIndex {
                claimedIndices.insert(index)
                claimedAXIndices[window.pid] = claimedIndices
            }
            let record = recordIndex.map { records[$0] }

            // 应用被系统隐藏时 AX 往往返回空窗口列表，只能靠 CG 离屏条目兜底；
            // 此时用更严格的尺寸排除保存面板附件之类的辅助窗口（如 684×64 的条状面板）。
            if !window.isOnScreen, application.isHidden, record == nil,
               window.frame.width < 200 || window.frame.height < 100 {
                continue
            }

            let capability = capabilitiesByPID[window.pid] ?? .screenCaptureOnly
            if AppCompatibility.isHiddenAuxiliaryWindow(
                capability: capability,
                hasAXRecord: record != nil,
                isOnScreen: window.isOnScreen
            ) {
                continue
            }

            let cgTitle = window.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = cgTitle.isEmpty ? (record?.title ?? "") : cgTitle

            // 无标题窗口只有在能对应到正常层的 AX 标准窗口或对话框时才保留，避免列出工具面板与浮层。
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !AppCompatibility.keepsUntitledWindow(
                   hasAXRecord: record != nil,
                   subrole: record?.subrole
               ) {
                continue
            }

            let item = WindowItem(
                id: "\(window.pid)-\(window.id)",
                windowID: window.id,
                pid: window.pid,
                title: title,
                appName: application.localizedName ?? "未知应用",
                appIcon: application.icon,
                frame: window.frame,
                isOnScreen: window.isOnScreen,
                isMinimized: record?.isMinimized ?? false,
                axElement: record?.element,
                app: application,
                isStateUnverified: record == nil && (capabilitiesByPID[window.pid] ?? .screenCaptureOnly) == .screenCaptureOnly
            )

            if item.isMinimized {
                realWindowCountByPID[window.pid, default: 0] += 1
                if !settings.showMinimized { continue }
            } else if !item.isOnScreen {
                realWindowCountByPID[window.pid, default: 0] += 1
                if application.isHidden {
                    if !settings.showHiddenApps { continue }
                } else if !settings.showOtherSpaces {
                    continue
                }
            } else {
                realWindowCountByPID[window.pid, default: 0] += 1
            }

            itemsByPID[window.pid, default: []].append(item)
            representedFingerprints.insert(fingerprint(pid: window.pid, title: title, frame: window.frame))
        }

        // 2) AX 补充：最小化窗口或 CGWindowList 未返回的窗口。
        for (pid, records) in axRecordsByPID {
            guard let application = applicationByPID[pid] else { continue }
            let claimed = claimedAXIndices[pid] ?? []
            for (index, record) in records.enumerated() {
                // 已经匹配到 CG 窗口的记录不再补一条，避免同一窗口出现两次。
                if claimed.contains(index) { continue }
                if let id = record.windowID, surfacesByID[id] != nil { continue }

                let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if title.isEmpty && record.subrole != "AXStandardWindow" { continue }
                // 本程序只列出设置窗口，排除无标题的切换器面板。
                if isOwnUntitledWindow(pid: pid, title: title) { continue }

                // 保持原有行为：AX 补充的未知/系统弹窗/浮动窗口始终不显示。
                if let subrole = record.subrole,
                   ["AXUnknown", "AXSystemDialog", "AXFloatingWindow", "AXDialog", "AXSheet"].contains(subrole) {
                    continue
                }

                let frame = record.frame ?? .zero
                let key = fingerprint(pid: pid, title: title, frame: frame)
                if representedFingerprints.contains(key) { continue }

                // 确认为真实窗口后再计数，之后才按显示偏好决定要不要列出来。
                realWindowCountByPID[pid, default: 0] += 1

                if record.isMinimized {
                    if !settings.showMinimized { continue }
                } else {
                    if application.isHidden && !settings.showHiddenApps { continue }
                    if surfacesAvailable && !settings.showOtherSpaces { continue }
                }

                let windowID = record.windowID ?? syntheticWindowID(pid: pid, sequence: index)
                let item = WindowItem(
                    id: "\(pid)-\(windowID)-ax",
                    windowID: windowID,
                    pid: pid,
                    title: title,
                    appName: application.localizedName ?? "未知应用",
                    appIcon: application.icon,
                    frame: frame,
                    isOnScreen: surfacesAvailable ? false : !record.isMinimized,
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

        // 2.6) 仍在运行但已经没有任何窗口的应用：保留一条应用级条目。
        // 否则 ⌘W 关闭最后一个窗口后，该应用会从列表里彻底消失，无法再切回。
        for application in usableApplications
        where application.processIdentifier != getpid() && itemsByPID[application.processIdentifier] == nil {
            let pid = application.processIdentifier
            itemsByPID[pid] = [
                WindowItem(
                    id: "app-\(pid)",
                    windowID: syntheticWindowID(pid: pid, sequence: 0),
                    pid: pid,
                    title: "",
                    appName: application.localizedName ?? "未知应用",
                    appIcon: application.icon,
                    frame: .zero,
                    isOnScreen: false,
                    isMinimized: false,
                    axElement: nil,
                    app: application,
                    isAppOnly: true
                )
            ]
        }

        // 3) 按应用 MRU / 名称排序。
        let appOrder: [pid_t]
        if settings.sortMode == .name {
            appOrder = itemsByPID.keys.sorted {
                appName(for: $0, applications: applicationByPID) < appName(for: $1, applications: applicationByPID)
            }
        } else {
            appOrder = itemsByPID.keys.sorted {
                let left = AppMRUTracker.shared.rank(of: $0)
                let right = AppMRUTracker.shared.rank(of: $1)
                if left != right { return left < right }
                // 从未激活过的应用 rank 相同，用名称兜底，避免列表顺序每次抖动。
                return appName(for: $0, applications: applicationByPID)
                    < appName(for: $1, applications: applicationByPID)
            }
        }

        var items: [WindowItem] = []
        for pid in appOrder {
            var windows = itemsByPID[pid] ?? []
            if settings.sortMode == .name {
                windows.sort { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
            } else {
                // 应用内按窗口级 MRU 排：最近真正用过的窗口排在前面。
                // 没有记录过的窗口 rank 相同，靠原下标兜底，避免顺序抖动。
                windows = windows.enumerated().sorted { lhs, rhs in
                    let left = WindowMRUTracker.shared.rank(pid: lhs.element.pid, title: lhs.element.displayTitle)
                    let right = WindowMRUTracker.shared.rank(pid: rhs.element.pid, title: rhs.element.displayTitle)
                    if left != right { return left < right }
                    return lhs.offset < rhs.offset
                }.map(\.element)
            }
            items.append(contentsOf: windows.map { window in
                var window = window
                window.appWindowCount = realWindowCountByPID[window.pid] ?? 0
                return window
            })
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
                    app: representative.app,
                    isAppOnly: representative.isAppOnly,
                    isStateUnverified: representative.isStateUnverified,
                    appWindowCount: representative.appWindowCount
                )
            }
        }

        cachedItems = items
        cachedAt = Date()
        return EnumerationResult(items: items)
    }

    private func cgWindows() -> [CGWindowInfo] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        return list.compactMap { info in
            guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value, id != 0 else { return nil }
            guard let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0 else { return nil }
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { return nil }
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            guard frame.width >= 80, frame.height >= 40 else { return nil }
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            guard alpha > 0.01 else { return nil }

            return CGWindowInfo(
                id: id,
                pid: pid,
                title: (info[kCGWindowName as String] as? String) ?? "",
                frame: frame,
                isOnScreen: (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false
            )
        }
    }

    private func regularApplications() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { application in
            application.activationPolicy == .regular
                && application.bundleIdentifier.map { !excludedBundleIDs.contains($0) } ?? true
        }
    }

    private nonisolated static func fetchAXRecords(pids: [pid_t]) async -> (records: [pid_t: [AXWindowRecord]], emptyPIDs: Set<pid_t>) {
        await withTaskGroup(of: (pid_t, [AXWindowRecord], Bool).self) { group in
            for pid in pids {
                group.addTask {
                    let result = axRecords(for: pid)
                    return (pid, result.records, result.isEmptySuccess)
                }
            }
            var records: [pid_t: [AXWindowRecord]] = [:]
            var emptyPIDs = Set<pid_t>()
            for await (pid, value, isEmptySuccess) in group {
                if !value.isEmpty {
                    records[pid] = value
                } else if isEmptySuccess {
                    emptyPIDs.insert(pid)
                }
            }
            return (records, emptyPIDs)
        }
    }

    private nonisolated static func axRecords(for pid: pid_t) -> (records: [AXWindowRecord], isEmptySuccess: Bool) {
        let result = AXBridge.windowsWithStatus(of: pid)
        let windows = result.windows
        guard !windows.isEmpty else { return ([], result.succeeded) }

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
        return (records, false)
    }

    private func appName(for pid: pid_t, applications: [pid_t: NSRunningApplication]) -> String {
        applications[pid]?.localizedName ?? ""
    }

    private func fingerprint(pid: pid_t, title: String, frame: CGRect) -> String {
        "\(pid)|\(title)|\(Int(frame.origin.x.rounded()))|\(Int(frame.origin.y.rounded()))|\(Int(frame.width.rounded()))|\(Int(frame.height.rounded()))"
    }

    private func syntheticWindowID(pid: pid_t, sequence: Int) -> CGWindowID {
        // AX 拿不到真实窗口号时用的占位值：高位打标记便于识别，
        // pid 与序号保证同一窗口每次枚举都得到同一个值（否则 SwiftUI 身份与缩略图缓存键会一直变）。
        Self.syntheticIDFlag
            | ((UInt32(truncatingIfNeeded: pid) & 0xFFFF) << 12)
            | (UInt32(truncatingIfNeeded: sequence) & 0xFFF)
    }

    /// 合成窗口号：WindowServer 里查不到，不能拿它去校验窗口是否仍然存在。
    nonisolated static func isSynthetic(windowID: CGWindowID) -> Bool {
        windowID & syntheticIDFlag != 0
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
