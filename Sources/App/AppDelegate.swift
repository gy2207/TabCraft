import AppKit
import CoreGraphics

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?
    private var switcher: SwitcherController?
    private var hotkey: GlobalHotkeyMonitor?
    private var settingsObserver: NSObjectProtocol?
    private var activityToken: NSObjectProtocol?
    /// 主菜单上次构建时的界面语言：语言变了才重建，避免每次改设置都重做菜单。
    private var menuLanguage: AppLanguage?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 常驻后台的辅助工具会被 App Nap 降频，空闲一段时间后第一次唤起明显变慢。
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: .userInitiated,
            reason: "保持切换器随时快速响应"
        )
        NSApp.setActivationPolicy(.accessory)
        configureMainMenu()
        AppMRUTracker.shared.start()

        let switcher = SwitcherController()
        self.switcher = switcher

        let hotkey = GlobalHotkeyMonitor()
        self.hotkey = hotkey

        hotkey.onBegin = { [weak self] backward, scope, combo in
            self?.switcher?.show(initialBackward: backward, scope: scope, combo: combo)
        }
        hotkey.onAdvance = { [weak self] backward in self?.switcher?.moveSelection(backward: backward) }
        // 面板打开时可以用触控板上下（纵向布局）/ 左右（横向布局）移动焦点。
        hotkey.onSessionScroll = { [weak self] stepsX, stepsY in
            self?.switcher?.handleScroll(stepsX: stepsX, stepsY: stepsY)
        }
        // 按住 Tab / 反向键连续移动，到列表两端就停。
        hotkey.onRepeatAdvance = { [weak self] backward in
            self?.switcher?.moveSelectionRepeating(backward: backward) ?? false
        }
        hotkey.onCommit = { [weak self] in self?.switcher?.commitSelection() }
        hotkey.onCancel = { [weak self] in self?.switcher?.cancel() }
        // 面板打开期间所有按键都在事件点击层交回面板，系统快捷键不会跟着一起触发。
        hotkey.onSessionKey = { [weak self] keyCode, characters, modifiers in
            self?.switcher?.handlePanelKey(
                keyCode: keyCode,
                characters: characters,
                modifierFlags: modifiers
            ) ?? false
        }
        hotkey.start()

        switcher.onSessionEnd = { [weak hotkey] in hotkey?.endSession() }

        statusBar = StatusBarController(switcher: switcher)
        // 以系统登录项的真实状态为准，避免与设置不一致。
        SettingsStore.shared.settings.launchAtLogin = LaunchAtLogin.isEnabled
        applyIconVisibility()
        // 启动时对齐一次系统 ⌘Tab 的占用状态，避免上次异常退出后遗留双重切换器。
        SystemCmdTabTakeover.syncWithSettings(SettingsStore.shared.settings)
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .appSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyIconVisibility()
                // 界面语言变化：AppKit 的菜单与窗口标题不跟 SwiftUI 的 locale 走，需要重建。
                if self?.menuLanguage != SettingsStore.shared.settings.appLanguage {
                    self?.configureMainMenu()
                }
                self?.switcher?.refreshSettingsWindowTitle()
                // 用户把快捷键设成 ⌘Tab 时静默接管系统切换器，不弹提示也不要求手动开启。
                if SystemCmdTabTakeover.syncWithSettings(SettingsStore.shared.settings) {
                    SystemCmdTabTakeover.restartDock()
                }
            }
        }
        presentPermissionAlertIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkey?.stop()
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
        // 防抖窗口内可能还有没落盘的设置，退出前补写一次。
        SettingsStore.shared.flushPendingPersist()
        // 彻底退出时清掉运行期生成的预览图，磁盘上不留任何窗口画面。
        ThumbnailStore.shared.clearDisk()
    }

    /// 重新打开 App（点击 Dock 图标或从访达启动）时直接进入偏好设置，避免没有窗口可用。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        switcher?.showSettings()
        return false
    }

    private func applyIconVisibility() {
        let settings = SettingsStore.shared.settings
        statusBar?.setVisible(settings.showInMenuBar)
        statusBar?.updateIcon(style: settings.menuBarIconStyle)
        // Dock 与关于页读的是 applicationIconImage，跟着设置里的构图实时刷新
        NSApp.applicationIconImage = MenuBarIcon.appIcon(style: settings.appIconStyle)
        if settings.showInDock {
            NSApp.setActivationPolicy(.regular)
        } else if switcher?.isSettingsVisible != true {
            // 设置窗口打开时保持 regular，关闭时由 SwitcherController 恢复。
            NSApp.setActivationPolicy(.accessory)
        }
    }

    /// 系统的「关于」面板会缓存首次显示时的图标，图标样式在设置里改过之后仍显示旧图。
    /// 这里每次打开都显式传入当前样式绘制的大图标，切换图标后再打开就能看到变化。
    @objc private func showAboutPanel() {
        let icon = MenuBarIcon.appIcon(style: SettingsStore.shared.settings.appIconStyle)
        NSApp.orderFrontStandardAboutPanel(options: [.applicationIcon: icon])
    }

    /// 无主菜单时，偏好设置窗口打开后 ⌘Q、⌘W、⌘H 都不会响应。
    /// 菜单项文字是 AppKit 层的字符串：建菜单时按当前界面语言取一次。
    private func configureMainMenu() {
        menuLanguage = SettingsStore.shared.settings.appLanguage
        let appMenu = NSMenu()
        let aboutItem = NSMenuItem(
            title: Localized.text("关于 TabCraft"),
            action: #selector(showAboutPanel),
            keyEquivalent: ""
        )
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: Localized.text("隐藏 TabCraft"),
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        let hideOthers = NSMenuItem(
            title: Localized.text("隐藏其他"),
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(
            withTitle: Localized.text("全部显示"),
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: Localized.text("退出 TabCraft"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu

        let windowMenu = NSMenu(title: Localized.text("窗口"))
        windowMenu.addItem(
            withTitle: Localized.text("关闭"),
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        windowMenu.addItem(
            withTitle: Localized.text("最小化"),
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )
        let windowMenuItem = NSMenuItem()
        windowMenuItem.submenu = windowMenu

        let mainMenu = NSMenu()
        mainMenu.addItem(appMenuItem)
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func presentPermissionAlertIfNeeded() {
        guard !SettingsStore.shared.settings.hasShownPermissionAlert else { return }

        let accessibilityGranted = AXBridge.isTrusted(prompt: false)
        let screenRecordingGranted = CGPreflightScreenCaptureAccess()
        guard !accessibilityGranted || !screenRecordingGranted else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            NSApp.activate()

            let alert = NSAlert()
            alert.messageText = Localized.text("需要授予两项系统权限")
            alert.informativeText = Localized.text("辅助功能：读取并切换窗口；屏幕录制：生成窗口缩略图。授权后建议重启 TabCraft。")
            alert.addButton(withTitle: Localized.text("请求辅助功能"))
            alert.addButton(withTitle: Localized.text("打开屏幕录制设置"))
            alert.addButton(withTitle: Localized.text("稍后"))

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                SettingsStore.shared.settings.hasShownPermissionAlert = true
                _ = AXBridge.isTrusted(prompt: true)
                self.openPrivacyPane("Privacy_Accessibility")
            } else if response == .alertSecondButtonReturn {
                SettingsStore.shared.settings.hasShownPermissionAlert = true
                _ = CGRequestScreenCaptureAccess()
                self.openPrivacyPane("Privacy_ScreenCapture")
            }
            // 选「稍后」不记账：下次启动权限仍缺失时继续提示，避免用户被一次误点永久静音。
        }
    }

    private func openPrivacyPane(_ path: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(path)") else { return }
        NSWorkspace.shared.open(url)
    }
}
