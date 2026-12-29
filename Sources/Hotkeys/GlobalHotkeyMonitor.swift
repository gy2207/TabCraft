import AppKit
import ApplicationServices
import Carbon.HIToolbox

final class GlobalHotkeyMonitor {
    /// 设置界面正在录制快捷键时置为 true：事件点击接管按键，避免把录制的组合键吞掉。
    static var isRecordingHotkey = false
    /// 录制回调：键码、修饰键、Command 侧别、按键字符。
    static var recordingKeyHandler: ((UInt16, UInt, CommandSide, String?) -> Void)?

    var onBegin: ((Bool, ListScope, HotkeyCombo) -> Void)?
    var onAdvance: ((Bool) -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?
    /// 面板打开期间接管所有按键：交给面板处理后再吞掉，
    /// 避免 ⌘Space、⌃↑ 等系统快捷键在切换过程中被同时触发。
    var onSessionKey: ((UInt16, String?, NSEvent.ModifierFlags) -> Bool)?
    /// 面板打开期间用触控板 / 滚轮移动焦点：参数是本次累计出的步数（x 轴、y 轴）。
    var onSessionScroll: ((Int, Int) -> Void)?
    /// 按住 Tab / 反向键时的连续移动：返回是否真的挪动了（到列表两端返回 false，随即停下）。
    var onRepeatAdvance: ((Bool) -> Bool)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var sessionActive = false
    /// 滚动累计量：触控板一次手势会送来几十个事件，攒够阈值才走一步。
    private var scrollAccumX: CGFloat = 0
    private var scrollAccumY: CGFloat = 0
    /// 上一格滚动的时间，用来给连续滑动加阻尼：两格之间至少隔这么久。
    private var lastScrollStepTime: TimeInterval = 0
    private static let scrollStepInterval: TimeInterval = 0.1
    /// 本次会话是否被「左右 ⌘ 同时按下」钉住：钉住后松开修饰键不收起面板。
    private var sessionPinned = false
    /// 按住 Tab / 反向键的连续移动：延迟启动 + 固定节奏，松开或到头即停。
    private var repeatStartWork: DispatchWorkItem?
    private var repeatTimer: Timer?
    private var repeatKeyCode: UInt16?
    private var leftCommandDown = false
    private var rightCommandDown = false
    /// 本次会话使用的快捷键与列表范围：松键提交和反向切换都依赖它。
    private var activeCombo: HotkeyCombo?
    private var activeScope: ListScope = .all
    /// 当前按住的 Command 是左还是右，用于区分左 / 右 ⌘Tab。
    private var commandSide: CommandSide = .any
    /// 会话代号：异步派发的 UI 工作只在同一会话内执行，避免迟到的事件影响下一次切换。
    private var sessionGeneration = 0
    /// 被我们吞掉的 keyDown 按键，keyUp 时对应吞掉，避免应用收到“只按下没松开”的按键。
    private var swallowedKeyCodes = Set<UInt16>()
    private var usingCarbonFallback = false
    private var carbonHotKey: EventHotKeyRef?
    private var carbonHandler: EventHandlerRef?
    private var carbonRetryCount = 0
    private var eventTapRetryTask: Task<Void, Never>?
    private var healthTask: Task<Void, Never>?
    private var settingsObserver: NSObjectProtocol?
    /// 面板打开时需要放行的「截图类」快捷键：系统默认 ⌘⇧3/4/5/6、
    /// 用户在系统设置里改过的截图快捷键，以及不带修饰键的功能键（第三方截图工具常用）。
    private var passthroughShortcuts: Set<String> = []

    /// 按键标识：只比较 TabCraft 关心的四个修饰键，避免 CapsLock 等干扰。
    private static func shortcutKey(keyCode: UInt16, flags: CGEventFlags) -> String {
        let relevant = flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
        return "\(keyCode)-\(relevant.rawValue)"
    }

    /// 读取系统里实际生效的截图快捷键，合并默认组合。
    private func reloadPassthroughShortcuts() {
        var combos: [(UInt16, CGEventFlags)] = [
            (20, [.maskCommand, .maskShift]), // ⌘⇧3
            (21, [.maskCommand, .maskShift]), // ⌘⇧4
            (23, [.maskCommand, .maskShift]), // ⌘⇧5
            (22, [.maskCommand, .maskShift])  // ⌘⇧6
        ]
        // 28~32 是「截屏」相关的系统符号快捷键，用户改键后才会写进这个域。
        if let hotkeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys") as? [String: Any] {
            for id in 28...32 {
                guard let entry = hotkeys["\(id)"] as? [String: Any],
                      (entry["enabled"] as? Bool) == true,
                      let value = entry["value"] as? [String: Any],
                      let parameters = value["parameters"] as? [Int],
                      parameters.count >= 3 else { continue }
                let carbon = parameters[2]
                var flags: CGEventFlags = []
                if carbon & 0x100 != 0 { flags.insert(.maskCommand) }
                if carbon & 0x200 != 0 { flags.insert(.maskShift) }
                if carbon & 0x800 != 0 { flags.insert(.maskAlternate) }
                if carbon & 0x1000 != 0 { flags.insert(.maskControl) }
                combos.append((UInt16(parameters[1]), flags))
            }
        }
        // 用户在「高级」里自己加的放行快捷键（第三方截图工具的自定义组合）。
        for combo in SettingsStore.shared.settings.passthroughHotkeys {
            combos.append((combo.keyCode, cgFlags(for: combo.modifierFlags)))
        }
        passthroughShortcuts = Set(combos.map { Self.shortcutKey(keyCode: $0.0, flags: $0.1) })
    }

