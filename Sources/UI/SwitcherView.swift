import SwiftUI
import AppKit

struct IconBarMetrics {
    let percent: Int
    /// 仅图标模式的自定义图标大小：非空时直接以它为准，忽略百分比。
    var iconSizeOverride: CGFloat? = nil

    private var factor: CGFloat { CGFloat(percent) / 100 }
    /// 横向图标在标准尺寸上再放大 10%。
    private let iconBoost: CGFloat = 1.1

    var maxIcon: CGFloat { iconSizeOverride ?? 80 * iconBoost * factor }
    var minIcon: CGFloat { iconSizeOverride ?? 20 * iconBoost * factor }
    /// 按设置取度量：仅图标模式开启自定义尺寸时按用户给的图标大小排版。
    static func resolve(_ settings: AppSettings) -> IconBarMetrics {
        if settings.displayStyle == .icon, settings.iconCustomSizeEnabled {
            return IconBarMetrics(percent: settings.displayScalePercent, iconSizeOverride: CGFloat(settings.iconCustomIconSize))
        }
        return IconBarMetrics(percent: settings.displayScalePercent)
    }
    var spacing: CGFloat { 14 * factor }
    var horizontalPadding: CGFloat { 36 * factor }
    var verticalPadding: CGFloat { 12 * factor }
    var labelHeight: CGFloat { 16 * factor }
    var labelSpacing: CGFloat { 8 * factor }
    var ringInset: CGFloat { 18 * iconBoost * factor }
    var labelFont: CGFloat { 12 * factor }
    var indicatorSlot: CGFloat { 8 * factor }
    var indicatorDot: CGFloat { 4.5 * factor }

    var topSpacer: CGFloat {
        labelSpacing + labelHeight / 2
    }

    func idealWidth(count: Int) -> CGFloat {
        let count = CGFloat(max(count, 1))
        return count * (maxIcon + ringInset) + (count - 1) * spacing + horizontalPadding
    }

    func iconSize(forWidth width: CGFloat, count: Int) -> CGFloat {
        let count = CGFloat(max(count, 1))
        let available = width - horizontalPadding - spacing * (count - 1)
        let itemWidth = available / count
        let fit = itemWidth - ringInset
        // 条目多到放不下时继续缩小图标（最低 12pt），避免被面板裁掉；
        // 自定义图标大小时 maxIcon 就是用户给的值，宽度不够同样按可用空间缩。
        return min(maxIcon, max(12, fit))
    }

    func barHeight(iconSize: CGFloat) -> CGFloat {
        iconSize + ringInset + topSpacer + indicatorSlot + labelSpacing + labelHeight + verticalPadding
    }
}

struct ThumbnailGridLayout {
    let columns: Int
    let rows: Int
    let cardWidth: CGFloat
    let width: CGFloat
    let height: CGFloat
}

struct DisplayMetrics {
    let percent: Int
    /// 仅图标模式的自定义图标尺寸：非空时图标、行高与字号都以它为准，忽略百分比。
    var iconSizeOverride: CGFloat? = nil

    private var factor: CGFloat { CGFloat(percent) / 100 }

    // 纵向：缩略图
    var thumbnailRowHeight: CGFloat { 120 * factor }
    var thumbnailWidth: CGFloat { 190 * factor }
    var thumbnailTitleFont: CGFloat { 13 * factor }
    var thumbnailSubtitleFont: CGFloat { 11 * factor }

    // 纵向：仅图标
    /// 图标大小：默认跟随百分比，自定义尺寸时用用户给的值。
    var iconRowIcon: CGFloat { iconSizeOverride ?? 42 * factor }
    /// 行高按图标大小等比推导（默认 42 → 72），字号同理，避免自定时图标与文字比例失衡。
    var iconRowHeight: CGFloat { iconRowIcon * (72.0 / 42.0) }
    var iconRowTitleFont: CGFloat { 12 * iconRowIcon / 42 }
    var iconRowSubtitleFont: CGFloat { 10 * iconRowIcon / 42 }

