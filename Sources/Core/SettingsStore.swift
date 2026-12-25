import AppKit
import Observation

enum GlassKind: String, Codable, CaseIterable, Identifiable {
    case liquid
    case frosted

    var id: String { rawValue }
    var title: String { self == .liquid ? "液态玻璃" : "毛玻璃" }
}

enum GlassTint: String, Codable, CaseIterable, Identifiable {
    case none
    case blue
    case purple
    case graphite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无"
        case .blue: return "海蓝"
        case .purple: return "薄紫"
        case .graphite: return "石墨"
        }
    }

    var color: NSColor? {
        switch self {
        case .none: return nil
        case .blue: return NSColor.systemBlue.withAlphaComponent(0.28)
        case .purple: return NSColor.systemPurple.withAlphaComponent(0.28)
        case .graphite: return NSColor.quaternaryLabelColor
        }
    }
}

enum SortMode: String, Codable, CaseIterable, Identifiable {
    case recent
    case name

    var id: String { rawValue }
    var title: String { self == .recent ? "最近使用" : "按应用名称" }
}

/// 呼出面板后的输入方式：搜索关键词过滤、按应用字母直接跳转，或完全关闭输入。
enum InputMode: String, Codable, CaseIterable, Identifiable {
    case search
    case quickKey
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: return "搜索"
        case .quickKey: return "字母直达"
        case .off: return "关闭"
        }
    }
}

/// 面板出现的位置：跟随鼠标所在屏幕、固定主屏幕，或回到上次拖动的位置。
enum PanelScreenMode: String, Codable, CaseIterable, Identifiable {
    case mouse
    case mouseRemembering
    case main
    case lastPosition

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mouse: return "跟随鼠标"
        case .mouseRemembering: return "屏幕记忆"
        case .main: return "主屏幕"
        case .lastPosition: return "上次位置"
        }
    }
}

enum LayoutOrientation: String, Codable, CaseIterable, Identifiable {    case vertical
    case horizontal

    var id: String { rawValue }
    var title: String { self == .vertical ? "纵向" : "横向" }
}

enum DisplayStyle: String, Codable, CaseIterable, Identifiable {
    case thumbnail
    case icon

    var id: String { rawValue }
    var title: String { self == .thumbnail ? "缩略图" : "仅图标" }
}

enum GroupingMode: String, Codable, CaseIterable, Identifiable {
    case window
    case app

    var id: String { rawValue }
    var title: String { self == .window ? "按窗口" : "按应用" }
}

enum FocusStyle: String, Codable, CaseIterable, Identifiable {
    case light
    case deep

    var id: String { rawValue }
    var title: String { self == .light ? "浅色" : "深色" }
}

/// 菜单栏图标构图：箭头穿过 ⌘，或 ⌘ + 右下角斜箭头角标。
enum IconStyle: String, Codable, CaseIterable, Identifiable {
    case classic
    case passThrough
    case badge

    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return "经典线稿"
        case .passThrough: return "箭头穿过 ⌘"
        case .badge: return "⌘ + 角标"
        }
    }
}

/// App 图标（Dock 与关于页）构图：经典线稿、箭头穿过、⌘ + 角标。
enum AppIconStyle: String, Codable, CaseIterable, Identifiable {
    case classic
    case passThrough
    case badge

    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return "经典线稿"
        case .passThrough: return "箭头穿过 ⌘"
        case .badge: return "⌘ + 角标"
        }
    }
}

enum FilterRuleKind: String, Codable, CaseIterable, Identifiable {    case appName
    case bundleID
    case windowTitle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appName: return "应用名称"
        case .bundleID: return "Bundle ID"
        case .windowTitle: return "窗口标题"
        }
    }

    var placeholder: String {
        switch self {
        case .appName: return "应用名称，如 Finder"
        case .bundleID: return "Bundle ID，如 com.apple.finder"
        case .windowTitle: return "标题关键词"
        }
    }
}

struct FilterRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: FilterRuleKind = .appName
    var pattern: String = ""
    var enabled: Bool = true
    var bundleIdentifier: String? = nil
}


private enum LegacyDisplayScaleKeys: String, CodingKey {
    case displayScale
}

