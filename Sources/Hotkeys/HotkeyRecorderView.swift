import SwiftUI
import AppKit

struct HotkeyRecorderView: View {
    @Binding var combo: HotkeyCombo
    var defaultCombo: HotkeyCombo = .default
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: Localized.hotkey(combo))
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: HotkeyKeyCap.width, height: HotkeyKeyCap.height)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.secondary.opacity(isRecording ? 0.22 : 0.12))
                )

            Button(isRecording ? LocalizedStringKey("按下快捷键…") : LocalizedStringKey("录制")) {
                isRecording ? stopRecording() : startRecording()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(width: HotkeyKeyCap.recordWidth)

            Button("恢复默认") {
                combo = defaultCombo
            }
            .buttonStyle(.link)
            .lineLimit(1)
            .fixedSize()
            .disabled(isRecording)

            // Command 侧别与快捷键放在同一行，宽度与其它下拉保持一致。
            if combo.modifierFlags.contains(.command) {
                SettingsDropdown(
                    selection: $combo.commandSide,
                    options: CommandSide.allCases,
                    label: {
                        switch $0 {
                        case .any: return Localized.text("左右都触发")
                        case .left: return Localized.text("仅左 ⌘")
                        case .right: return Localized.text("仅右 ⌘")
                        }
                    }
                )
                .help("限制左 / 右 Command 才触发")
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        // 录制期间由全局事件点击接管：带修饰键的按键交给录制器并吞掉，
        // 这样 ⌘+任意键都不会再触发系统切换器或应用菜单动作。
        GlobalHotkeyMonitor.isRecordingHotkey = true
        GlobalHotkeyMonitor.recordingKeyHandler = { keyCode, modifiers, side, characters in
            let flags = NSEvent.ModifierFlags(rawValue: modifiers)
            guard !flags.isEmpty else { return }
            combo = HotkeyCombo(
                keyCode: keyCode,
                modifiers: modifiers,
                keyLabel: KeyLabel.text(for: keyCode, characters: characters),
                commandSide: side
            )
            stopRecording()
        }
        // 事件点击只接管带修饰键的按键，Esc 取消仍由本地监听处理。
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            return event
        }
    }

    private func stopRecording() {
        isRecording = false
        GlobalHotkeyMonitor.isRecordingHotkey = false
        GlobalHotkeyMonitor.recordingKeyHandler = nil
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

/// 键帽与录制按钮的统一尺寸：三处快捷键录制的「框框」必须一样大。
enum HotkeyKeyCap {
    static let width: CGFloat = 92
    static let height: CGFloat = 24
    /// 录制按钮按「Record」的宽度留足，英文界面下不会被截成「Reco…」。
    static let recordWidth: CGFloat = 54
}

enum KeyLabel {
    static func text(for keyCode: UInt16, characters: String? = nil) -> String {
        switch keyCode {
        case 48: return "Tab"
        case 49: return "Space"
        case 36: return "Return"
        case 51: return "Delete"
        case 53: return "Esc"
        case 50: return "`"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            if let characters, !characters.isEmpty {
                return characters.uppercased()
            }
            return "Key\(keyCode)"
        }
    }
}

/// 只录制按键本身，修饰键沿用主快捷键。
struct ReverseKeyRecorderView: View {
    @Binding var keyCode: UInt16
    let modifiers: NSEvent.ModifierFlags
    let mainKeyCode: UInt16

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Text(displayString)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: HotkeyKeyCap.width, height: HotkeyKeyCap.height)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.secondary.opacity(isRecording ? 0.22 : 0.12))
                )

            Button(isRecording ? LocalizedStringKey("按下按键…") : LocalizedStringKey("录制")) {
                isRecording ? stopRecording() : startRecording()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(width: HotkeyKeyCap.recordWidth)

            Button("恢复默认") {
                keyCode = 50
            }
            .buttonStyle(.link)
            .lineLimit(1)
            .fixedSize()
            .disabled(isRecording)
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + KeyLabel.text(for: keyCode)
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            if event.keyCode == mainKeyCode {
                NSSound.beep()
                return nil
            }
            keyCode = event.keyCode
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
