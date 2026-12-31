import AppKit
import Observation

/// 界面语言：跟随系统，或强制使用简体中文 / 英文。
/// 只影响界面文案，不改动读屏与系统级本地化行为。
enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case chinese
    case english

    var id: String { rawValue }

    /// 下拉菜单里的标题。语言名本身不翻译，「跟随系统」跟随界面语言。
    var title: String {
        switch self {
        case .system: return Localized.text("跟随系统")
        case .chinese: return "简体中文"
        case .english: return "English"
        }
    }

    /// 注入 SwiftUI 环境的 locale；`.system` 返回 nil，表示不覆盖、跟系统走。
    var locale: Locale? {
        switch self {
        case .system: return nil
        case .chinese: return Locale(identifier: "zh-Hans")
        case .english: return Locale(identifier: "en")
        }
    }
}

enum GlassKind: String, Codable, CaseIterable, Identifiable {
    case liquid
    case frosted

    var id: String { rawValue }
    var title: String { Localized.text(self == .liquid ? "液态玻璃" : "毛玻璃") }
}

enum GlassTint: String, Codable, CaseIterable, Identifiable {
    case none
    case blue
    case purple
    case graphite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return Localized.text("青白")
        case .blue: return Localized.text("海蓝")
        case .purple: return Localized.text("薄紫")
        case .graphite: return Localized.text("石墨")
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
    var title: String { Localized.text(self == .recent ? "最近使用" : "按应用名称") }
}

/// 呼出面板后的输入方式：搜索关键词过滤、按应用字母直接跳转，或完全关闭输入。
enum InputMode: String, Codable, CaseIterable, Identifiable {
    case search
    case quickKey
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: return Localized.text("搜索")
        case .quickKey: return Localized.text("字母直达")
        case .off: return Localized.text("关闭")
        }
    }
}

/// 面板出现的位置：跟随鼠标所在屏幕、跟随当前焦点窗口所在屏幕（多显示器），或回到上次拖动的位置。
enum PanelScreenMode: String, Codable, CaseIterable, Identifiable {
    case mouse
    case focusedScreen
    case lastPosition

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mouse: return Localized.text("跟随鼠标")
        case .focusedScreen: return Localized.text("跟随桌面焦点")
        case .lastPosition: return Localized.text("位置记忆")
        }
    }

    /// 旧版本存过「屏幕记忆」与「主屏幕」两个取值。未知取值会让整份设置解码失败被重置，
    /// 这里按最接近的语义迁移：屏幕记忆 → 位置记忆，主屏幕 → 跟随桌面焦点。
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "mouseRemembering": self = .lastPosition
        case "main": self = .focusedScreen
        default: self = PanelScreenMode(rawValue: raw) ?? .mouse
        }
    }
}

enum LayoutOrientation: String, Codable, CaseIterable, Identifiable {    case vertical
    case horizontal

    var id: String { rawValue }
    var title: String { Localized.text(self == .vertical ? "纵向" : "横向") }
}

enum DisplayStyle: String, Codable, CaseIterable, Identifiable {
    case thumbnail
    case icon

    var id: String { rawValue }
    var title: String { Localized.text(self == .thumbnail ? "缩略图" : "仅图标") }
}

enum GroupingMode: String, Codable, CaseIterable, Identifiable {
    case window
    case app

    var id: String { rawValue }
    var title: String { Localized.text(self == .window ? "按窗口" : "按应用") }
}

enum FocusStyle: String, Codable, CaseIterable, Identifiable {
    case light
    case deep
    /// 跟随系统外观：浅色系统用浅色描边，深色系统用深色描边。
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return Localized.text("浅色")
        case .deep: return Localized.text("深色")
        case .system: return Localized.text("跟随系统")
        }
    }
}

/// 菜单栏图标构图：箭头穿过 ⌘，或 ⌘ + 右下角斜箭头角标。
enum IconStyle: String, Codable, CaseIterable, Identifiable {
    case classic
    case passThrough
    case badge

    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return Localized.text("经典线稿")
        case .passThrough: return Localized.text("箭头穿过 ⌘")
        case .badge: return Localized.text("⌘ + 角标")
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
        case .classic: return Localized.text("经典线稿")
        case .passThrough: return Localized.text("箭头穿过 ⌘")
        case .badge: return Localized.text("⌘ + 角标")
        }
    }
}

enum FilterRuleKind: String, Codable, CaseIterable, Identifiable {    case appName
    case bundleID
    case windowTitle

