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

enum LayoutOrientation: String, Codable, CaseIterable, Identifiable {
    case vertical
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

enum DisplayScale: String, Codable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        }
    }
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

enum FilterRuleKind: String, Codable, CaseIterable, Identifiable {
    case appName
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

struct HotkeyCombo: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var keyLabel: String

    static let `default` = HotkeyCombo(
        keyCode: 48,
        modifiers: NSEvent.ModifierFlags.option.rawValue,
        keyLabel: "Tab"
    )

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers)
    }

    var displayString: String {
        var text = ""
        let flags = modifierFlags
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + keyLabel
    }

    var isCommandTab: Bool {
        keyCode == 48 && modifierFlags.intersection([.command, .option, .control, .shift]) == .command
    }

    /// 「按住修饰键连按」语义所依赖的主修饰键。
    var holdModifier: NSEvent.ModifierFlags {
        let flags = modifierFlags
        if flags.contains(.option) { return .option }
        if flags.contains(.command) { return .command }
        if flags.contains(.control) { return .control }
        if flags.contains(.shift) { return .shift }
        return []
    }
}

struct AppSettings: Codable {
    var hotkey: HotkeyCombo = .default
    /// 与主快捷键相同的修饰键搭配此键时反向切换。
    var reverseKeyCode: UInt16 = 50
    var glassKind: GlassKind = .liquid
    var liquidStyleClear: Bool = false
    var tint: GlassTint = .none
    var cornerRadius: Double = 22
    var focusStyle: FocusStyle = .light
    var layout: LayoutOrientation = .vertical
    var displayStyle: DisplayStyle = .thumbnail
    var displayScale: DisplayScale = .medium
    var isEnabled: Bool = true
    /// 是否在菜单栏显示图标。
    var showInMenuBar: Bool = true
    /// 是否在 Dock 显示图标；两个位置可以同时开启。
    var showInDock: Bool = false
    /// 是否开机自启动。
    var launchAtLogin: Bool = false
    var grouping: GroupingMode = .window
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
        reverseKeyCode = try container.decodeIfPresent(UInt16.self, forKey: .reverseKeyCode) ?? fallback.reverseKeyCode
        glassKind = try container.decodeIfPresent(GlassKind.self, forKey: .glassKind) ?? fallback.glassKind
        liquidStyleClear = try container.decodeIfPresent(Bool.self, forKey: .liquidStyleClear) ?? fallback.liquidStyleClear
        tint = try container.decodeIfPresent(GlassTint.self, forKey: .tint) ?? fallback.tint
        cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? fallback.cornerRadius
        focusStyle = try container.decodeIfPresent(FocusStyle.self, forKey: .focusStyle) ?? fallback.focusStyle
        layout = try container.decodeIfPresent(LayoutOrientation.self, forKey: .layout) ?? fallback.layout
        displayStyle = try container.decodeIfPresent(DisplayStyle.self, forKey: .displayStyle) ?? fallback.displayStyle
        displayScale = try container.decodeIfPresent(DisplayScale.self, forKey: .displayScale) ?? fallback.displayScale
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? fallback.isEnabled
        showInMenuBar = try container.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? fallback.showInMenuBar
        // 旧版本只有菜单栏开关，Dock 显示与菜单栏互斥；升级时沿用该行为。
        showInDock = try container.decodeIfPresent(Bool.self, forKey: .showInDock) ?? (!showInMenuBar)
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? fallback.launchAtLogin
        grouping = try container.decodeIfPresent(GroupingMode.self, forKey: .grouping) ?? fallback.grouping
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
