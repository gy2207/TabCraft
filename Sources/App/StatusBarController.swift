import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private weak var switcher: SwitcherController?
    private let runningItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let statsItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let showItem = NSMenuItem(title: "显示面板", action: nil, keyEquivalent: "")

    init(switcher: SwitcherController) {
        self.switcher = switcher
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configure()
    }

    private func configure() {
        if let button = statusItem.button {
            button.image = MenuBarIcon.image(style: SettingsStore.shared.settings.menuBarIconStyle)
            button.image?.isTemplate = true
            button.imagePosition = .imageOnly
        }

        let menu = NSMenu()
        menu.delegate = self

        runningItem.target = self
        runningItem.action = #selector(toggleRunning)
        menu.addItem(runningItem)

        // 运行占用信息：只做展示，不可点击。
        statsItem.isEnabled = false
        menu.addItem(statsItem)

        menu.addItem(.separator())

        showItem.target = self
        showItem.action = #selector(showSwitcher)
        menu.addItem(showItem)

        let settingsItem = NSMenuItem(title: "偏好设置…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 TabCraft", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        applyRunningState()
    }

    func setVisible(_ visible: Bool) {
        statusItem.isVisible = visible
    }

    /// 图标构图变化时立刻替换菜单栏图标
    func updateIcon(style: IconStyle) {
        guard let button = statusItem.button else { return }
        let image = MenuBarIcon.image(style: style)
        image.isTemplate = true
        button.image = image
    }

    func menuWillOpen(_ menu: NSMenu) {
        applyRunningState()
        applyStats()
    }

    /// 内存 / CPU 合成一行展示，打开菜单时立刻采样一次。
    private func applyStats() {
        let stats = RuntimeStats.shared
        stats.refreshNow()
        let text = "内存 \(stats.memoryText) · CPU \(stats.cpuText)"
        statsItem.attributedTitle = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        )
    }

    private func applyRunningState() {
        let enabled = SettingsStore.shared.settings.isEnabled
        runningItem.title = enabled ? "运行中" : "未运行"
        runningItem.state = enabled ? .on : .off
        showItem.isEnabled = enabled
    }

    @objc private func toggleRunning() {
        SettingsStore.shared.settings.isEnabled.toggle()
        if !SettingsStore.shared.settings.isEnabled {
            switcher?.cancel()
        }
        applyRunningState()
    }

    @objc private func showSwitcher() {
        switcher?.show()
    }

    @objc private func showSettings() {
        switcher?.showSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
