import SwiftUI
import AppKit

struct IconBarMetrics {
    let percent: Int

    private var factor: CGFloat { CGFloat(percent) / 100 }
    /// 横向图标在标准尺寸上再放大 10%。
    private let iconBoost: CGFloat = 1.1

    var maxIcon: CGFloat { 80 * iconBoost * factor }
    var minIcon: CGFloat { 20 * iconBoost * factor }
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
        return min(maxIcon, max(minIcon, itemWidth - ringInset))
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

    private var factor: CGFloat { CGFloat(percent) / 100 }

    // 纵向：缩略图
    var thumbnailRowHeight: CGFloat { 120 * factor }
    var thumbnailWidth: CGFloat { 190 * factor }
    var thumbnailTitleFont: CGFloat { 13 * factor }
    var thumbnailSubtitleFont: CGFloat { 11 * factor }

    // 纵向：仅图标
    var iconRowHeight: CGFloat { 64 * factor }
    var iconRowIcon: CGFloat { 34 * factor }
    var iconRowTitleFont: CGFloat { 12 * factor }
    var iconRowSubtitleFont: CGFloat { 10 * factor }

    // 横向：缩略图卡片
    var cardWidth: CGFloat { 200 * factor }
    var cardTitleFont: CGFloat { 11 * factor }
    var cardSubtitleFont: CGFloat { 10 * factor }

    var cardHeight: CGFloat {
        cardHeight(forWidth: cardWidth)
    }

    /// 横向缩略图卡片按实际宽度等比缩放，用于条目多时收纳进一个面板。
    func cardHeight(forWidth width: CGFloat) -> CGFloat {
        width * 0.62 + 62
    }

    /// 横向缩略图网格：一行放不下就换行；整体高度仍超出时再等比缩小卡片。
    func thumbnailGrid(
        count: Int,
        maxWidth: CGFloat,
        maxHeight: CGFloat,
        spacing: CGFloat = 6,
        horizontalPadding: CGFloat = 20,
        verticalChrome: CGFloat = 50
    ) -> ThumbnailGridLayout {
        let count = max(count, 1)
        let minCardWidth: CGFloat = 90
        // ThumbnailCard 自身带 8pt 内边距，排布时要把两侧内边距计入总宽，否则最外侧卡片会被面板裁切。
        let cardInset: CGFloat = 16
        var cardWidth = self.cardWidth

        for _ in 0..<4 {
            let maxColumns = max(1, Int((maxWidth - horizontalPadding + spacing) / (cardWidth + cardInset + spacing)))
            let rows = Int(ceil(Double(count) / Double(maxColumns)))
            // 行数确定后把卡片均匀分配到每一行，避免最后一行只剩一两个。
            let columns = max(1, Int(ceil(Double(count) / Double(rows))))
            let width = min(
                CGFloat(columns) * (cardWidth + cardInset) + CGFloat(columns - 1) * spacing + horizontalPadding,
                maxWidth
            )
            let height = CGFloat(rows) * (cardHeight(forWidth: cardWidth) + cardInset)
                + CGFloat(max(rows - 1, 0)) * spacing
                + verticalChrome

            if height <= maxHeight || cardWidth <= minCardWidth {
                return ThumbnailGridLayout(
                    columns: columns,
                    rows: rows,
                    cardWidth: cardWidth,
                    width: width,
                    height: min(height, maxHeight)
                )
            }

            let usableHeight = max(maxHeight - verticalChrome, 120)
            let contentHeight = max(height - verticalChrome, 1)
            cardWidth = max(minCardWidth, cardWidth * usableHeight / contentHeight * 0.98)
        }

        let maxColumns = max(1, Int((maxWidth - horizontalPadding + spacing) / (cardWidth + cardInset + spacing)))
        let rows = Int(ceil(Double(count) / Double(maxColumns)))
        let columns = max(1, Int(ceil(Double(count) / Double(rows))))
        return ThumbnailGridLayout(
            columns: columns,
            rows: rows,
            cardWidth: cardWidth,
            width: min(
                CGFloat(columns) * (cardWidth + cardInset) + CGFloat(columns - 1) * spacing + horizontalPadding,
                maxWidth
            ),
            height: maxHeight
        )
    }

