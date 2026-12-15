import AppKit

/// 呼出面板时列出的窗口范围。
enum ListScope: String, Codable, CaseIterable, Identifiable {
    case all
    /// 只列出指示灯亮起的窗口：未被 ⌘M 最小化、未被 ⌘H 隐藏。
    case litOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部窗口"
        case .litOnly: return "仅指示灯亮的窗口"
        }
    }
}

extension ListScope {
    /// 按呼出方式过滤窗口列表。
    func apply(to items: [WindowItem]) -> [WindowItem] {
        switch self {
        case .all:
            return items
        case .litOnly:
            return items.filter { $0.isOpenOnDesktop }
        }
    }
}

/// Command 修饰键的侧别，用于区分左 / 右 ⌘Tab。
enum CommandSide: String, Codable, CaseIterable {
    case any
    case left
    case right
}

struct HotkeyCombo: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var keyLabel: String
    /// Command 键的侧别；.any 表示左右都触发。
    var commandSide: CommandSide = .any

    static let `default` = HotkeyCombo(
        keyCode: 48,
        modifiers: NSEvent.ModifierFlags.option.rawValue,
        keyLabel: "Tab"
    )

    /// 右侧 ⌘Tab：默认用于「仅指示灯亮的窗口」。
    static let rightCommandTab = HotkeyCombo(
        keyCode: 48,
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyLabel: "Tab",
        commandSide: .right
    )

    /// 左侧 ⌘Tab：接管系统切换器时主快捷键使用。
    static let leftCommandTab = HotkeyCombo(
        keyCode: 48,
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyLabel: "Tab",
        commandSide: .left
    )

    init(keyCode: UInt16, modifiers: UInt, keyLabel: String, commandSide: CommandSide = .any) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
        self.commandSide = commandSide
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try container.decode(UInt16.self, forKey: .keyCode)
        modifiers = try container.decode(UInt.self, forKey: .modifiers)
        keyLabel = try container.decode(String.self, forKey: .keyLabel)
        commandSide = try container.decodeIfPresent(CommandSide.self, forKey: .commandSide) ?? .any
    }

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers)
    }

    var displayString: String {
        var text = ""
        let flags = modifierFlags
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) {
            switch commandSide {
            case .left: text += "左⌘"
            case .right: text += "右⌘"
            case .any: text += "⌘"
            }
        }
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
