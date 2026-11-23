import AppKit
import SwiftUI

struct SettingsSubtitleFontOption: Identifiable, Equatable {
    static let systemFontID = "__system_font__"

    let id: String
    let title: String
    let fontName: String?

    static func systemFont(title: String) -> SettingsSubtitleFontOption {
        SettingsSubtitleFontOption(
            id: systemFontID,
            title: title,
            fontName: nil
        )
    }

    func matches(
        selectedFontName: String?,
        resolvedFamilyName: String? = nil
    ) -> Bool {
        guard let selectedFontName, !selectedFontName.isEmpty else {
            return fontName == nil
        }
        if fontName == selectedFontName || title == selectedFontName {
            return true
        }
        if let resolvedFamilyName {
            return title == resolvedFamilyName || fontName == resolvedFamilyName
        }
        if let nsFont = NSFont(name: selectedFontName, size: 12),
           nsFont.familyName == title {
            return true
        }
        return false
    }
}

/// Shared Settings dropdown trigger shared by Language and Subtitle Font rows.
struct WorkbenchSettingsPopupTrigger: View {
    let title: String
    let isOpen: Bool
    var accessibilityNodeID: String? = nil
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                Text(title)
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeControl,
                        weight: .regular
                    ))
                    .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                AppIconImage(
                    .caretDown,
                    size: WorkbenchControlMetrics.redesignSelectIndicatorSymbolFontSizeMacOS
                )
                .foregroundStyle(WorkbenchRedesignColors.textSecondary)
            }
            .padding(.horizontal, WorkbenchControlMetrics.redesignFieldPaddingX)
            .frame(
                width: WorkbenchControlMetrics.redesignSettingsPopupWidth,
                height: WorkbenchControlMetrics.redesignFieldHeight
            )
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    style: .continuous
                )
                .fill(
                    isPressed
                        ? WorkbenchRedesignColors.bgPressed
                        : (isOpen || isHovered
                            ? WorkbenchRedesignColors.bgHover
                            : WorkbenchRedesignColors.bgControl)
                )
            )
            .overlay(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    style: .continuous
                )
                .strokeBorder(
                    (isPressed || isOpen || isHovered)
                        ? WorkbenchRedesignColors.borderControlHover
                        : WorkbenchRedesignColors.borderControl,
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .workbenchControlAccessibility(
            nodeID: accessibilityNodeID,
            cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
            onActivate: {
                action()
                return true
            }
        )
        .onPointerHover { isHovered = $0 }
    }
}

struct SettingsSubtitleFontMenu: View {
    struct Metrics: Equatable {
        let itemStackWidth: CGFloat
        let dividerHeight: CGFloat
    }

    private static let rowHeight = WorkbenchControlMetrics.redesignMenuItemHeight
    private static let defaultDividerHeight = 1 + WorkbenchControlMetrics.redesignMenuDividerGap * 2
    private static let overscanRows = 8
    private static let quantizeStep = 4

    let systemFontTitle: String
    let availableFonts: [SettingsSubtitleFontOption]
    let selectedFontName: String?
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    var itemStackWidth: CGFloat? = nil
    var dividerHeight: CGFloat = Self.defaultDividerHeight
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (SettingsSubtitleFontOption) -> Void

    @State private var scrollController = WorkbenchScrollViewController()
    @State private var quantizedWindowStart: Int? = nil

    private var resolvedDividerHeight: CGFloat {
        availableFonts.isEmpty ? 0 : dividerHeight
    }

    private var resolvedQuantizedWindowStart: Int {
        quantizedWindowStart ?? Self.initialQuantizedWindowStart(
            selectedFontName: selectedFontName,
            availableFonts: availableFonts,
            systemFontTitle: systemFontTitle,
            dividerHeight: resolvedDividerHeight,
            maximumHeight: maximumHeight
        )
    }