struct AppSettings: Codable {
    var hotkey: HotkeyCombo = .default
    /// 主快捷键呼出面板时的列表范围。
    var hotkeyScope: ListScope = .all
    /// 与主快捷键相同的修饰键搭配此键时反向切换。
    var reverseKeyCode: UInt16 = 50
    /// 第二快捷键（默认右 ⌘Tab），用于快速只看到指示灯亮的窗口。
    var secondaryHotkeyEnabled: Bool = true
    var secondaryHotkey: HotkeyCombo = .rightCommandTab
    var secondaryScope: ListScope = .litOnly
    var glassKind: GlassKind = .liquid
    var liquidStyleClear: Bool = false
    var tint: GlassTint = .none
    var cornerRadius: Double = 22
    var focusStyle: FocusStyle = .light
    var layout: LayoutOrientation = .vertical
    /// 面板出现在哪块屏幕。
    var panelScreenMode: PanelScreenMode = .mouse
    var displayStyle: DisplayStyle = .thumbnail
    /// 100 为标准大小，范围 70–150，按百分比缩放图标、文字与面板。
    var displayScalePercent: Int = 100
    var showFrontmostIndicator: Bool = true
    /// 列表里排除呼出面板前正在使用的那个窗口。
    var hideCurrentWindow: Bool = false
    /// 面板打开时，按住 ⌘ 再按 Delete 快速关闭当前选中项。
    var quickCloseEnabled: Bool = true
    /// 左右 ⌘ 同时按下时，松开修饰键不再收起面板，方便脱手操作。
    var holdPanelWithBothCommands: Bool = false
    var isEnabled: Bool = true
    /// 是否在菜单栏显示图标。
    var showInMenuBar: Bool = true
    /// 是否在 Dock 显示图标；两个位置可以同时开启。
    var showInDock: Bool = false
    /// 菜单栏图标的构图。
    var menuBarIconStyle: IconStyle = .passThrough
    /// App 图标（Dock 与关于页）的构图。
    var appIconStyle: AppIconStyle = .classic
    /// 是否开机自启动。
    var launchAtLogin: Bool = false
    var grouping: GroupingMode = .window
    /// 呼出后输入的处理方式：搜索关键词或按字母直达。
    var inputMode: InputMode = .search
    /// 字母直达时，只有一个候选的字母按下即切换，不再进入收窄列表。
    var quickKeyDirectSwitch: Bool = true
    var panelWidth: Double = 460
    var panelHeight: Double = 600
    var thumbnailWidth: Double = 190
    var rowHeight: Double = 96
    var autoHeight: Bool = true
    var showMinimized: Bool = true
    var showHiddenApps: Bool = true
    var showOtherSpaces: Bool = true
    var sortMode: SortMode = .recent
    var filterRules: [FilterRule] = []
    var hasShownPermissionAlert: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = AppSettings()
        hotkey = try container.decodeIfPresent(HotkeyCombo.self, forKey: .hotkey) ?? fallback.hotkey
        hotkeyScope = try container.decodeIfPresent(ListScope.self, forKey: .hotkeyScope) ?? fallback.hotkeyScope
        reverseKeyCode = try container.decodeIfPresent(UInt16.self, forKey: .reverseKeyCode) ?? fallback.reverseKeyCode
        secondaryHotkeyEnabled = try container.decodeIfPresent(Bool.self, forKey: .secondaryHotkeyEnabled) ?? fallback.secondaryHotkeyEnabled
        secondaryHotkey = try container.decodeIfPresent(HotkeyCombo.self, forKey: .secondaryHotkey) ?? fallback.secondaryHotkey
        secondaryScope = try container.decodeIfPresent(ListScope.self, forKey: .secondaryScope) ?? fallback.secondaryScope

