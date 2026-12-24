import Foundation

enum SystemCmdTabTakeover {
    private static let domain = "com.apple.symbolichotkeys" as CFString
    private static let key = "AppleSymbolicHotKeys" as CFString
    private static let backupKey = "WindowSwitcher.SymbolicHotkeyBackup"
    private static let hotkeyIDs = ["32", "33"]

    /// 系统 ⌘Tab 是否已被本工具关闭。
    static func isDisabled() -> Bool {
        guard let dictionary = CFPreferencesCopyAppValue(key, domain) as? [String: Any],
              let entry = dictionary["32"] as? [String: Any],
              let enabled = entry["enabled"] as? Bool else { return false }
        return !enabled
    }

    /// 关闭或恢复系统 ⌘Tab / ⌘⇧Tab。返回是否写入成功。
    @discardableResult
    static func setDisabled(_ disabled: Bool) -> Bool {
        var dictionary = (CFPreferencesCopyAppValue(key, domain) as? [String: Any]) ?? [:]

        if disabled {
            let backup: [String: Any] = Dictionary(uniqueKeysWithValues: hotkeyIDs.map { id in
                (id, dictionary[id] as? [String: Any] ?? [:])
            })
            if UserDefaults.standard.data(forKey: backupKey) == nil,
               let data = try? PropertyListSerialization.data(fromPropertyList: backup, format: .binary, options: 0) {
                UserDefaults.standard.set(data, forKey: backupKey)
            }

            for id in hotkeyIDs {
                var entry = (dictionary[id] as? [String: Any]) ?? [:]
                entry["enabled"] = false
                dictionary[id] = entry
            }
        } else if let data = UserDefaults.standard.data(forKey: backupKey),
                  let backup = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] {
            for id in hotkeyIDs {
                if let original = backup[id] as? [String: Any], !original.isEmpty {
                    dictionary[id] = original
                } else {
                    dictionary.removeValue(forKey: id)
                }
            }
            UserDefaults.standard.removeObject(forKey: backupKey)
        } else {
            for id in hotkeyIDs {
                var entry = (dictionary[id] as? [String: Any]) ?? [:]
                entry["enabled"] = true
                dictionary[id] = entry
            }
        }

        CFPreferencesSetAppValue(key, dictionary as CFDictionary, domain)
        return CFPreferencesAppSynchronize(domain)
    }

    static func restartDock() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try? process.run()
    }

    /// 让系统 ⌘Tab 的占用状态跟随设置：任一快捷键用到 ⌘Tab 就静默关闭系统切换器，
    /// 都不再用到时恢复。返回状态是否发生变化，调用方可据此重启 Dock 让改动立即生效。
    @discardableResult
    static func syncWithSettings(_ settings: AppSettings) -> Bool {
        let needsTakeover = settings.isEnabled
            && (settings.hotkey.isCommandTab
                || (settings.secondaryHotkeyEnabled && settings.secondaryHotkey.isCommandTab))
        guard needsTakeover != isDisabled() else { return false }
        return setDisabled(needsTakeover)
    }
}
