import SwiftUI
import AppKit

struct HotkeyRecorderView: View {
    @Binding var combo: HotkeyCombo
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(combo.displayString)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .frame(minWidth: 96)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.secondary.opacity(isRecording ? 0.22 : 0.12))
                    )

                Button(isRecording ? "请按下快捷键…" : "录制") {
                    isRecording ? stopRecording() : startRecording()
                }
                .buttonStyle(.bordered)

                Button("恢复默认") {
                    combo = .default
                }
                .buttonStyle(.link)
                .disabled(isRecording)
            }

            if combo.isCommandTab && !SystemCmdTabTakeover.isDisabled() {
                Text("⚠︎ 系统 Cmd+Tab 由 Dock 优先处理；请在下方的快捷键设置中开启「接管系统 ⌘Tab」。")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.isEmpty else {
                NSSound.beep()
                return nil
            }
            combo = HotkeyCombo(
                keyCode: event.keyCode,
                modifiers: flags.rawValue,
                keyLabel: KeyLabel.text(for: event.keyCode, characters: event.charactersIgnoringModifiers)
            )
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
        HStack(spacing: 10) {
            Text("反向切换键")

            Text(displayString)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .frame(minWidth: 72)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.secondary.opacity(isRecording ? 0.22 : 0.12))
                )

            Button(isRecording ? "请按键…" : "录制") {
                isRecording ? stopRecording() : startRecording()
            }
            .buttonStyle(.bordered)

            Button("恢复默认") {
                keyCode = 50
            }
            .buttonStyle(.link)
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