    /// 按设置取度量：仅图标模式开启自定义尺寸时按图标大小出图，其余情况跟着显示大小百分比走。
    static func resolve(_ settings: AppSettings) -> DisplayMetrics {
        if settings.displayStyle == .icon, settings.iconCustomSizeEnabled {
            return DisplayMetrics(percent: settings.displayScalePercent, iconSizeOverride: CGFloat(settings.iconCustomIconSize))
        }
        return DisplayMetrics(percent: settings.displayScalePercent)
    }

    /// 纵向面板宽度：仅图标自定义尺寸时用用户给的宽度，否则用默认宽度。
    static func verticalWidth(_ settings: AppSettings) -> CGFloat {
        if settings.displayStyle == .icon, settings.iconCustomSizeEnabled {
            return CGFloat(settings.iconCustomWidth)
        }
        return DisplayMetrics(percent: settings.displayScalePercent).verticalPanelWidth
    }

    // 横向：缩略图卡片
    var cardWidth: CGFloat { 260 * factor }
    /// 卡片撑满可用宽度时的上限，避免只有一两个窗口时出现巨大的单张卡片。
    var maxCardWidth: CGFloat { 380 * factor }
    var cardTitleFont: CGFloat { 18 * factor }
    var cardSubtitleFont: CGFloat { 14 * factor }
    /// 缩略图下方文字区的高度（内边距 + 标题 + 间距 + 应用名），字号变大后要一起放大。
    var cardChrome: CGFloat { 65 * factor }

    /// 网格的边距与间距，视图与控制器共用同一份数值，避免面板尺寸和实际排布对不上。
    static let gridSpacing: CGFloat = 8
    static let gridHorizontalPadding: CGFloat = 24
    /// 底部栏（分隔线 + 操作提示）的高度：纵向算面板高度、横向反推可用高度都用它。
    static let footerChrome: CGFloat = 50
    /// 实际要预留的底栏高度：用户关掉底栏、或横向仅图标条自带极简样式时为 0。
    static func footerChrome(for settings: AppSettings) -> CGFloat {
        guard settings.showPanelFooter else { return 0 }
        if settings.layout == .horizontal, settings.displayStyle == .icon { return 0 }
        return footerChrome
    }
    /// 面板与屏幕可见边缘之间预留的间距。
    static let screenMargin: CGFloat = 60

    /// 横向缩略图卡片按实际宽度等比缩放，用于条目多时收纳进一个面板。
    func cardHeight(forWidth width: CGFloat) -> CGFloat {
        width * 0.62 + cardChrome
    }

    /// 横向缩略图网格：一行放不下就换行；整体高度仍超出时再等比缩小卡片，
    /// 最后把卡片放大到接近撑满可用空间，避免两侧出现大片空白。
    func thumbnailGrid(
        count: Int,
        maxWidth: CGFloat,
        maxHeight: CGFloat,
        spacing: CGFloat = DisplayMetrics.gridSpacing,
        horizontalPadding: CGFloat = DisplayMetrics.gridHorizontalPadding,
        verticalChrome: CGFloat = DisplayMetrics.footerChrome
    ) -> ThumbnailGridLayout {
        let count = max(count, 1)
        let minCardWidth: CGFloat = 90
        // ThumbnailCard 自身带 8pt 内边距，排布时要把两侧内边距计入总宽，否则最外侧卡片会被面板裁切。
        let cardInset: CGFloat = 16
        var cardWidth = self.cardWidth
        var rows = 1
        var columns = 1

        for _ in 0..<6 {
            let maxColumns = max(1, Int((maxWidth - horizontalPadding + spacing) / (cardWidth + cardInset + spacing)))
            rows = Int(ceil(Double(count) / Double(maxColumns)))
            // 行数确定后把卡片均匀分配到每一行，避免最后一行只剩一两个。
            columns = max(1, Int(ceil(Double(count) / Double(rows))))
            let height = CGFloat(rows) * (cardHeight(forWidth: cardWidth) + cardInset)
                + CGFloat(max(rows - 1, 0)) * spacing
                + verticalChrome

            if height <= maxHeight || cardWidth <= minCardWidth { break }

            let usableHeight = max(maxHeight - verticalChrome, 120)
            let contentHeight = max(height - verticalChrome, 1)
            cardWidth = max(minCardWidth, cardWidth * usableHeight / contentHeight * 0.98)
        }

        // 行数确定后把卡片放大到可用空间：宽度用满、高度不溢出。
        let widthBudget = (maxWidth - horizontalPadding - CGFloat(columns - 1) * spacing) / CGFloat(columns) - cardInset
        let heightBudget = ((maxHeight - verticalChrome - CGFloat(max(rows - 1, 0)) * spacing) / CGFloat(rows)
            - cardInset - cardChrome) / 0.62
        cardWidth = max(minCardWidth, min(min(widthBudget, heightBudget), maxCardWidth))

        return ThumbnailGridLayout(
            columns: columns,
            rows: rows,
            cardWidth: cardWidth,
            width: min(
                CGFloat(columns) * (cardWidth + cardInset) + CGFloat(columns - 1) * spacing + horizontalPadding,
                maxWidth
            ),
            height: min(
                CGFloat(rows) * (cardHeight(forWidth: cardWidth) + cardInset)
                    + CGFloat(max(rows - 1, 0)) * spacing
                    + verticalChrome,
                maxHeight
            )
        )
    }

