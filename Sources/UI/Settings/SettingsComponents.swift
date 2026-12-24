import SwiftUI
import AppKit

// MARK: - 通用组件

/// 一组设置的外框：统一圆角、浅填充与描边。
struct SettingsCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}

/// 控件列的最大宽度：控件整体靠右对齐，滑杆等会拉伸的控件也不会铺满整行。
enum SettingsMetrics {
    static let controlWidth: CGFloat = 300
    /// 下拉菜单统一宽度：同一页里长短不一会显得凌乱。
    static let pickerWidth: CGFloat = 140
}

/// 统一样式的下拉菜单：固定宽度，保证同一页里所有下拉等宽且右边缘对齐。
/// 用原生 NSPopUpButton 承载，宽度完全可控（SwiftUI 的菜单样式会按内容自适应，无法统一）。
struct SettingsDropdown<Value: Hashable>: NSViewRepresentable {
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> FixedPopUpButton {
        let button = FixedPopUpButton(frame: NSRect(x: 0, y: 0, width: SettingsMetrics.pickerWidth, height: 22), pullsDown: false)
        button.controlSize = .small
        button.font = .systemFont(ofSize: 12)
        button.bezelStyle = .rounded
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectionChanged(_:))
        rebuild(button)
        return button
    }

    func updateNSView(_ button: FixedPopUpButton, context: Context) {
        context.coordinator.parent = self
        rebuild(button)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FixedPopUpButton, context: Context) -> CGSize? {
        CGSize(width: SettingsMetrics.pickerWidth, height: nsView.intrinsicContentSize.height)
    }

    private func rebuild(_ button: FixedPopUpButton) {
        button.fixedWidth = SettingsMetrics.pickerWidth
        button.removeAllItems()
        for option in options {
            button.addItem(withTitle: label(option))
        }
        if let index = options.firstIndex(of: selection) {
            button.selectItem(at: index)
        }
        button.invalidateIntrinsicContentSize()
    }

    final class Coordinator: NSObject {
        var parent: SettingsDropdown

        init(parent: SettingsDropdown) {
            self.parent = parent
        }

        @objc func selectionChanged(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard parent.options.indices.contains(index) else { return }
            parent.selection = parent.options[index]
        }
    }
}

/// 宽度恒定的弹出按钮，避免标题长短导致宽度抖动。
final class FixedPopUpButton: NSPopUpButton {
    var fixedWidth: CGFloat = SettingsMetrics.pickerWidth

    override var intrinsicContentSize: NSSize {
        NSSize(width: fixedWidth, height: super.intrinsicContentSize.height)
    }
}

/// 左标签、右控件的标准行，保证各页控件边界对齐。
struct SettingRow<Content: View>: View {
    let title: String
    var info: String?
    let content: Content

    init(
        title: String,
        info: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.info = info
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                if let info {
                    InfoBadge(text: info)
                }
            }
            .frame(width: 158, alignment: .leading)

            Spacer(minLength: 12)

            content
                .frame(maxWidth: SettingsMetrics.controlWidth, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }
}

/// 控件需要整行宽度时使用（快捷键录制器等）。
struct FieldRow<Content: View>: View {
    var title: String?
    var info: String?
    let content: Content

    init(
        title: String? = nil,
        info: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.info = info
        self.content = content()
    }

    var body: some View {
        Group {
            if let title {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 13))
                        if let info {
                            InfoBadge(text: info)
                        }
                        Spacer(minLength: 0)
                    }
                    content
                }
            } else {
                HStack(spacing: 8) {
                    content
                    if let info {
                        InfoBadge(text: info)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

struct CardDivider: View {
    var body: some View {
        Divider()
            .padding(.leading, 14)
    }
}

/// 行内警告，用于快捷键冲突这类需要立刻看到的问题。
struct SettingWarningRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

/// 说明入口：点开是气泡，悬停也有一行提示。
struct InfoBadge: View {
    let text: String
    @State var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(text)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 230, alignment: .leading)
                .padding(12)
        }
    }
}

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case available(UpdateChecker.Release)
    case downloading(UpdateChecker.Release)
    case installing
    case failed(String)
}

struct AppPickerRow: View {
    let app: NSRunningApplication
    let action: () -> Void

    @State var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon = app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: "app")
                        .frame(width: 20, height: 20)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(app.localizedName ?? "未知应用")
                        .font(.system(size: 12))
                        .lineLimit(1)

                    if let bundleID = app.bundleIdentifier {
                        Text(bundleID)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}

enum SettingsTab: String, CaseIterable, Hashable, Identifiable {
    case appearance
    case layout
    case hotkey
    case behavior
    case filter
    case permissions
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "外观"
        case .layout: return "排列与尺寸"
        case .hotkey: return "快捷键"
        case .behavior: return "行为"
        case .filter: return "过滤规则"
        case .permissions: return "权限"
        case .about: return "关于"
        }
    }

    var icon: String {
        switch self {
        case .appearance: return "paintbrush"
        case .layout: return "rectangle.3.group"
        case .hotkey: return "keyboard"
        case .behavior: return "slider.horizontal.3"
        case .filter: return "line.3.horizontal.decrease.circle"
        case .permissions: return "lock.shield"
        case .about: return "info.circle"
        }
    }
}