    var id: String { rawValue }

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
    /// 面板底部的提示栏：关掉后只剩窗口列表，画面更干净。
    var showPanelFooter: Bool = true
    /// 仅图标模式的自定义尺寸：开启后忽略「显示大小」百分比，按下面两个值出图。
    var iconCustomSizeEnabled: Bool = false
    /// 仅图标模式的面板宽度（pt），只影响纵向列表。
    var iconCustomWidth: Double = 360
    /// 仅图标模式的图标大小（pt），行高与字号按它等比推导。
    var iconCustomIconSize: Double = 42
    /// 仅图标模式下列表把窗口标题与应用名排在同一行，列表更紧凑。
    var inlinePanelTitles: Bool = false
    /// 列表里排除呼出面板前正在使用的那个窗口。
    var hideCurrentWindow: Bool = false
    /// 面板打开时，按住 ⌘ 再按 Delete 快速关闭当前选中项。
    var quickCloseEnabled: Bool = true
    /// 面板打开时是否响应 ⌃⌘W / ⌃⌘M / ⌃⌘H 这一组窗口操作。
    var panelWindowActionsEnabled: Bool = true
    /// 左右 ⌘ 同时按下时，松开修饰键不再收起面板，方便脱手操作。
    var holdPanelWithBothCommands: Bool = false
    /// 触控板 / 滚轮移动焦点的速度倍率：0.5–2.0，越大越快，默认 1.0。
    var scrollSpeed: Double = 1.0
    /// 每滚动一格是否触发一次触控板触感反馈。
    var scrollHapticFeedback: Bool = true
    /// 面板打开时额外放行的快捷键（截图工具用），命中的组合直接交给系统。
    var passthroughHotkeys: [HotkeyCombo] = []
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
    var showMinimized: Bool = true
    var showHiddenApps: Bool = true
    var showOtherSpaces: Bool = true
    var sortMode: SortMode = .recent
    var filterRules: [FilterRule] = []
    var hasShownPermissionAlert: Bool = false
    /// 界面语言：跟随系统或强制中文 / 英文，切换后立即生效。
    var appLanguage: AppLanguage = .system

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
        showPanelFooter = try container.decodeIfPresent(Bool.self, forKey: .showPanelFooter) ?? fallback.showPanelFooter
        iconCustomSizeEnabled = try container.decodeIfPresent(Bool.self, forKey: .iconCustomSizeEnabled) ?? fallback.iconCustomSizeEnabled
        iconCustomWidth = try container.decodeIfPresent(Double.self, forKey: .iconCustomWidth) ?? fallback.iconCustomWidth
        iconCustomIconSize = try container.decodeIfPresent(Double.self, forKey: .iconCustomIconSize) ?? fallback.iconCustomIconSize
        inlinePanelTitles = try container.decodeIfPresent(Bool.self, forKey: .inlinePanelTitles) ?? fallback.inlinePanelTitles
        hideCurrentWindow = try container.decodeIfPresent(Bool.self, forKey: .hideCurrentWindow) ?? fallback.hideCurrentWindow
        quickCloseEnabled = try container.decodeIfPresent(Bool.self, forKey: .quickCloseEnabled) ?? fallback.quickCloseEnabled
        panelWindowActionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .panelWindowActionsEnabled) ?? fallback.panelWindowActionsEnabled
        holdPanelWithBothCommands = try container.decodeIfPresent(Bool.self, forKey: .holdPanelWithBothCommands) ?? fallback.holdPanelWithBothCommands
        scrollSpeed = try container.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? fallback.scrollSpeed
        scrollHapticFeedback = try container.decodeIfPresent(Bool.self, forKey: .scrollHapticFeedback) ?? fallback.scrollHapticFeedback
        passthroughHotkeys = try container.decodeIfPresent([HotkeyCombo].self, forKey: .passthroughHotkeys) ?? fallback.passthroughHotkeys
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
        showMinimized = try container.decodeIfPresent(Bool.self, forKey: .showMinimized) ?? fallback.showMinimized
        showHiddenApps = try container.decodeIfPresent(Bool.self, forKey: .showHiddenApps) ?? fallback.showHiddenApps
        showOtherSpaces = try container.decodeIfPresent(Bool.self, forKey: .showOtherSpaces) ?? fallback.showOtherSpaces
        sortMode = try container.decodeIfPresent(SortMode.self, forKey: .sortMode) ?? fallback.sortMode
        filterRules = try container.decodeIfPresent([FilterRule].self, forKey: .filterRules) ?? fallback.filterRules
        hasShownPermissionAlert = try container.decodeIfPresent(Bool.self, forKey: .hasShownPermissionAlert) ?? fallback.hasShownPermissionAlert
        appLanguage = try container.decodeIfPresent(AppLanguage.self, forKey: .appLanguage) ?? fallback.appLanguage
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
        didSet { settingsDidChange() }
    }

    /// 待写入的持久化任务：滑块这类连续修改会不断重置，只把最后一次落盘。
    @ObservationIgnored private var persistTask: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    /// 界面要立刻看到变化，所以广播同步发出；编码与写盘延迟合并。
    private func settingsDidChange() {
        NotificationCenter.default.post(name: .appSettingsDidChange, object: nil)
        persistTask?.cancel()
        persistTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self.persist()
        }
    }

    /// 退出前把还没落盘的修改立刻写完，避免防抖窗口内退出导致设置丢失。
    func flushPendingPersist() {
        guard persistTask != nil else { return }
        persistTask?.cancel()
        persistTask = nil
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}