    // 纵向面板宽度
    var verticalPanelWidth: CGFloat { 440 * factor }

    var bar: IconBarMetrics {
        IconBarMetrics(percent: percent)
    }
}

struct SwitcherView: View {
    @Bindable var model: SwitcherModel

    private var settings: AppSettings { model.settings }

    var body: some View {
        GeometryReader { geometry in
            let radius = panelCornerRadius(height: geometry.size.height)

            GlassContainer(
                kind: settings.glassKind,
                liquidClear: settings.liquidStyleClear,
                cornerRadius: radius,
                tint: settings.tint.color
            ) {
                panelContent
            }
            .id("\(settings.glassKind.rawValue)-\(settings.liquidStyleClear)-\(settings.tint.rawValue)")
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            // 纵向与横向都允许拖走面板；子视图（图标、卡片）仍能收到点击与悬停。
            .gesture(panelDragGesture, including: .all)
        }
        .appLocale(settings.appLanguage)
    }

    private var panelDragGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { _ in model.dragPanel() }
            .onEnded { _ in model.endPanelDrag() }
    }

    private func panelCornerRadius(height: CGFloat) -> CGFloat {
        let base = CGFloat(settings.cornerRadius)
        // 只有横向图标条保持接近椭圆的胶囊形；
        // 横向缩略图是多行卡片列表，用设置里的普通圆角，避免外框过于圆润、与图标条混淆。
        guard settings.layout == .horizontal, settings.displayStyle == .icon else { return base }
        return min(height / 2, max(base, height * 0.32))
    }

    private var isMinimalBar: Bool {
        settings.layout == .horizontal && settings.displayStyle == .icon
    }

    /// 面板里实际预留的底栏高度：隐藏底栏时为 0，网格与面板尺寸共用同一份数值。
    private var chromeForFooter: CGFloat {
        guard settings.showPanelFooter, !isMinimalBar else { return 0 }
        return DisplayMetrics.footerChrome
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            content

            if !isMinimalBar && settings.showPanelFooter {
                Divider().opacity(0.14)
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.items.isEmpty {
            if model.showsLoadingSpinner {
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在读取窗口…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        } else if model.items.isEmpty && !model.query.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(.secondary)
                Text("没有匹配的窗口")
                    .font(.system(size: 13, weight: .medium))
                Text("⌫ 删除字符，⎋ 清空关键词")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.items.isEmpty {
            // 空列表有两种原因，不能一律说成权限问题：
            // 权限缺失时窗口根本枚举不出来；权限正常时则是当前范围里确实没有可切换的窗口
            // （例如第二快捷键只列指示灯亮的窗口，而剩下的窗口都最小化了）。
            let trusted = AXBridge.isTrusted(prompt: false)
            VStack(spacing: 8) {
                Image(systemName: trusted ? "rectangle.on.rectangle.slash" : "lock.shield")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.secondary)
                Text(Localized.text(trusted ? "没有可切换的窗口" : "无法读取窗口"))
                    .font(.system(size: 13, weight: .medium))
                if trusted {
                    Text("可能都最小化了、在其它 Space，或被过滤规则隐藏")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    Text("请确认已在系统设置中授予辅助功能权限")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button("打开系统设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)
        } else if settings.layout == .vertical {
            if settings.displayStyle == .thumbnail {
                verticalThumbnailList
            } else {
                verticalIconList
            }
        } else if settings.displayStyle == .icon {
            horizontalIconBar
        } else {
            horizontalList
        }
    }

    // MARK: - 纵向 / 缩略图

    private var verticalThumbnailList: some View {
        let baseRowHeight = DisplayMetrics(percent: settings.displayScalePercent).thumbnailRowHeight
        return GeometryReader { geometry in
            let count = max(model.items.count, 1)
            let spacing: CGFloat = 4
            let totalSpacing = spacing * CGFloat(max(count - 1, 0))
            let available = geometry.size.height - 16 - totalSpacing
            let rowHeight = min(baseRowHeight, max(32, available / CGFloat(count)))

            VStack(spacing: spacing) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    WindowRow(
                        item: item,
                        isSelected: index == model.selectedIndex,
                        isOpen: item.isOpenOnDesktop,
                        showsIndicator: settings.showFrontmostIndicator,
                        thumbnail: model.thumbnails[item.id],
                        quickKey: model.quickKeys[item.id],
                        settings: settings,
                        rowHeight: rowHeight,
                        onActivate: { model.activate(index) },
                        onMinimize: { model.minimize(index) },
                        onClose: { model.close(index) }
                    )
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        if case .active(let location) = phase {
                            model.hoverSelect(index, at: location)
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }

    // MARK: - 纵向 / 仅图标

    private var verticalIconList: some View {
        let metrics = DisplayMetrics.resolve(settings)
        let baseRowHeight = metrics.iconRowHeight
        // 自定义尺寸开启时把图标大小传进每一行，保证视图与面板尺寸用同一份数值。
        let iconOverride = metrics.iconSizeOverride
        return GeometryReader { geometry in
            let count = max(model.items.count, 1)
            let spacing: CGFloat = 3
            let totalSpacing = spacing * CGFloat(max(count - 1, 0))
            let available = geometry.size.height - 16 - totalSpacing
            let rowHeight = min(baseRowHeight, max(28, available / CGFloat(count)))

            VStack(spacing: spacing) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    IconRow(
                        item: item,
                        isSelected: index == model.selectedIndex,
                        isOpen: item.isOpenOnDesktop,
                        showsIndicator: settings.showFrontmostIndicator,
                        rowHeight: rowHeight,
                        focusStyle: settings.focusStyle,
                        cornerRadius: CGFloat(settings.cornerRadius),
                        percent: settings.displayScalePercent,
                        iconOverride: iconOverride,
                        quickKey: model.quickKeys[item.id],
                        inlineTitles: settings.inlinePanelTitles,
                        onActivate: { model.activate(index) }
                    )
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        if case .active(let location) = phase {
                            model.hoverSelect(index, at: location)
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }

    // MARK: - 横向

    private var horizontalList: some View {
        GeometryReader { geometry in
            let spacing = DisplayMetrics.gridSpacing
            let edge = DisplayMetrics.gridHorizontalPadding / 2
            let layout = DisplayMetrics(percent: settings.displayScalePercent).thumbnailGrid(
                count: model.items.count,
                maxWidth: geometry.size.width,
                maxHeight: geometry.size.height + chromeForFooter,
                verticalChrome: chromeForFooter
            )
            let indexed = Array(model.items.enumerated())
            let rows = stride(from: 0, to: max(indexed.count, 1), by: layout.columns).map { start in
                Array(indexed[start..<min(start + layout.columns, indexed.count)])
            }

            VStack(spacing: spacing) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: spacing) {
                        ForEach(row, id: \.element.id) { entry in
                            ThumbnailCard(
                                item: entry.element,
                                isSelected: entry.offset == model.selectedIndex,
                                isOpen: entry.element.isOpenOnDesktop,
                                showsIndicator: settings.showFrontmostIndicator,
                                thumbnail: model.thumbnails[entry.element.id],
                                width: layout.cardWidth,
                                focusStyle: settings.focusStyle,
                                cornerRadius: CGFloat(settings.cornerRadius),
                                percent: settings.displayScalePercent,
                                quickKey: model.quickKeys[entry.element.id],
                                onActivate: { model.activate(entry.offset) }
                            )
                            .onContinuousHover(coordinateSpace: .local) { phase in
                                if case .active(let location) = phase {
                                    model.hoverSelect(entry.offset, at: location)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, edge)
            .padding(.vertical, edge)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private var horizontalIconBar: some View {
        let bar = IconBarMetrics.resolve(settings)
        return GeometryReader { geometry in
            let count = max(model.items.count, 1)
            let iconSize = bar.iconSize(forWidth: geometry.size.width, count: count)

            HStack(alignment: .top, spacing: bar.spacing) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    IconBarItem(
                        item: item,
                        isSelected: index == model.selectedIndex,
                        isOpen: item.isOpenOnDesktop,
                        showsIndicator: settings.showFrontmostIndicator,
                        iconSize: iconSize,
                        focusStyle: settings.focusStyle,
                        cornerRadius: CGFloat(settings.cornerRadius),
                        percent: settings.displayScalePercent,
                        iconOverride: bar.iconSizeOverride,
                        quickKey: model.quickKeys[item.id],
                        // 输入关闭时退回系统切换器的手感：只显示焦点下的应用名。
                        showsAllNames: settings.inputMode != .off,
                        onActivate: { model.activate(index) }
                    )
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        if case .active(let location) = phase {
                            model.hoverSelect(index, at: location)
                        }
                    }
                }
            }
            .padding(.horizontal, bar.horizontalPadding / 2)
            .padding(.vertical, bar.verticalPadding / 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private var footer: some View {
        // 左右两侧各占一半弹性空间，中间的计数始终落在面板正中，不会被左侧提示挤偏。
        let factor = CGFloat(settings.displayScalePercent) / 100
        return HStack(spacing: 8 * factor) {
            HStack(spacing: 12 * factor) {
                if model.settings.quickCloseEnabled {
                    Text("⌘⌫ 退出")
                }
                if model.settings.panelWindowActionsEnabled {
                    if settings.layout == .horizontal {
                        // 横向面板更宽，把三个窗口操作键都列出来。
                        Text("⌃⌘W 关窗")
                        Text("⌃⌘M 最小化")
                        Text("⌃⌘H 隐藏")
                    } else {
                        Text("⌃⌘W 关窗")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            footerStatus
                .fixedSize()

            Text(verbatim: model.activeHotkeyLabel.isEmpty ? Localized.hotkey(settings.hotkey) : model.activeHotkeyLabel)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.1)))
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: max(9, 10 * factor)))
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    /// 底部中间的实时状态：操作提示文字、当前关键词或窗口计数。
    @ViewBuilder
    private var footerStatus: some View {
        if let status = model.statusMessage {
            Text(status)
                .foregroundStyle(.orange)
        } else if !model.query.isEmpty {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 9, weight: .medium))
                Text(model.query)
                    .foregroundStyle(.primary)
            }
        } else {
            if model.isLoading {
                Text("正在读取…")
            } else if settings.grouping == .app {
                Text("\(model.items.count) 个应用")
            } else {
                Text("\(model.items.count) 个窗口")
            }
        }
    }
}

// MARK: - 子视图

/// 字母直达模式下的角标；letter 为空时不占位。
struct QuickKeyBadge: View {
    let letter: String?
    /// 角标本身的边长与离图标边缘的间距；负值让角标探出图标边界。
    var size: CGFloat = 20
    var inset: CGFloat = -8

    var body: some View {
        if let letter {
            Text(letter.uppercased())
                .font(.system(size: size * 0.54, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.95))
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                        .fill(Color.black.opacity(0.7))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                )
                .padding(inset)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }
}

private struct GlassSelection: View {
    let cornerRadius: CGFloat
    let style: FocusStyle
    @Environment(\.colorScheme) private var colorScheme

    /// 「跟随系统」按当前外观落到具体的浅色 / 深色两套数值上。
    private var resolved: FocusStyle {
        guard style == .system else { return style }
        return colorScheme == .dark ? .deep : .light
    }

    private var fillColors: [Color] {
        switch resolved {
        case .light, .system:
            return [
                Color.white.opacity(0.26),
                Color.accentColor.opacity(0.28),
                Color.accentColor.opacity(0.12)
            ]
        case .deep:
            return [
                Color.white.opacity(0.14),
                Color.black.opacity(0.32),
                Color.black.opacity(0.20)
            ]
        }
    }

    private var borderColors: [Color] {
        switch resolved {
        case .light, .system:
            return [
                Color.white.opacity(0.70),
                Color.accentColor.opacity(0.35),
                Color.white.opacity(0.06)
            ]
        case .deep:
            return [
                Color.white.opacity(0.45),
                Color.white.opacity(0.14),
                Color.black.opacity(0.22)
            ]
        }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: fillColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: borderColors,
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(
                color: resolved == .light ? Color.accentColor.opacity(0.16) : Color.black.opacity(0.28),
                radius: resolved == .light ? 8 : 10,
                x: 0,
                y: resolved == .light ? 3 : 4
            )
    }
}

private struct StatusBadge: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.12)))
            .foregroundStyle(.secondary)
    }
}

private struct WindowThumbnail: View {
    let item: WindowItem
    let thumbnail: NSImage?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.black.opacity(0.22))

            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else if let icon = item.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 30, height: 30)
                    .opacity(item.isMinimized || item.isAppOnly ? 0.9 : 0.45)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct WindowRow: View {
    let item: WindowItem
    let isSelected: Bool
    let isOpen: Bool
    let showsIndicator: Bool
    let thumbnail: NSImage?
    let quickKey: String?
    let settings: AppSettings
    let rowHeight: CGFloat
    let onActivate: () -> Void
    let onMinimize: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false

    private var metrics: DisplayMetrics {
        DisplayMetrics(percent: settings.displayScalePercent)
    }

    private var thumbnailHeight: CGFloat {
        max(24, rowHeight - 16)
    }

    private var thumbnailWidth: CGFloat {
        let scale = rowHeight / max(metrics.thumbnailRowHeight, 1)
        let scaled = metrics.thumbnailWidth * scale
        // 行高被压缩时不要横向拉宽：宽度最多约为高度的 1.75 倍，保持接近窗口本身的比例。
        return max(80, min(scaled, thumbnailHeight * 1.75))
    }

    var body: some View {
        HStack(spacing: 12) {
            WindowThumbnail(
                item: item,
                thumbnail: thumbnail,
                width: thumbnailWidth,
                height: thumbnailHeight
            )
            .overlay(alignment: .bottomTrailing) {
                QuickKeyBadge(letter: quickKey)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.displayTitle)
                    .font(.system(size: metrics.thumbnailTitleFont, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 6) {
                    if !item.isAppOnly {
                        if let icon = item.appIcon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: metrics.thumbnailSubtitleFont + 2, height: metrics.thumbnailSubtitleFont + 2)
                        }
                        Text(item.appName)
                            .font(.system(size: metrics.thumbnailSubtitleFont))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if item.app?.isHidden == true {
                        StatusBadge(text: "隐藏")
                    } else if !item.isAppOnly && item.isMinimized {
                        StatusBadge(text: "最小化")
                    } else if !item.isAppOnly && !item.isOnScreen && !item.isStateUnverified {
                        StatusBadge(text: "其它空间")
                    }
                }
            }

            Spacer(minLength: 6)

            if !item.isAppOnly, isHovered || isSelected {
                HStack(spacing: 7) {
                    Button(action: onMinimize) {
                        Image(systemName: "minus.circle.fill")
                    }
                    .help("最小化")

                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .help("关闭窗口")
                }
                .buttonStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(height: rowHeight)
        .background {
            if isSelected {
                GlassSelection(cornerRadius: CGFloat(settings.cornerRadius), style: settings.focusStyle)
            } else if isHovered {
                RoundedRectangle(cornerRadius: CGFloat(settings.cornerRadius), style: .continuous)
                    .fill(Color.white.opacity(0.07))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: CGFloat(settings.cornerRadius), style: .continuous))
        .overlay(alignment: .leading) {
            if showsIndicator && isOpen {
                Circle()
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 5, height: 5)
                    .offset(x: 3)
            }
        }
        .onHover { hovered in
            withAnimation(.easeOut(duration: 0.1)) {
                isHovered = hovered
            }
        }
        .onTapGesture(perform: onActivate)
    }
}

private struct IconRow: View {
    let item: WindowItem
    let isSelected: Bool
    let isOpen: Bool
    let showsIndicator: Bool
    let rowHeight: CGFloat
    let focusStyle: FocusStyle
    let cornerRadius: CGFloat
    let percent: Int
    /// 仅图标自定义尺寸时的图标大小；为空时跟随百分比。
    var iconOverride: CGFloat? = nil
    let quickKey: String?
    /// 窗口标题与应用名是否排在同一行。
    var inlineTitles: Bool = false
    let onActivate: () -> Void

    @State private var isHovered = false

    /// 状态角标：隐藏 / 最小化 / 其它空间，两种排版共用。
    @ViewBuilder
    private var statusBadges: some View {
        if item.app?.isHidden == true {
            StatusBadge(text: "隐藏")
        } else if !item.isAppOnly && item.isMinimized {
            StatusBadge(text: "最小化")
        } else if !item.isAppOnly && !item.isOnScreen && !item.isStateUnverified {
            StatusBadge(text: "其它空间")
        }
    }

    private var metrics: DisplayMetrics { DisplayMetrics(percent: percent, iconSizeOverride: iconOverride) }

    private var iconSize: CGFloat {
        min(metrics.iconRowIcon, rowHeight - 18)
    }

    @ViewBuilder
    private var iconView: some View {
        if let icon = item.appIcon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: iconSize, height: iconSize)
        } else {
            Image(systemName: "macwindow")
                .font(.system(size: iconSize * 0.55))
                .frame(width: iconSize, height: iconSize)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            iconView
                .overlay(alignment: .bottomTrailing) {
                    // 角标跟着图标大小一起缩放，自定尺寸后不会出现大图标配小角标。
                    QuickKeyBadge(
                        letter: quickKey,
                        size: max(14, iconSize * 0.4),
                        inset: -max(14, iconSize * 0.4) * 0.35
                    )
                }

            if inlineTitles {
                // 标题与应用名同一行：列表更紧凑，长标题在尾部省略。
                HStack(spacing: 6) {
                    Text(item.displayTitle)
                        .font(.system(size: metrics.iconRowTitleFont, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !item.isAppOnly {
                        Text(item.appName)
                            .font(.system(size: metrics.iconRowSubtitleFont))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    statusBadges
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayTitle)
                        .font(.system(size: metrics.iconRowTitleFont, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        if !item.isAppOnly {
                            Text(item.appName)
                                .font(.system(size: metrics.iconRowSubtitleFont))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        statusBadges
                    }
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .frame(height: rowHeight)
        .background {
            if isSelected {
                GlassSelection(cornerRadius: cornerRadius, style: focusStyle)
            } else if isHovered {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(alignment: .leading) {
            if showsIndicator && isOpen {
                Circle()
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 5, height: 5)
                    .offset(x: 3)
            }
        }
        .onHover { hovered in
            withAnimation(.easeOut(duration: 0.1)) {
                isHovered = hovered
            }
        }
        .onTapGesture(perform: onActivate)
    }
}

private struct IconBarItem: View {
    let item: WindowItem
    let isSelected: Bool
    let isOpen: Bool
    let showsIndicator: Bool
    let iconSize: CGFloat
    let focusStyle: FocusStyle
    let cornerRadius: CGFloat
    let percent: Int
    /// 仅图标自定义尺寸时的图标大小；为空时跟随百分比。
    var iconOverride: CGFloat? = nil
    let quickKey: String?
    /// 是否给所有条目显示应用名；关闭时为「只显示焦点项」的系统切换器样式。
    let showsAllNames: Bool
    let onActivate: () -> Void

    private var bar: IconBarMetrics {
        IconBarMetrics(percent: percent, iconSizeOverride: iconOverride)
    }

    private var iconView: some View {
        Group {
            if let icon = item.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: iconSize, height: iconSize)
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: iconSize * 0.4))
                    .frame(width: iconSize, height: iconSize)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 上方留出少量空间，让图标在面板中接近垂直居中。
            Color.clear
                .frame(height: bar.topSpacer)

            ZStack {
                if isSelected {
                    GlassSelection(cornerRadius: ringRadius, style: focusStyle)
                        .frame(width: iconSize + bar.ringInset, height: iconSize + bar.ringInset)
                }

                iconView
                    .overlay(alignment: .bottomTrailing) {
                        // 角标跟随图标大小缩放，自定尺寸后保持视觉比例。
                        let badge = max(14, iconSize * 0.32)
                        QuickKeyBadge(letter: quickKey, size: badge, inset: -badge * 0.35)
                    }
            }
            .frame(width: iconSize + bar.ringInset, height: iconSize + bar.ringInset)
            // 指示灯画在选中框内部的下沿，紧贴图标底边，不额外占用布局高度。
            .overlay(alignment: .bottom) {
                if showsIndicator && isOpen {
                    Circle()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: bar.indicatorDot, height: bar.indicatorDot)
                        .padding(.bottom, max(2, bar.ringInset / 2 - 2))
                }
            }

            Color.clear
                .frame(width: iconSize + bar.ringInset, height: bar.indicatorSlot)

            // 有输入（搜索 / 字母直达）时常显名称方便定位；输入关闭时只显示焦点项，贴近系统切换器。
            Text(isSelected || showsAllNames ? item.appName : " ")
                .font(.system(size: bar.labelFont, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: iconSize + bar.ringInset, height: bar.labelHeight)
                .padding(.top, bar.labelSpacing)
                .opacity(isSelected ? 1 : (showsAllNames ? 0.8 : 0))
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onActivate)
    }

    private var ringRadius: CGFloat {
        min(cornerRadius, iconSize * 0.26)
    }
}

private struct ThumbnailCard: View {
    let item: WindowItem
    let isSelected: Bool
    let isOpen: Bool
    let showsIndicator: Bool
    let thumbnail: NSImage?
    let width: CGFloat
    let focusStyle: FocusStyle
    let cornerRadius: CGFloat
    let percent: Int
    let quickKey: String?
    let onActivate: () -> Void

    private var metrics: DisplayMetrics { DisplayMetrics(percent: percent) }

    var body: some View {
        VStack(spacing: 6) {
            WindowThumbnail(
                item: item,
                thumbnail: thumbnail,
                width: width,
                height: width * 0.62
            )
            .overlay(alignment: .bottomTrailing) {
                QuickKeyBadge(letter: quickKey)
            }

            Text(item.displayTitle)
                .font(.system(size: metrics.cardTitleFont, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: width)

            HStack(spacing: 4) {
                if showsIndicator && isOpen {
                    Circle()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 4.5, height: 4.5)
                }
                if !item.isAppOnly {
                    Text(item.appName)
                        .font(.system(size: metrics.cardSubtitleFont))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: width)
        }
        .padding(8)
        .background {
            if isSelected {
                GlassSelection(cornerRadius: cornerRadius, style: focusStyle)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onTapGesture(perform: onActivate)
    }
}