    var horizontalPanelHeight: CGFloat {
        cardHeight + 40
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
            // 纵向排列下可拖动面板；横向排列不接管拖动，保持原有手感。
            .gesture(panelDragGesture, including: settings.layout == .vertical ? .all : .subviews)
        }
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

    private var panelContent: some View {
        VStack(spacing: 0) {
            content

            if !isMinimalBar {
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
        } else if model.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "rectangle.on.rectangle.slash")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.secondary)
                Text("没有可切换的窗口")
                    .font(.system(size: 13, weight: .medium))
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        let baseRowHeight = DisplayMetrics(percent: settings.displayScalePercent).iconRowHeight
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
            let spacing: CGFloat = 6
            let layout = DisplayMetrics(percent: settings.displayScalePercent).thumbnailGrid(
                count: model.items.count,
                maxWidth: geometry.size.width,
                maxHeight: geometry.size.height + 50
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
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private var horizontalIconBar: some View {
        let bar = IconBarMetrics(percent: settings.displayScalePercent)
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
        // 只保留「关闭 / 取消」两个操作提示，中间窗口数量、右侧当前快捷键。
        ZStack {
            if let status = model.statusMessage {
                Text(status)
                    .foregroundStyle(.orange)
                    .fixedSize()
            } else {
                Text(model.isLoading ? "正在读取…" : "\(model.items.count) \(settings.grouping == .app ? "个应用" : "个窗口")")
                    .fixedSize()
            }

            HStack(spacing: 12) {
                if model.settings.quickCloseEnabled {
                    Text("⌘⌫ 关闭")
                }
                Text("⎋ 取消")

                Spacer(minLength: 12)

                Text(model.activeHotkeyLabel.isEmpty ? settings.hotkey.displayString : model.activeHotkeyLabel)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .fixedSize()
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - 子视图

private struct GlassSelection: View {
    let cornerRadius: CGFloat
    let style: FocusStyle

    private var fillColors: [Color] {
        switch style {
        case .light:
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
        switch style {
        case .light:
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
                color: style == .light ? Color.accentColor.opacity(0.16) : Color.black.opacity(0.28),
                radius: style == .light ? 8 : 10,
                x: 0,
                y: style == .light ? 3 : 4
            )
    }
}

private struct StatusBadge: View {
    let text: String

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
                    } else if !item.isAppOnly && !item.isOnScreen {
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
    let onActivate: () -> Void

    @State private var isHovered = false

    private var metrics: DisplayMetrics { DisplayMetrics(percent: percent) }

    var body: some View {
        HStack(spacing: 10) {
            if let icon = item.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(
                        width: min(metrics.iconRowIcon, rowHeight - 18),
                        height: min(metrics.iconRowIcon, rowHeight - 18)
                    )
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: metrics.iconRowIcon * 0.55))
                    .frame(width: metrics.iconRowIcon, height: metrics.iconRowIcon)
            }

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
                    if item.app?.isHidden == true {
                        StatusBadge(text: "隐藏")
                    } else if !item.isAppOnly && item.isMinimized {
                        StatusBadge(text: "最小化")
                    } else if !item.isAppOnly && !item.isOnScreen {
                        StatusBadge(text: "其它空间")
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
    let onActivate: () -> Void

    private var bar: IconBarMetrics { IconBarMetrics(percent: percent) }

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

            Text(isSelected ? item.appName : " ")
                .font(.system(size: bar.labelFont, weight: .semibold))
                .lineLimit(1)
                .frame(width: iconSize + bar.ringInset, height: bar.labelHeight)
                .padding(.top, bar.labelSpacing)
                .opacity(isSelected ? 1 : 0)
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