    var body: some View {
        let resolvedWidth = itemStackWidth
            ?? Self.measureMetrics(
                systemFontTitle: systemFontTitle,
                availableFonts: availableFonts
            ).itemStackWidth
        let resolvedFamilyName = SettingsStore.resolvedFamilyName(
            for: selectedFontName
        )
        let systemOption = SettingsSubtitleFontOption.systemFont(
            title: systemFontTitle
        )
        let sliceRange = visibleFontSliceRange()
        let topSpacerHeight = CGFloat(sliceRange.lowerBound) * Self.rowHeight
        let bottomSpacerHeight = CGFloat(
            max(0, availableFonts.count - sliceRange.upperBound)
        ) * Self.rowHeight

        WorkbenchPopoverPanel(
            maximumHeight: maximumHeight,
            checkedPosition: Self.checkedPosition(
                selectedFontName: selectedFontName,
                availableFonts: availableFonts,
                systemFontTitle: systemFontTitle
            ),
            scrollController: scrollController,
            rowVerticalRange: { position, includeEdgePadding in
                Self.rowVerticalRange(
                    for: position,
                    availableFontCount: availableFonts.count,
                    dividerHeight: resolvedDividerHeight,
                    includeEdgePadding: includeEdgePadding
                )
            },
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                WorkbenchPopoverRow(
                    title: systemOption.title,
                    isSelected: systemOption.matches(
                        selectedFontName: selectedFontName,
                        resolvedFamilyName: resolvedFamilyName
                    ),
                    isHighlighted: highlight.isSelected(0),
                    isRowHovered: highlight.isHovered(0),
                    isAccessibilityFocused: highlight.isAccessibilityFocused(0),
                    showsCheckmarkSlot: true,
                    action: {
                        onSelect(systemOption)
                    },
                    onHoverChange: { isHovered in
                        highlight.noteHover(isHovered, at: 0)
                    }
                )
                .id(0)

                if !availableFonts.isEmpty {
                    WorkbenchMenuDivider()

                    if topSpacerHeight > 0 {
                        Color.clear
                            .frame(height: topSpacerHeight)
                            .allowsHitTesting(false)
                    }

                    ForEach(sliceRange, id: \.self) { fontIndex in
                        let option = availableFonts[fontIndex]
                        let position = fontIndex + 1
                        WorkbenchPopoverRow(
                            title: option.title,
                            isSelected: option.matches(
                                selectedFontName: selectedFontName,
                                resolvedFamilyName: resolvedFamilyName
                            ),
                            isHighlighted: highlight.isSelected(position),
                            isRowHovered: highlight.isHovered(position),
                            isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                            showsCheckmarkSlot: true,
                            action: {
                                onSelect(option)
                            },
                            onHoverChange: { isHovered in
                                highlight.noteHover(isHovered, at: position)
                            }
                        )
                        .id(position)
                    }

                    if bottomSpacerHeight > 0 {
                        Color.clear
                            .frame(height: bottomSpacerHeight)
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(width: resolvedWidth, alignment: .leading)
            .onAppear {
                bindScrollController()
            }
        }
    }

    static func option(
        at position: Int,
        availableFonts: [SettingsSubtitleFontOption],
        systemFontTitle: String
    ) -> SettingsSubtitleFontOption? {
        if position == 0 {
            return .systemFont(title: systemFontTitle)
        }
        let fontIndex = position - 1
        guard availableFonts.indices.contains(fontIndex) else {
            return nil
        }
        return availableFonts[fontIndex]
    }

    private func visibleFontSliceRange() -> Range<Int> {
        guard !availableFonts.isEmpty else {
            return 0..<0
        }
        let visibleCount = max(1, Int(ceil(maximumHeight / Self.rowHeight)))
        let start = min(max(0, resolvedQuantizedWindowStart), availableFonts.count)
        let span = visibleCount + Self.overscanRows * 2 + Self.quantizeStep
        let end = min(availableFonts.count, start + span)
        return start..<end
    }

    private func bindScrollController() {
        let startY = MenuMetrics.padding + Self.rowHeight + resolvedDividerHeight
        scrollController.onVerticalScrollChange = { offsetY, _ in
            let nextQuantized = Self.quantizedWindowStart(forOffsetY: offsetY, fontsStartY: startY)
            if nextQuantized != resolvedQuantizedWindowStart {
                quantizedWindowStart = nextQuantized
            }
        }
    }

    private static func rowVerticalRange(
        for position: Int,
        availableFontCount: Int,
        dividerHeight: CGFloat,
        includeEdgePadding: Bool
    ) -> (minY: CGFloat, maxY: CGFloat) {
        if position <= 0 {
            return (
                minY: includeEdgePadding ? 0 : MenuMetrics.padding,
                maxY: MenuMetrics.padding + rowHeight
            )
        }
        let resolvedDivider = availableFontCount > 0 ? dividerHeight : 0
        let startY = MenuMetrics.padding + rowHeight + resolvedDivider
        let fontIndex = min(max(0, position - 1), max(0, availableFontCount - 1))
        let rowMinY = startY + CGFloat(fontIndex) * rowHeight
        let rowMaxY = rowMinY + rowHeight
        let contentHeight = startY + CGFloat(availableFontCount) * rowHeight + MenuMetrics.padding
        return (
            minY: rowMinY,
            maxY: (includeEdgePadding && position == availableFontCount) ? contentHeight : rowMaxY
        )
    }

    static func checkedPosition(
        selectedFontName: String?,
        availableFonts: [SettingsSubtitleFontOption],
        systemFontTitle: String = ""
    ) -> Int? {
        let resolvedFamilyName = SettingsStore.resolvedFamilyName(for: selectedFontName)
        let systemOption = SettingsSubtitleFontOption.systemFont(title: systemFontTitle)
        if systemOption.matches(
            selectedFontName: selectedFontName,
            resolvedFamilyName: resolvedFamilyName
        ) {
            return 0
        }
        if let fontIndex = availableFonts.firstIndex(where: {
            $0.matches(selectedFontName: selectedFontName, resolvedFamilyName: resolvedFamilyName)
        }) {
            return fontIndex + 1
        }
        return nil
    }

    static func quantizedWindowStart(forOffsetY offsetY: CGFloat, fontsStartY: CGFloat) -> Int {
        let rawFirstVisible = max(0, Int(floor((offsetY - fontsStartY) / rowHeight)))
        return max(0, (rawFirstVisible / quantizeStep) * quantizeStep - overscanRows)
    }

    static func initialQuantizedWindowStart(
        selectedFontName: String?,
        availableFonts: [SettingsSubtitleFontOption],
        systemFontTitle: String,
        dividerHeight: CGFloat = defaultDividerHeight,
        maximumHeight: CGFloat = MenuMetrics.maximumHeight
    ) -> Int {
        guard !availableFonts.isEmpty,
              let position = checkedPosition(
                  selectedFontName: selectedFontName,
                  availableFonts: availableFonts,
                  systemFontTitle: systemFontTitle
              ),
              position > 0
        else {
            return 0
        }
        let startY = MenuMetrics.padding + rowHeight + dividerHeight
        let contentHeight = startY + CGFloat(availableFonts.count) * rowHeight + MenuMetrics.padding
        let range = rowVerticalRange(
            for: position,
            availableFontCount: availableFonts.count,
            dividerHeight: dividerHeight,
            includeEdgePadding: false
        )
        guard let targetOffset = WorkbenchScrollViewController.centeredVerticalOffset(
            rowMinY: range.minY,
            rowMaxY: range.maxY,
            contentHeight: contentHeight,
            viewportHeight: floor(maximumHeight)
        ) else {
            return 0
        }
        return quantizedWindowStart(forOffsetY: targetOffset, fontsStartY: startY)
    }

    @MainActor
    private static var cachedMetricsKey: String?
    @MainActor
    private static var cachedMetrics: Metrics?

    @MainActor
    static func measureMetrics(
        systemFontTitle: String,
        availableFonts: [SettingsSubtitleFontOption]
    ) -> Metrics {
        let key = "\(systemFontTitle)|\(availableFonts.count)|\(availableFonts.first?.id ?? "")|\(availableFonts.last?.id ?? "")"
        if cachedMetricsKey == key, let cached = cachedMetrics {
            return cached
        }
        let font = NSFont.systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeTable,
            weight: .regular
        )
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        var candidateTitles: [String] = [systemFontTitle]
        let topFontTitles = availableFonts
            .map { option in
                (
                    title: option.title,
                    width: (option.title as NSString).size(withAttributes: attributes).width
                )
            }
            .sorted { $0.width > $1.width }
            .prefix(3)
            .map(\.title)
        candidateTitles.append(contentsOf: topFontTitles)

        let rowHost = NSHostingView(
            rootView: VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(candidateTitles.enumerated()), id: \.offset) { _, title in
                    WorkbenchPopoverRow(
                        title: title,
                        showsCheckmarkSlot: true
                    )
                }
            }
            .fixedSize()
        )
        rowHost.layoutSubtreeIfNeeded()
        let itemStackWidth = ceil(rowHost.fittingSize.width)

        let dividerHost = NSHostingView(
            rootView: WorkbenchMenuDivider()
                .frame(width: max(1, itemStackWidth))
                .fixedSize(horizontal: false, vertical: true)
        )
        dividerHost.layoutSubtreeIfNeeded()
        let dividerHeight = max(1, ceil(dividerHost.fittingSize.height))

        let metrics = Metrics(
            itemStackWidth: itemStackWidth,
            dividerHeight: dividerHeight
        )
        cachedMetricsKey = key
        cachedMetrics = metrics
        return metrics
    }

    static func panelSize(
        availableFontCount: Int,
        itemStackWidth: CGFloat,
        dividerHeight: CGFloat = defaultDividerHeight,
        maximumHeight: CGFloat = MenuMetrics.maximumHeight
    ) -> CGSize {
        let resolvedDivider = availableFontCount > 0 ? dividerHeight : 0
        let contentHeight = rowHeight
            + resolvedDivider
            + CGFloat(availableFontCount) * rowHeight
        return MenuMetrics.panelSize(
            itemStackWidth: itemStackWidth,
            contentHeight: contentHeight,
            maximumHeight: maximumHeight
        )
    }
}
