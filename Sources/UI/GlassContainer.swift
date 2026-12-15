import SwiftUI
import AppKit

/// 把 SwiftUI 内容放进液态玻璃或毛玻璃容器。
struct GlassContainer<Content: View>: NSViewRepresentable {
    let kind: GlassKind
    let liquidClear: Bool
    let cornerRadius: CGFloat
    let tint: NSColor?
    let content: Content

    init(
        kind: GlassKind,
        liquidClear: Bool,
        cornerRadius: CGFloat,
        tint: NSColor?,
        @ViewBuilder content: () -> Content
    ) {
        self.kind = kind
        self.liquidClear = liquidClear
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.content = content()
    }

    func makeNSView(context: Context) -> NSView {
        let root = NSView(frame: .zero)
        root.wantsLayer = true

        let hosting = NSHostingView(rootView: content)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        if kind == .liquid, #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.cornerRadius = cornerRadius
            glass.style = liquidClear ? .clear : .regular
            glass.tintColor = tint
            // 不同 SDK 版本对 effectIsInteractive 的可用性不一致，用运行时特性检测兼容。
            if glass.responds(to: Selector(("setEffectIsInteractive:"))) {
                glass.setValue(false, forKey: "effectIsInteractive")
            }
            glass.translatesAutoresizingMaskIntoConstraints = false
            glass.contentView = hosting
            root.addSubview(glass)

            NSLayoutConstraint.activate([
                glass.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                glass.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                glass.topAnchor.constraint(equalTo: root.topAnchor),
                glass.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                hosting.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
                hosting.topAnchor.constraint(equalTo: glass.topAnchor),
                hosting.bottomAnchor.constraint(equalTo: glass.bottomAnchor)
            ])
        } else {
            let effect = NSVisualEffectView(frame: .zero)
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = cornerRadius
            effect.layer?.masksToBounds = true
            effect.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(hosting)
            root.addSubview(effect)

            NSLayoutConstraint.activate([
                effect.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                effect.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                effect.topAnchor.constraint(equalTo: root.topAnchor),
                effect.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                hosting.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                hosting.topAnchor.constraint(equalTo: effect.topAnchor),
                hosting.bottomAnchor.constraint(equalTo: effect.bottomAnchor)
            ])
        }

        return root
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if #available(macOS 26.0, *),
           let glass = nsView.subviews.compactMap({ $0 as? NSGlassEffectView }).first {
            glass.cornerRadius = cornerRadius
            glass.style = liquidClear ? .clear : .regular
            glass.tintColor = tint
            if let hosting = glass.contentView as? NSHostingView<Content> {
                hosting.rootView = content
            }
        } else if let effect = nsView.subviews.compactMap({ $0 as? NSVisualEffectView }).first {
            effect.layer?.cornerRadius = cornerRadius
            if let hosting = effect.subviews.compactMap({ $0 as? NSHostingView<Content> }).first {
                hosting.rootView = content
            }
        }
    }
}