        // 旧版本的主快捷键是全侧 ⌘Tab：迁移为左 ⌘Tab，把右侧留给第二快捷键。
        // 只在还没有第二快捷键字段的旧数据上做一次，之后用户可以自由改回「左右都触发」。
        if !container.contains(.secondaryHotkey),
           hotkey.keyCode == 48,
           hotkey.modifierFlags.contains(.command),
           hotkey.commandSide == .any {
            hotkey.commandSide = .left
        }
        glassKind = try container.decodeIfPresent(GlassKind.self, forKey: .glassKind) ?? fallback.glassKind
        liquidStyleClear = try container.decodeIfPresent(Bool.self, forKey: .liquidStyleClear) ?? fallback.liquidStyleClear
        tint = try container.decodeIfPresent(GlassTint.self, forKey: .tint) ?? fallback.tint
        cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? fallback.cornerRadius
        focusStyle = try container.decodeIfPresent(FocusStyle.self, forKey: .focusStyle) ?? fallback.focusStyle
        layout = try container.decodeIfPresent(LayoutOrientation.self, forKey: .layout) ?? fallback.layout
        panelScreenMode = try container.decodeIfPresent(PanelScreenMode.self, forKey: .panelScreenMode) ?? fallback.panelScreenMode
        displayStyle = try container.decodeIfPresent(DisplayStyle.self, forKey: .displayStyle) ?? fallback.displayStyle
        displayScalePercent = try container.decodeIfPresent(Int.self, forKey: .displayScalePercent) ?? fallback.displayScalePercent
        showFrontmostIndicator = try container.decodeIfPresent(Bool.self, forKey: .showFrontmostIndicator) ?? fallback.showFrontmostIndicator
        hideCurrentWindow = try container.decodeIfPresent(Bool.self, forKey: .hideCurrentWindow) ?? fallback.hideCurrentWindow
        quickCloseEnabled = try container.decodeIfPresent(Bool.self, forKey: .quickCloseEnabled) ?? fallback.quickCloseEnabled
        holdPanelWithBothCommands = try container.decodeIfPresent(Bool.self, forKey: .holdPanelWithBothCommands) ?? fallback.holdPanelWithBothCommands
        if !container.contains(.displayScalePercent),
           let legacy = try? decoder.container(keyedBy: LegacyDisplayScaleKeys.self),
           let value = try? legacy.decodeIfPresent(String.self, forKey: .displayScale) {
            displayScalePercent = ["small": 85, "medium": 100, "large": 120][value] ?? 100
        }
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? fallback.isEnabled
        showInMenuBar = try container.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? fallback.showInMenuBar
        // 旧版本只有菜单栏开关，Dock 显示与菜单栏互斥；升级时沿用该行为。
        showInDock = try container.decodeIfPresent(Bool.self, forKey: .showInDock) ?? (!showInMenuBar)
        menuBarIconStyle = try container.decodeIfPresent(IconStyle.self, forKey: .menuBarIconStyle) ?? fallback.menuBarIconStyle
        appIconStyle = try container.decodeIfPresent(AppIconStyle.self, forKey: .appIconStyle) ?? fallback.appIconStyle
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? fallback.launchAtLogin
        grouping = try container.decodeIfPresent(GroupingMode.self, forKey: .grouping) ?? fallback.grouping
        inputMode = try container.decodeIfPresent(InputMode.self, forKey: .inputMode) ?? .search
        quickKeyDirectSwitch = try container.decodeIfPresent(Bool.self, forKey: .quickKeyDirectSwitch) ?? fallback.quickKeyDirectSwitch
        panelWidth = try container.decodeIfPresent(Double.self, forKey: .panelWidth) ?? fallback.panelWidth
        panelHeight = try container.decodeIfPresent(Double.self, forKey: .panelHeight) ?? fallback.panelHeight
        thumbnailWidth = try container.decodeIfPresent(Double.self, forKey: .thumbnailWidth) ?? fallback.thumbnailWidth
        rowHeight = try container.decodeIfPresent(Double.self, forKey: .rowHeight) ?? fallback.rowHeight
        autoHeight = try container.decodeIfPresent(Bool.self, forKey: .autoHeight) ?? fallback.autoHeight
        showMinimized = try container.decodeIfPresent(Bool.self, forKey: .showMinimized) ?? fallback.showMinimized
        showHiddenApps = try container.decodeIfPresent(Bool.self, forKey: .showHiddenApps) ?? fallback.showHiddenApps
        showOtherSpaces = try container.decodeIfPresent(Bool.self, forKey: .showOtherSpaces) ?? fallback.showOtherSpaces
        sortMode = try container.decodeIfPresent(SortMode.self, forKey: .sortMode) ?? fallback.sortMode
        filterRules = try container.decodeIfPresent([FilterRule].self, forKey: .filterRules) ?? fallback.filterRules
        hasShownPermissionAlert = try container.decodeIfPresent(Bool.self, forKey: .hasShownPermissionAlert) ?? fallback.hasShownPermissionAlert
    }
}

extension Notification.Name {
    static let appSettingsDidChange = Notification.Name("WindowSwitcher.appSettingsDidChange")
}

@Observable
final class SettingsStore {
    static let shared = SettingsStore()
    private static let storageKey = "WindowSwitcher.AppSettings.v1"

    var settings: AppSettings {
        didSet { persist() }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
        NotificationCenter.default.post(name: .appSettingsDidChange, object: nil)
    }
}