    /// 单独按下的功能键（F1–F12）交给系统，第三方截图工具常用这类快捷键。
    private static let bareFunctionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

    func start() {
        reloadPassthroughShortcuts()
        let trusted = AXBridge.isTrusted(prompt: false)
        let tapInstalled = trusted && installEventTap()
        if tapInstalled {
            usingCarbonFallback = false
        } else {
            installCarbonFallback()
            scheduleEventTapRetry()
        }

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .appSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // 放行名单里可能有用户刚在「高级」里加的快捷键，设置一变就重建。
                self.reloadPassthroughShortcuts()
                guard self.usingCarbonFallback else { return }
                self.carbonRetryCount = 0
                if SettingsStore.shared.settings.isEnabled {
                    self.registerCarbonHotKey()
                } else {
                    self.removeCarbonFallback()
                }
            }
        }

        startHealthMonitor()
    }

    func stop() {
        stopRepeat()
        eventTapRetryTask?.cancel()
        eventTapRetryTask = nil
        healthTask?.cancel()
        healthTask = nil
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
        scrollAccumX = 0
        scrollAccumY = 0
        lastScrollStepTime = 0
        stopRepeat()
    }

    /// 按住 Tab / 反向键连续移动：先等过系统的重复延迟，再按固定节奏前进；
    /// 到列表两端（返回「没挪动」）立即停下，和触控板滚动的头尾限制保持一致。
    private func startRepeat(backward: Bool, keyCode: UInt16) {
        stopRepeat()
        repeatKeyCode = keyCode
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.sessionActive, self.repeatKeyCode == keyCode else { return }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: true) { [weak self] _ in
                guard let self, self.sessionActive, self.repeatKeyCode == keyCode,
                      let advance = self.onRepeatAdvance else {
                    self?.stopRepeat()
                    return
                }
                if !advance(backward) {
                    self.stopRepeat()
                }
            }
        }
        repeatStartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: work)
    }

    private func stopRepeat() {
        repeatStartWork?.cancel()
        repeatStartWork = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
        repeatKeyCode = nil
    }

    /// 把滚动事件攒成整数步：触控板的像素增量与鼠标滚轮的行增量阈值不同。
    /// 一次回调最多折算一格，并且两格之间留出间隔，让快速滑动也一格一格走，
    /// 而不是瞬间从最上面跳到最下面；惯性阶段的残余滚动直接丢弃。
    private func accumulateScroll(_ event: CGEvent) {
        guard event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 else { return }
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        // 速度倍率来自设置：阈值与两格之间的最小间隔都按倍率反比缩放。
        let settings = SettingsStore.shared.settings
        let speed = min(max(settings.scrollSpeed, 0.5), 2.0)
        let threshold: CGFloat = (continuous ? 40 : 1) / speed
        let axis1 = continuous
            ? event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            : event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
        let axis2 = continuous
            ? event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
            : event.getDoubleValueField(.scrollWheelEventDeltaAxis2)
        scrollAccumY += CGFloat(axis1)
        scrollAccumX += CGFloat(axis2)

        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastScrollStepTime >= Self.scrollStepInterval / speed else { return }
        let stepsY = scrollAccumY >= threshold ? 1 : (scrollAccumY <= -threshold ? -1 : 0)
        let stepsX = scrollAccumX >= threshold ? 1 : (scrollAccumX <= -threshold ? -1 : 0)
        guard stepsX != 0 || stepsY != 0 else { return }
        lastScrollStepTime = now
        scrollAccumX = 0
        scrollAccumY = 0
        onSessionScroll?(stepsX, stepsY)
    }

    // MARK: - 事件点击

    private func installEventTap() -> Bool {
        // 重复安装前先清理旧点击与 runloop source，避免泄漏。
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil

        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.scrollWheel.rawValue)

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

    /// 重新安装后系统权限可能还没对当前进程生效，事件点击创建会失败；
    /// 后台周期性重试，拿到权限后立刻切回事件点击，避免快捷键长期无响应。
    private func scheduleEventTapRetry() {
        eventTapRetryTask?.cancel()
        eventTapRetryTask = Task { @MainActor [weak self] in
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, self.usingCarbonFallback else { return }
                if AXBridge.isTrusted(prompt: false), self.installEventTap() {
                    self.usingCarbonFallback = false
                    self.removeCarbonFallback()
                    return
                }
            }
        }
    }

    /// 事件点击被系统禁用后不会自己恢复：周期性检查，必要时重新启用或重建；
    /// 重建失败则退回 Carbon 降级并继续重试，避免快捷键长期无响应。
    private func startHealthMonitor() {
        healthTask?.cancel()
        healthTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                self.ensureEventTapHealthy()
            }
        }
    }

    private func ensureEventTapHealthy() {
        if usingCarbonFallback {
            guard AXBridge.isTrusted(prompt: false), installEventTap() else { return }
            usingCarbonFallback = false
            removeCarbonFallback()
            return
        }

        guard let eventTap else {
            if !installEventTap() {
                installCarbonFallback()
                scheduleEventTapRetry()
            }
            return
        }

        guard !CGEvent.tapIsEnabled(tap: eventTap) else { return }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        if !CGEvent.tapIsEnabled(tap: eventTap) {
            rebuildEventTap()
        }
    }

    private func rebuildEventTap() {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil

        if !installEventTap() {
            installCarbonFallback()
            scheduleEventTapRetry()
        }
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
                if !CGEvent.tapIsEnabled(tap: eventTap) {
                    // 不能在正在回调的 tap 里销毁自己，交给主循环稍后重建。
                    DispatchQueue.main.async { [weak self] in
                        guard let self, let tap = self.eventTap,
                              !CGEvent.tapIsEnabled(tap: tap) else { return }
                        self.rebuildEventTap()
                    }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let relevantMask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags.intersection(relevantMask)

        // 记录 Command 的侧别：左 55 / 右 54。录制与实际触发都依赖它。
        if type == .flagsChanged {
            let isDown = flags.contains(.maskCommand)
            if keyCode == 55 { leftCommandDown = isDown; commandSide = isDown ? .left : .any }
            if keyCode == 54 { rightCommandDown = isDown; commandSide = isDown ? .right : .any }
        }

        // 录制快捷键时由事件点击接管：带修饰键的按键直接交给录制器并吞掉，
        // 这样 ⌘+任意键都不会再触发系统切换器或应用菜单动作。
        if Self.isRecordingHotkey {
            if type == .keyDown, !flags.isEmpty, let handler = Self.recordingKeyHandler {
                let side: CommandSide = flags.contains(.maskCommand) ? commandSide : .any
                let characters = NSEvent(cgEvent: event)?.charactersIgnoringModifiers
                handler(keyCode, UInt(flags.rawValue), side, characters)
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        guard SettingsStore.shared.settings.isEnabled else {
            sessionActive = false
            stopRepeat()
            return Unmanaged.passUnretained(event)
        }

        let settings = SettingsStore.shared.settings
        let combo = settings.hotkey

        // 面板打开时用触控板 / 滚轮移动焦点，并把滚动事件吞掉：
        // 既用来切焦点，也避免滚动穿透到背景窗口，把后面的页面一起滚走。
        if type == .scrollWheel {
            guard sessionActive else { return Unmanaged.passUnretained(event) }
            accumulateScroll(event)
            return nil
        }

        // 左右 ⌘ 同时按下：把本次会话钉住，松开修饰键时不再收起面板。
        if settings.holdPanelWithBothCommands, sessionActive, type == .flagsChanged,
           leftCommandDown, rightCommandDown {
            sessionPinned = true
        }

        switch type {
        case .keyDown:
            let reverseKey = settings.reverseKeyCode
            let active = activeCombo ?? combo

            if matches(combo, keyCode: keyCode, flags: flags) {
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    return nil
                }
                deliver(backward: false, combo: combo, scope: settings.hotkeyScope)
                swallowedKeyCodes.insert(keyCode)
                startRepeat(backward: false, keyCode: keyCode)
                return nil
            }

            if settings.secondaryHotkeyEnabled,
               matches(settings.secondaryHotkey, keyCode: keyCode, flags: flags) {
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    return nil
                }
                deliver(backward: false, combo: settings.secondaryHotkey, scope: settings.secondaryScope)
                swallowedKeyCodes.insert(keyCode)
                startRepeat(backward: false, keyCode: keyCode)
                return nil
            }

            if keyCode == reverseKey, reverseKey != active.keyCode,
               flags == cgFlags(for: active.modifierFlags) {
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    return nil
                }
                deliver(backward: true, combo: active, scope: activeScope)
                swallowedKeyCodes.insert(keyCode)
                startRepeat(backward: true, keyCode: keyCode)
                return nil
            }

            // TabCraft 已经占用 ⌘Tab 时，未配置 Command 侧别的一侧也要吞掉，
            // 否则事件会落到系统，弹出 macOS 自带的应用切换器。
            let handlesCommandTab = combo.isCommandTab
                || (settings.secondaryHotkeyEnabled && settings.secondaryHotkey.isCommandTab)
            if handlesCommandTab, keyCode == 48, flags == .maskCommand {
                // 系统 ⌘Tab 已被本程序关闭，只配置了一侧时另一侧不能变成「按了没反应」的死键，
                // 这里沿用已配置的那个 ⌘Tab 快捷键与它的窗口范围。
                if let fallback = singleSideCommandTabFallback(settings) {
                    if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                        deliver(backward: false, combo: fallback.combo, scope: fallback.scope)
                        startRepeat(backward: false, keyCode: keyCode)
                    }
                    swallowedKeyCodes.insert(keyCode)
                }
                return nil
            }

            // 系统截图快捷键在面板打开时放行，否则用户没法一边显示切换器一边截图。
            if sessionActive,
               passthroughShortcuts.contains(Self.shortcutKey(keyCode: keyCode, flags: flags))
                   || (Self.bareFunctionKeys.contains(keyCode)
                       && flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]).isEmpty) {
                return Unmanaged.passUnretained(event)
            }

            // 面板打开期间：其余按键一律交给面板并吞掉，
            // 否则 ⌘Space、⌃↑ 之类的系统快捷键会和切换操作同时生效。
            if sessionActive, let handler = onSessionKey {
                let characters = NSEvent(cgEvent: event)?.charactersIgnoringModifiers
                let modifiers = nsFlags(for: flags)
                swallowedKeyCodes.insert(keyCode)
                let generation = sessionGeneration
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.sessionGeneration == generation else { return }
                    _ = handler(keyCode, characters, modifiers)
                }
                return nil
            }

            return Unmanaged.passUnretained(event)

        case .keyUp:
            // 松开 Tab / 反向键就停止连续移动。
            if keyCode == repeatKeyCode {
                stopRepeat()
            }
            // 只吞掉真正被我们拦截过的按键，避免普通 Tab 的 keyUp 被吞后应用认为按键一直按着。
            if swallowedKeyCodes.remove(keyCode) != nil {
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .flagsChanged:
            guard sessionActive else { return Unmanaged.passUnretained(event) }
            let hold = cgFlags(for: (activeCombo ?? combo).modifierFlags)
            guard !hold.isEmpty else { return Unmanaged.passUnretained(event) }
            if !flags.contains(hold) {
                let pinned = sessionPinned
                sessionActive = false
                activeCombo = nil
                swallowedKeyCodes.removeAll()
                sessionGeneration += 1
                sessionPinned = false
                leftCommandDown = false
                rightCommandDown = false
                stopRepeat()
                // 被双 ⌘ 钉住时不提交，面板留在屏幕上，用户可以脱手后再选择。
                guard !pinned else { return Unmanaged.passUnretained(event) }
                // 提交同样要离开事件点击回调：在里面做窗口隐藏 / 激活会让回调超时，
                // 系统可能丢弃正在处理的按键事件，导致修饰键状态卡住。
                DispatchQueue.main.async { [weak self] in
                    self?.onCommit?()
                }
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// 组合键是否匹配：键码、修饰键一致；若指定了 Command 侧别，还要求当前按住的正是那一侧。
    private func matches(_ combo: HotkeyCombo, keyCode: UInt16, flags: CGEventFlags) -> Bool {
        guard keyCode == combo.keyCode, flags == cgFlags(for: combo.modifierFlags) else { return false }
        guard combo.modifierFlags.contains(.command), combo.commandSide != .any else { return true }
        return commandSide == combo.commandSide
    }

    /// 只配置了一个 ⌘Tab 侧别时，另一侧的 ⌘Tab 沿用同一个快捷键，避免出现无响应。
    private func singleSideCommandTabFallback(_ settings: AppSettings) -> (combo: HotkeyCombo, scope: ListScope)? {
        var candidates: [(HotkeyCombo, ListScope)] = []
        if settings.hotkey.isCommandTab {
            candidates.append((settings.hotkey, settings.hotkeyScope))
        }
        if settings.secondaryHotkeyEnabled, settings.secondaryHotkey.isCommandTab,
           settings.secondaryHotkey != settings.hotkey {
            candidates.append((settings.secondaryHotkey, settings.secondaryScope))
        }
        guard candidates.count == 1 else { return nil }
        return (candidates[0].0, candidates[0].1)
    }

    /// 事件点击回调必须尽快返回：界面展示 / 切换一律排到下次主循环执行，
    /// 否则回调超时会被系统禁用，期间的事件可能丢失，修饰键会停留在按下状态。
    private func deliver(backward: Bool, combo: HotkeyCombo, scope: ListScope) {
        let isBegin = !sessionActive
        sessionActive = true
        if isBegin {
            activeCombo = combo
            activeScope = scope
            sessionPinned = false
            // 代号只在会话开始时推进：一次会话里的每次切换都必须送达，
            // 否则快速连按时后来的按键会被当成过期事件丢掉。
            sessionGeneration += 1
        }
        let generation = sessionGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if isBegin {
                // 起点事件必须送达：极快点按时，松手事件可能抢在前面推进了代号，
                // 若在这里丢掉，整次按键就没有任何反应，表现为「快速切换不生效」。
                self.onBegin?(backward, scope, combo)
            } else if self.sessionGeneration == generation {
                self.onAdvance?(backward)
            }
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

    private func nsFlags(for flags: CGEventFlags) -> NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if flags.contains(.maskCommand) { result.insert(.command) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskControl) { result.insert(.control) }
        if flags.contains(.maskShift) { result.insert(.shift) }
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
                    guard !GlobalHotkeyMonitor.isRecordingHotkey else { return }
                    let settings = SettingsStore.shared.settings
                    monitor.onBegin?(false, settings.hotkeyScope, settings.hotkey)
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
