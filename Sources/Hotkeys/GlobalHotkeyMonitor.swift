import AppKit
import ApplicationServices
import Carbon.HIToolbox

final class GlobalHotkeyMonitor {
    var onBegin: ((Bool) -> Void)?
    var onAdvance: ((Bool) -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var sessionActive = false
    private var usingCarbonFallback = false
    private var carbonHotKey: EventHotKeyRef?
    private var carbonHandler: EventHandlerRef?
    private var carbonRetryCount = 0
    private var settingsObserver: NSObjectProtocol?

    func start() {
        if AXBridge.isTrusted(prompt: false), installEventTap() {
            usingCarbonFallback = false
        } else {
            installCarbonFallback()
        }

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .appSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.usingCarbonFallback else { return }
                self.carbonRetryCount = 0
                if SettingsStore.shared.settings.isEnabled {
                    self.registerCarbonHotKey()
                } else {
                    self.removeCarbonFallback()
                }
            }
        }
    }

    func stop() {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil

        removeCarbonFallback()

        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
        settingsObserver = nil
    }

    func endSession() {
        sessionActive = false
    }

    // MARK: - 事件点击

    private func installEventTap() -> Bool {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: hotkeyEventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard SettingsStore.shared.settings.isEnabled else {
            sessionActive = false
            return Unmanaged.passUnretained(event)
        }

        let combo = SettingsStore.shared.settings.hotkey
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let relevantFlags: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let flags = event.flags.intersection(relevantFlags)

        switch type {
        case .keyDown:
            let comboFlags = cgFlags(for: combo.modifierFlags)
            let reverseKey = SettingsStore.shared.settings.reverseKeyCode

            if keyCode == combo.keyCode, flags == comboFlags {
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    return nil
                }
                if sessionActive {
                    onAdvance?(false)
                } else {
                    sessionActive = true
                    onBegin?(false)
                }
                return nil
            }

            if keyCode == reverseKey, reverseKey != combo.keyCode, flags == comboFlags {
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    return nil
                }
                if sessionActive {
                    onAdvance?(true)
                } else {
                    sessionActive = true
                    onBegin?(true)
                }
                return nil
            }

            return Unmanaged.passUnretained(event)

        case .keyUp:
            let reverseKey = SettingsStore.shared.settings.reverseKeyCode
            if keyCode == combo.keyCode || keyCode == reverseKey {
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .flagsChanged:
            guard sessionActive else { return Unmanaged.passUnretained(event) }
            let hold = cgFlags(for: combo.holdModifier)
            guard !hold.isEmpty else { return Unmanaged.passUnretained(event) }
            if !flags.contains(hold) {
                sessionActive = false
                onCommit?()
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func cgFlags(for flags: NSEvent.ModifierFlags) -> CGEventFlags {
        var result: CGEventFlags = []
        if flags.contains(.command) { result.insert(.maskCommand) }
        if flags.contains(.option) { result.insert(.maskAlternate) }
        if flags.contains(.control) { result.insert(.maskControl) }
        if flags.contains(.shift) { result.insert(.maskShift) }
        return result
    }

    // MARK: - Carbon 降级

    private func installCarbonFallback() {
        usingCarbonFallback = true
        removeCarbonFallback()
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let monitor = Unmanaged<GlobalHotkeyMonitor>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    monitor.onBegin?(false)
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &carbonHandler
        )
        registerCarbonHotKey()
    }

    private func registerCarbonHotKey() {
        if let carbonHotKey {
            UnregisterEventHotKey(carbonHotKey)
            self.carbonHotKey = nil
        }

        let combo = SettingsStore.shared.settings.hotkey
        var modifiers: UInt32 = 0
        if combo.modifierFlags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if combo.modifierFlags.contains(.option) { modifiers |= UInt32(optionKey) }
        if combo.modifierFlags.contains(.control) { modifiers |= UInt32(controlKey) }
        if combo.modifierFlags.contains(.shift) { modifiers |= UInt32(shiftKey) }

        let hotKeyID = EventHotKeyID(signature: OSType(0x57535731), id: 1)
        let status = RegisterEventHotKey(
            UInt32(combo.keyCode),
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &carbonHotKey
        )

        // 系统 Cmd+Tab 刚被关闭时，Dock 可能尚未释放快捷键，注册会失败；短暂重试。
        if status != noErr {
            carbonHotKey = nil
            guard carbonRetryCount < 15 else { return }
            carbonRetryCount += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, self.usingCarbonFallback else { return }
                self.registerCarbonHotKey()
            }
        } else {
            carbonRetryCount = 0
        }
    }

    private func removeCarbonFallback() {
        if let carbonHotKey {
            UnregisterEventHotKey(carbonHotKey)
        }
        carbonHotKey = nil

        if let carbonHandler {
            RemoveEventHandler(carbonHandler)
        }
        carbonHandler = nil
    }
}

private func hotkeyEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<GlobalHotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
    return monitor.handle(type: type, event: event)
}
