import AppKit
import ApplicationServices
import Darwin

enum AXBridge {
    private typealias GetWindowFunction = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let getWindowFunction: GetWindowFunction? = {
        // 私有符号，广泛用于把 AX 窗口映射到 CGWindowID；不存在时自动降级为标题 + 位置匹配。
        guard let handle = dlopen(nil, RTLD_NOW),
              let symbol = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: GetWindowFunction.self)
    }()

    static func isTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let function = getWindowFunction else { return nil }
        var windowID: CGWindowID = 0
        return function(element, &windowID) == .success ? windowID : nil
    }

    static func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name, &value)
        return error == .success ? value : nil
    }

    static func string(_ element: AXUIElement, _ name: CFString) -> String? {
        attribute(element, name) as? String
    }

    static func bool(_ element: AXUIElement, _ name: CFString) -> Bool? {
        attribute(element, name) as? Bool
    }

    static func element(_ element: AXUIElement, _ name: CFString) -> AXUIElement? {
        guard let value = attribute(element, name) else { return nil }
        return (value as! AXUIElement)
    }

    static func elements(_ element: AXUIElement, _ name: CFString) -> [AXUIElement] {
        (attribute(element, name) as? [AXUIElement]) ?? []
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        guard let positionValue = attribute(element, kAXPositionAttribute as CFString),
              let sizeValue = attribute(element, kAXSizeAttribute as CFString) else { return nil }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    /// 同时返回查询是否成功：成功但没有窗口，说明该应用当前确实没有窗口。
    static func windowsWithStatus(of pid: pid_t) -> (windows: [AXUIElement], succeeded: Bool) {
        let application = AXUIElementCreateApplication(pid)
        // 单个应用无响应时不要把整次枚举拖住。
        AXUIElementSetMessagingTimeout(application, 0.5)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value)
        return ((value as? [AXUIElement]) ?? [], error == .success)
    }

    static func setBool(_ element: AXUIElement, _ name: CFString, _ value: Bool) {
        AXUIElementSetAttributeValue(element, name, value as CFTypeRef)
    }

    static func raise(_ element: AXUIElement) {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    static func press(_ element: AXUIElement) {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }
}
