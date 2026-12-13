import AppKit
import CoreText
import SwiftUI

private struct WorkbenchLazyItemIDKey: EnvironmentKey {
    static let defaultValue: AnyHashable? = nil
}

private struct WorkbenchInsideClickableRowCardKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var workbenchLazyItemID: AnyHashable? {
        get { self[WorkbenchLazyItemIDKey.self] }
        set { self[WorkbenchLazyItemIDKey.self] = newValue }
    }

    var workbenchInsideClickableRowCard: Bool {
        get { self[WorkbenchInsideClickableRowCardKey.self] }
        set { self[WorkbenchInsideClickableRowCardKey.self] = newValue }
    }
}

extension View {
    func workbenchLazyItemID(_ id: AnyHashable?) -> some View {
        environment(\.workbenchLazyItemID, id)
    }
}

/// Reusable static text component supporting mouse drag selection, double-click word
/// selection, triple-click select-all, `Cmd + C` copy, `.iBeam` / `.grab` pointer shape,
/// and optional single-click action disambiguated from drag selection.
struct WorkbenchSelectableText: View {
    let text: String
    var fullCopyText: String? = nil
    var fontSize: CGFloat = WorkbenchControlMetrics.redesignFontSizeBody
    var weight: Font.Weight = .regular
    var monospacedDigits: Bool = false
    var color: Color = WorkbenchRedesignColors.textPrimary
    var lineLimit: Int? = nil
    var lineHeight: CGFloat? = nil
    var truncationMode: Text.TruncationMode = .tail
    var alignment: TextAlignment = .leading
    var isSelectable: Bool = true
    var preferredPointerShape: PointerShape = .iBeam
    var showsUnderline: Bool = false
    var allowsMenuModalInteraction: Bool = false
    var onTap: (() -> Void)? = nil
    var tapContainsWindowPoint: ((CGPoint) -> Bool)? = nil
    var truncationTooltipScenarioID: String? = nil
    var lazyLineIndex: Int = 0
    var prefersNewlineHorizontalCopySeparator: Bool = false
    var usesNativeMultilineHeight: Bool = false

    @Environment(\.interfaceLayerContext) private var interfaceLayerContext
    @Environment(\.workbenchDialogID) private var dialogID
    @Environment(\.workbenchLazyItemID) private var lazyItemID
    @Environment(\.workbenchInsideClickableRowCard) private var isInsideClickableRowCard

    init(
        _ text: String,
        fullCopyText: String? = nil,
        fontSize: CGFloat = WorkbenchControlMetrics.redesignFontSizeBody,
        weight: Font.Weight = .regular,
        monospacedDigits: Bool = false,
        color: Color = WorkbenchRedesignColors.textPrimary,
        lineLimit: Int? = nil,
        lineHeight: CGFloat? = nil,
        truncationMode: Text.TruncationMode = .tail,
        alignment: TextAlignment = .leading,
        isSelectable: Bool = true,
        preferredPointerShape: PointerShape = .iBeam,
        showsUnderline: Bool = false,
        allowsMenuModalInteraction: Bool = false,
        onTap: (() -> Void)? = nil,
        tapContainsWindowPoint: ((CGPoint) -> Bool)? = nil,
        truncationTooltipScenarioID: String? = nil,
        lazyLineIndex: Int = 0,
        prefersNewlineHorizontalCopySeparator: Bool = false,
        usesNativeMultilineHeight: Bool = false
    ) {
        self.text = text
        self.fullCopyText = fullCopyText
        self.fontSize = fontSize
        self.weight = weight
        self.monospacedDigits = monospacedDigits
        self.color = color
        self.lineLimit = lineLimit
        self.lineHeight = lineHeight
        self.truncationMode = truncationMode
        self.alignment = alignment
        self.isSelectable = isSelectable
        self.preferredPointerShape = preferredPointerShape
        self.showsUnderline = showsUnderline
        self.allowsMenuModalInteraction = allowsMenuModalInteraction
        self.onTap = onTap
        self.tapContainsWindowPoint = tapContainsWindowPoint
        self.truncationTooltipScenarioID = truncationTooltipScenarioID
        self.lazyLineIndex = lazyLineIndex
        self.prefersNewlineHorizontalCopySeparator = prefersNewlineHorizontalCopySeparator
        self.usesNativeMultilineHeight = usesNativeMultilineHeight
    }

    private var swiftUIFont: Font {
        let base = Font.system(size: fontSize, weight: weight)
        return monospacedDigits ? base.monospacedDigit() : base
    }

    private var nsFont: NSFont {
        let nsWeight = Self.nsFontWeight(for: weight)
        if monospacedDigits {
            return .monospacedDigitSystemFont(ofSize: fontSize, weight: nsWeight)
        }
        return .systemFont(ofSize: fontSize, weight: nsWeight)
    }

    private var nsAlignment: NSTextAlignment {
        switch alignment {
        case .leading:
            return .left
        case .center:
            return .center
        case .trailing:
            return .right
        }
    }

    private var usesNativeTextView: Bool {
        (isSelectable || onTap != nil) && !text.isEmpty
    }

    var body: some View {
        let resolvedLineHeight: CGFloat? = (lineHeight ?? 0) > 0 ? lineHeight : nil
        let verticalBleed = Self.selectionVerticalBleed(
            fontSize: fontSize,
            lineHeight: resolvedLineHeight
        )
        let sizedContent = WorkbenchSelectableTextSizingLayout(
            text: text,
            font: nsFont,
            lineLimit: lineLimit,
            lineHeight: resolvedLineHeight,
            truncationMode: truncationMode,
            truncatesTail: truncationMode == .tail,
            usesNativeTextView: usesNativeTextView,
            usesNativeMultilineHeight: usesNativeMultilineHeight
        ) {
            Text(text)
                .font(swiftUIFont)
                .foregroundStyle(color)
                .lineLimit(lineLimit)
                .truncationMode(truncationMode)
                .multilineTextAlignment(alignment)
                .opacity(usesNativeTextView ? 0 : 1)
        }
        Group {
            if !usesNativeTextView,
               lineLimit == 1,
               let scenarioID = truncationTooltipScenarioID,
               !scenarioID.isEmpty
            {
                sizedContent.workbenchTruncatedTooltip(
                    scenarioID: scenarioID,
                    label: fullCopyText ?? text
                )
            } else {
                sizedContent
            }
        }
        .overlay {
            if usesNativeTextView {
                WorkbenchSelectableTextRepresentable(
                    text: text,
                    fullCopyText: fullCopyText,
                    font: nsFont,
                    textColor: NSColor(color),
                    alignment: nsAlignment,
                    lineLimit: lineLimit,
                    lineHeight: resolvedLineHeight,
                    verticalBleed: verticalBleed,
                    truncatesTail: truncationMode == .tail,
                    truncationMode: truncationMode,
                    isSelectable: isSelectable,
                    allowsMultiClickSelection: !isInsideClickableRowCard && onTap == nil,
                    preferredPointerShape: (isInsideClickableRowCard && onTap == nil) ? .grab : preferredPointerShape,
                    showsUnderline: showsUnderline,
                    allowsMenuModalInteraction: allowsMenuModalInteraction,
                    onTap: onTap,
                    tapContainsWindowPoint: tapContainsWindowPoint,
                    truncationTooltipScenarioID: truncationTooltipScenarioID,
                    interfaceLayerContext: interfaceLayerContext,
                    dialogID: dialogID,
                    lazyItemID: lazyItemID,
                    lazyLineIndex: lazyLineIndex,
                    prefersNewlineHorizontalCopySeparator: prefersNewlineHorizontalCopySeparator
                )
                .padding(.vertical, -verticalBleed)
            }
        }
    }

    private static func selectionVerticalBleed(
        fontSize: CGFloat,
        lineHeight: CGFloat?
    ) -> CGFloat {
        let selectionHeight = ReadOnlyTextSelectionMetrics
            .verticalBounds(baselineY: 0, fontSize: fontSize)
            .height
        if let lineHeight, lineHeight > 0 {
            let overflow = max(0, (selectionHeight - lineHeight) / 2)
            return overflow > 0 ? ceil(overflow + 2) : 0
        }
        return max(4, ceil(fontSize * 0.25))
    }

    private static func nsFontWeight(for weight: Font.Weight) -> NSFont.Weight {
        switch weight {
        case .ultraLight:
            return .ultraLight
        case .thin:
            return .thin
        case .light:
            return .light
        case .regular:
            return .regular
        case .medium:
            return .medium
        case .semibold:
            return .semibold
        case .bold:
            return .bold
        case .heavy:
            return .heavy
        case .black:
            return .black
        default:
            return .regular
        }
    }
}

private struct WorkbenchSelectableTextSizingLayout: Layout {
    let text: String
    let font: NSFont
    let lineLimit: Int?
    let lineHeight: CGFloat?
    let truncationMode: Text.TruncationMode
    let truncatesTail: Bool
    let usesNativeTextView: Bool
    let usesNativeMultilineHeight: Bool

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        if usesNativeTextView, lineLimit == 1 {
            let resolvedWidth = WorkbenchSelectableTextNSView.measuredSingleLineWidth(
                for: text,
                font: font,
                truncationMode: truncationMode,
                truncatesTail: truncatesTail,
                availableWidth: proposal.width
            )
            let resolvedHeight: CGFloat
            if let lineHeight, lineHeight > 0 {
                resolvedHeight = lineHeight
            } else {
                resolvedHeight = subview.sizeThatFits(.unspecified).height
            }
            return CGSize(width: resolvedWidth, height: resolvedHeight)
        }
        if usesNativeTextView,
           usesNativeMultilineHeight,
           lineLimit == nil,
           let proposedWidth = proposal.width,
           proposedWidth.isFinite,
           proposedWidth > 0
        {
            let measuredHeight = WorkbenchSelectableTextNSView.measuredMultilineHeight(
                for: text,
                font: font,
                lineHeight: lineHeight,
                lineLimit: nil,
                truncatesTail: truncatesTail,
                width: proposedWidth
            )
            return CGSize(width: proposedWidth, height: measuredHeight)
        }
        let baseSize = subview.sizeThatFits(proposal)
        guard let lineHeight, lineHeight > 0 else {
            return baseSize
        }
        if lineLimit == 1 {
            return CGSize(width: baseSize.width, height: lineHeight)
        }
        let targetWidth: CGFloat
        if let proposedWidth = proposal.width, proposedWidth.isFinite, proposedWidth > 0 {
            targetWidth = proposedWidth
        } else {
            targetWidth = baseSize.width
        }
        let measuredHeight = WorkbenchSelectableTextNSView.measuredMultilineHeight(
            for: text,
            font: font,
            lineHeight: lineHeight,
            lineLimit: lineLimit,
            truncatesTail: truncatesTail,
            width: targetWidth
        )
        return CGSize(
            width: targetWidth,
            height: max(baseSize.height, measuredHeight)
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        for subview in subviews {
            subview.place(
                at: bounds.origin,
                proposal: ProposedViewSize(bounds.size)
            )
        }
    }

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard lineHeight == nil, let subview = subviews.first else {
            return nil
        }
        let dimensions = subview.dimensions(in: ProposedViewSize(bounds.size))
        if let explicit = dimensions[explicit: guide] {
            return bounds.minY + explicit
        }
        if guide == .firstTextBaseline || guide == .lastTextBaseline {
            return bounds.minY + dimensions[guide]
        }
        return nil
    }
}

private struct WorkbenchSelectableTextRepresentable: NSViewRepresentable {
    let text: String
    let fullCopyText: String?
    let font: NSFont
    let textColor: NSColor
    let alignment: NSTextAlignment
    let lineLimit: Int?
    let lineHeight: CGFloat?
    let verticalBleed: CGFloat
    let truncatesTail: Bool
    let truncationMode: Text.TruncationMode?
    let isSelectable: Bool
    let allowsMultiClickSelection: Bool
    let preferredPointerShape: PointerShape
    let showsUnderline: Bool
    let allowsMenuModalInteraction: Bool
    let onTap: (() -> Void)?
    let tapContainsWindowPoint: ((CGPoint) -> Bool)?
    let truncationTooltipScenarioID: String?
    let interfaceLayerContext: InterfaceLayerContext
    let dialogID: WorkbenchDialogAccessibilityID?
    let lazyItemID: AnyHashable?
    let lazyLineIndex: Int
    let prefersNewlineHorizontalCopySeparator: Bool

    func makeNSView(context: Context) -> WorkbenchSelectableTextNSView {
        let view = WorkbenchSelectableTextNSView()
        update(view, environment: context.environment)
        return view
    }

    func updateNSView(_ nsView: WorkbenchSelectableTextNSView, context: Context) {
        update(nsView, environment: context.environment)
    }

    static func dismantleNSView(_ nsView: WorkbenchSelectableTextNSView, coordinator _: ()) {
        MainActor.assumeIsolated {
            nsView.endTruncationTooltip()
            WorkbenchStaticTextSelectionCoordinator.shared.handleViewUnmounted(nsView)
        }
    }

    private func update(_ view: WorkbenchSelectableTextNSView, environment: EnvironmentValues) {
        view.configure(
            text: text,
            fullCopyText: fullCopyText,
            font: font,
            textColor: textColor,
            alignment: alignment,
            lineLimit: lineLimit,
            lineHeight: lineHeight,
            verticalBleed: verticalBleed,
            truncatesTail: truncatesTail,
            truncationMode: truncationMode,
            isSelectable: isSelectable,
            allowsMultiClickSelection: allowsMultiClickSelection,
            preferredPointerShape: preferredPointerShape,
            showsUnderline: showsUnderline,
            allowsMenuModalInteraction: allowsMenuModalInteraction,
            onTap: onTap,
            tapContainsWindowPoint: tapContainsWindowPoint,
            truncationTooltipScenarioID: truncationTooltipScenarioID,
            isPlayerUIVisible: environment.isPlayerUIVisible,
            interfaceLayers: environment.interfaceLayers,
            interfaceLayerContext: interfaceLayerContext,
            dialogID: dialogID,
            lazyItemID: lazyItemID,
            lazyLineIndex: lazyLineIndex,
            prefersNewlineHorizontalCopySeparator: prefersNewlineHorizontalCopySeparator,
            pageChromeRole: environment.workbenchPageChromeRole,
            pageScrollbar: environment.workbenchPageScrollbar
        )
    }
}

@MainActor
final class WorkbenchSelectableTextNSView:
    NSView,
    PointerShapeProviding
{
    private struct LineFragmentLayout {
        let lineFragmentRect: CGRect
        let usedRect: CGRect
        let glyphRange: NSRange
        let charRange: NSRange
        let truncatedGlyphRange: NSRange?
        let originalBaselineY: CGFloat
        let lowestUnderlineOffset: CGFloat
        let deltaY: CGFloat
    }

    private struct AppliedTextStorageState: Equatable {
        let text: String
        let font: NSFont
        let textColor: NSColor
        let alignment: NSTextAlignment
        let lineBreakMode: NSLineBreakMode
        let lineHeight: CGFloat?
    }

    private final class SingleLineMeasurementCache: @unchecked Sendable {
        private struct NaturalWidthKey: Hashable {
            let text: String
            let font: NSFont
        }

        private struct RecentTruncatedEntry {
            let text: String
            let font: NSFont
            let breakMode: NSLineBreakMode
            let availableWidth: CGFloat
            let ceiledUsedWidth: CGFloat?
            let containerWidth: CGFloat
            let usedWidth: CGFloat
        }

        private static let maxNaturalEntries = 512
        private static let maxRecentTruncatedEntries = 16

        private let lock = NSLock()
        private let textStorage = NSTextStorage()
        private let layoutManager = NSLayoutManager()
        private let textContainer = NSTextContainer()
        private var loadedText: String?
        private var loadedFont: NSFont?
        private var loadedBreakMode: NSLineBreakMode?
        private var naturalWidths: [NaturalWidthKey: CGFloat] = [:]
        private var recentTruncated: [RecentTruncatedEntry] = []

        init() {
            textContainer.lineFragmentPadding = 0
            textContainer.maximumNumberOfLines = 1
            layoutManager.usesFontLeading = true
            layoutManager.addTextContainer(textContainer)
            textStorage.addLayoutManager(layoutManager)
        }

        private func prepareScratchStack(
            text: String,
            font: NSFont,
            breakMode: NSLineBreakMode
        ) {
            if loadedText == text, loadedFont == font, loadedBreakMode == breakMode {
                return
            }
            loadedText = text
            loadedFont = font
            loadedBreakMode = breakMode
            textContainer.lineBreakMode = breakMode
            textStorage.setAttributedString(
                NSAttributedString(
                    string: text,
                    attributes: WorkbenchSelectableTextNSView.makeTextAttributes(
                        font: font,
                        alignment: .left,
                        lineBreakMode: breakMode,
                        lineHeight: nil
                    )
                )
            )
        }

        func naturalWidth(for text: String, font: NSFont) -> CGFloat {
            guard !text.isEmpty else { return 0 }
            let key = NaturalWidthKey(text: text, font: font)
            return lock.withLock {
                if let cached = naturalWidths[key] {
                    return cached
                }
                prepareScratchStack(text: text, font: font, breakMode: .byClipping)
                textContainer.size = CGSize(
                    width: CGFloat.greatestFiniteMagnitude,
                    height: CGFloat.greatestFiniteMagnitude
                )
                layoutManager.ensureLayout(for: textContainer)
                let width = layoutManager.usedRect(for: textContainer).width
                if naturalWidths.count >= Self.maxNaturalEntries {
                    naturalWidths.removeAll(keepingCapacity: true)
                }
                naturalWidths[key] = width
                return width
            }
        }

        func truncatedContainerWidth(
            for text: String,
            font: NSFont,
            breakMode: NSLineBreakMode,
            availableWidth: CGFloat,
            naturalWidth: CGFloat
        ) -> (containerWidth: CGFloat, usedWidth: CGFloat) {
            lock.withLock {
                if let cached = recentTruncated.reversed().first(where: {
                    $0.text == text && $0.font == font && $0.breakMode == breakMode
                        && (abs($0.availableWidth - availableWidth) < 0.001
                            || $0.ceiledUsedWidth.map { abs($0 - availableWidth) < 0.001 } == true)
                }) {
                    return (cached.containerWidth, cached.usedWidth)
                }
                prepareScratchStack(text: text, font: font, breakMode: breakMode)
                func usedWidth(forContainerWidth width: CGFloat) -> CGFloat {
                    textContainer.size = CGSize(
                        width: width,
                        height: CGFloat.greatestFiniteMagnitude
                    )
                    layoutManager.ensureLayout(for: textContainer)
                    return layoutManager.usedRect(for: textContainer).width
                }

                let result: (containerWidth: CGFloat, usedWidth: CGFloat) = {
                    let baseUsedWidth = usedWidth(forContainerWidth: availableWidth)
                    guard baseUsedWidth <= availableWidth, availableWidth - baseUsedWidth > 0.5 else {
                        return (availableWidth, baseUsedWidth)
                    }
                    let slack = max(24, ceil(font.pointSize * 2))
                    var low = availableWidth
                    var high = min(naturalWidth - 0.05, availableWidth + slack)
                    guard high > low else {
                        return (availableWidth, baseUsedWidth)
                    }
                    var bestContainerWidth = availableWidth
                    var bestUsedWidth = baseUsedWidth
                    let highUsedWidth = usedWidth(forContainerWidth: high)
                    if highUsedWidth <= availableWidth {
                        return highUsedWidth > bestUsedWidth
                            ? (high, highUsedWidth)
                            : (bestContainerWidth, bestUsedWidth)
                    }
                    for _ in 0..<7 {
                        let mid = (low + high) / 2
                        let candidateUsedWidth = usedWidth(forContainerWidth: mid)
                        if candidateUsedWidth <= availableWidth {
                            if candidateUsedWidth >= bestUsedWidth {
                                bestContainerWidth = mid
                                bestUsedWidth = candidateUsedWidth
                            }
                            low = mid
                        } else {
                            high = mid
                        }
                    }
                    return (bestContainerWidth, bestUsedWidth)
                }()

                let ceiledUsedWidth = ceil(result.usedWidth)
                if recentTruncated.count >= Self.maxRecentTruncatedEntries {
                    recentTruncated.removeFirst()
                }
                recentTruncated.append(RecentTruncatedEntry(
                    text: text,
                    font: font,
                    breakMode: breakMode,
                    availableWidth: availableWidth,
                    ceiledUsedWidth: (result.usedWidth <= availableWidth && ceiledUsedWidth <= availableWidth)
                        ? ceiledUsedWidth
                        : nil,
                    containerWidth: result.containerWidth,
                    usedWidth: result.usedWidth
                ))
                return result
            }
        }
    }

    nonisolated private static let singleLineMeasurementCache = SingleLineMeasurementCache()

    private let textStorage = NSTextStorage()
    private let layoutManager = NSLayoutManager()
    private let textContainer = NSTextContainer()
    private var appliedTextStorageState: AppliedTextStorageState?
    private var appliedContainerWidth: CGFloat = -1
    private var appliedContainerMaxLines: Int = -1
    private var appliedContainerBreakMode: NSLineBreakMode?
    private var appliedBoundsWidth: CGFloat = -1

    private(set) var text: String = ""
    private(set) var fullCopyText: String? = nil
    private(set) var font: NSFont = .systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeBody,
        weight: .regular
    )
    private(set) var textColor: NSColor = WorkbenchRedesignColors.NS.textPrimary
    private(set) var alignment: NSTextAlignment = .left
    private(set) var lineLimit: Int? = nil
    private(set) var lineHeight: CGFloat? = nil
    private(set) var verticalBleed: CGFloat = 0
    private(set) var truncatesTail: Bool = true
    private(set) var truncationMode: Text.TruncationMode? = nil
    private(set) var isSelectable: Bool = true
    private(set) var allowsMultiClickSelection: Bool = true
    private(set) var preferredPointerShape: PointerShape = .iBeam
    private(set) var showsUnderline: Bool = false
    private(set) var allowsMenuModalInteraction: Bool = false
    var onTap: (() -> Void)?
    var tapContainsWindowPoint: ((CGPoint) -> Bool)?
    private(set) var truncationTooltipScenarioID: String? = nil
    private(set) var isPlayerUIVisible: Bool = true
    private(set) var isTextTruncated: Bool = false
    private weak var interfaceLayers: InterfaceLayerRegistry?
    private(set) var interfaceLayerContext = InterfaceLayerContext()
    private(set) var dialogID: WorkbenchDialogAccessibilityID? = nil
    private(set) var lazyItemID: AnyHashable? = nil
    private(set) var lazyLineIndex: Int = 0
    private(set) var prefersNewlineHorizontalCopySeparator: Bool = false
    private(set) var pageChromeRole: WorkbenchPageChromeRole? = nil
    private(set) weak var pageScrollbar: WorkbenchPageScrollbar? = nil

    private(set) var isTrackingMouse = false
    private var needsTextLayout = true
    private var tooltipSession: PointerHoverSession?
    private var tooltipProbe: PointerHoverProbeView?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    var textLengthUTF16: Int {
        (text as NSString).length
    }

    var flowScope: StaticTextFlowScope? {
        guard let window else { return nil }
        let wn = window.windowNumber
        if allowsMenuModalInteraction {
            return .menuModalPopover(windowNumber: wn, layer: interfaceLayerContext.layer)
        }
        if interfaceLayerContext.layer.isDialog {
            return .dialog(
                windowNumber: wn,
                layer: interfaceLayerContext.layer,
                dialogID: dialogID
            )
        }
        return .surface(windowNumber: wn, layer: interfaceLayerContext.layer)
    }

    private var hasSyntheticEllipsisSuffix: Bool {
        guard let fullCopyText, !fullCopyText.isEmpty, fullCopyText != text else {
            return false
        }
        return text.hasSuffix("...") && textLengthUTF16 >= 3
    }

    nonisolated static func extractSelectedText(
        from text: String,
        fullCopyText: String?,
        range: NSRange
    ) -> String? {
        let nsText = text as NSString
        let safeRange = NSIntersectionRange(
            range,
            NSRange(location: 0, length: nsText.length)
        )
        guard safeRange.length > 0 else {
            return nil
        }
        if NSMaxRange(safeRange) >= nsText.length,
           let fullCopyText,
           !fullCopyText.isEmpty,
           fullCopyText != text
        {
            if safeRange.location == 0 {
                return fullCopyText
            }
            if text.hasSuffix("..."), nsText.length >= 3 {
                let stemLength = nsText.length - 3
                let stem = nsText.substring(to: stemLength)
                if fullCopyText.hasPrefix(stem) {
                    let start = min(safeRange.location, stemLength)
                    return (fullCopyText as NSString).substring(from: start)
                }
            }
            let normalizedFull = fullCopyText.replacingOccurrences(of: "\r\n", with: "\n")
            let nsFull = normalizedFull as NSString
            if nsFull.length == nsText.length, safeRange.location < nsFull.length {
                return nsFull.substring(from: safeRange.location)
            }
            if safeRange.location < nsFull.length,
               nsText.substring(to: safeRange.location) == nsFull.substring(to: safeRange.location)
            {
                return nsFull.substring(from: safeRange.location)
            }
        }
        return nsText.substring(with: safeRange)
    }

    var isFrozenOrCovered: Bool {
        if allowsMenuModalInteraction {
            return interfaceLayerContext.isCovered
        }
        return interfaceLayerContext.isFrozen || interfaceLayerContext.isCovered
    }

    var canRetainSelection: Bool {
        guard isSelectable, !text.isEmpty, !isHiddenOrHasHiddenAncestor else {
            return false
        }
        if interfaceLayerContext.layer == .workbenchPage,
           effectiveInterfaceLayers?.isOpen(.playbackPage) == true
        {
            return false
        }
        return true
    }

    var canInteract: Bool {
        guard canRetainSelection, !isFrozenOrCovered else {
            return false
        }
        if let mainWindow = window as? CueSeekerMainWindow {
            if mainWindow.isBehindDialog(self) {
                return false
            }
            if mainWindow.isFocusLocked(), !allowsMenuModalInteraction {
                return false
            }
        }
        return true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Persistent backing layer avoids AppKit layer attach/detach flashes
        // when parent containers animate opacity or transforms (e.g. dialogs).
        wantsLayer = true
        textContainer.lineFragmentPadding = 0
        layoutManager.usesFontLeading = true
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var layoutBounds: CGRect {
        let inset = min(max(0, verticalBleed), max(0, bounds.height / 2))
        return bounds.insetBy(dx: 0, dy: inset)
    }

    func configure(
        text: String,
        fullCopyText: String? = nil,
        font: NSFont,
        textColor: NSColor,
        alignment: NSTextAlignment,
        lineLimit: Int?,
        lineHeight: CGFloat? = nil,
        verticalBleed: CGFloat = 0,
        truncatesTail: Bool,
        truncationMode: Text.TruncationMode? = nil,
        isSelectable: Bool,
        allowsMultiClickSelection: Bool = true,
        preferredPointerShape: PointerShape,
        showsUnderline: Bool,
        allowsMenuModalInteraction: Bool = false,
        onTap: (() -> Void)?,
        tapContainsWindowPoint: ((CGPoint) -> Bool)? = nil,
        truncationTooltipScenarioID: String? = nil,
        isPlayerUIVisible: Bool = true,
        interfaceLayers: InterfaceLayerRegistry? = nil,
        interfaceLayerContext: InterfaceLayerContext,
        dialogID: WorkbenchDialogAccessibilityID? = nil,
        lazyItemID: AnyHashable? = nil,
        lazyLineIndex: Int = 0,
        prefersNewlineHorizontalCopySeparator: Bool = false,
        pageChromeRole: WorkbenchPageChromeRole? = nil,
        pageScrollbar: WorkbenchPageScrollbar? = nil
    ) {
        let resolvedBleed = max(0, verticalBleed)
        let textChanged = self.text != text || self.fullCopyText != fullCopyText
        let styleChanged = self.font != font
            || self.textColor != textColor
            || self.alignment != alignment
            || self.lineLimit != lineLimit
            || self.lineHeight != lineHeight
            || self.verticalBleed != resolvedBleed
            || self.truncatesTail != truncatesTail
            || self.truncationMode != truncationMode
            || self.isSelectable != isSelectable
            || self.allowsMultiClickSelection != allowsMultiClickSelection
            || self.preferredPointerShape != preferredPointerShape
            || self.showsUnderline != showsUnderline
            || self.allowsMenuModalInteraction != allowsMenuModalInteraction
        let layerChanged = self.interfaceLayerContext.layer != interfaceLayerContext.layer
            || self.interfaceLayerContext.isCovered != interfaceLayerContext.isCovered
            || self.interfaceLayerContext.isFrozen != interfaceLayerContext.isFrozen
            || self.dialogID != dialogID
        let lazyChanged = self.lazyItemID != lazyItemID
            || self.lazyLineIndex != lazyLineIndex
            || self.pageChromeRole != pageChromeRole
            || self.pageScrollbar !== pageScrollbar
        let tooltipChanged = self.truncationTooltipScenarioID != truncationTooltipScenarioID
            || self.isPlayerUIVisible != isPlayerUIVisible

        self.text = text
        self.fullCopyText = fullCopyText
        self.font = font
        self.textColor = textColor
        self.alignment = alignment
        self.lineLimit = lineLimit
        self.lineHeight = lineHeight
        self.verticalBleed = resolvedBleed
        self.truncatesTail = truncatesTail
        self.truncationMode = truncationMode
        self.isSelectable = isSelectable
        self.allowsMultiClickSelection = allowsMultiClickSelection
        self.preferredPointerShape = preferredPointerShape
        self.showsUnderline = showsUnderline
        self.allowsMenuModalInteraction = allowsMenuModalInteraction
        self.onTap = onTap
        self.tapContainsWindowPoint = tapContainsWindowPoint
        self.truncationTooltipScenarioID = truncationTooltipScenarioID
        self.isPlayerUIVisible = isPlayerUIVisible
        self.interfaceLayers = interfaceLayers
        self.interfaceLayerContext = interfaceLayerContext
        self.dialogID = dialogID
        self.lazyItemID = lazyItemID
        self.lazyLineIndex = lazyLineIndex
        self.prefersNewlineHorizontalCopySeparator = prefersNewlineHorizontalCopySeparator
        self.pageChromeRole = pageChromeRole
        self.pageScrollbar = pageScrollbar

        if textChanged {
            WorkbenchStaticTextSelectionCoordinator.shared.handleViewTextChanged(self)
        } else if !canRetainSelection {
            WorkbenchStaticTextSelectionCoordinator.shared.handleViewUnmounted(self)
        }

        if textChanged || styleChanged || layerChanged || lazyChanged {
            needsTextLayout = true
            updateTextLayout()
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }

        configureTruncationTooltip(interfaceLayers: interfaceLayers)
        if textChanged || styleChanged || layerChanged || tooltipChanged, tooltipSession != nil {
            Task { @MainActor [weak self] in
                self?.syncTruncationTooltip(allowSkipWindow: false)
            }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        super.setFrameSize(newSize)
        if oldSize != newSize {
            needsTextLayout = true
            updateTextLayout()
            tooltipProbe?.frame = layoutBounds
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    func prepareLayoutForFlow() {
        if needsTextLayout || textStorage.length != textLengthUTF16 {
            updateTextLayout()
        }
    }

    static func topDownRect(_ rawRect: CGRect, in container: NSView) -> CGRect {
        if container.isFlipped {
            return rawRect
        }
        return CGRect(
            x: rawRect.minX,
            y: container.bounds.maxY - rawRect.maxY,
            width: rawRect.width,
            height: rawRect.height
        )
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            endTruncationTooltip()
            isTrackingMouse = false
            WorkbenchStaticTextSelectionCoordinator.shared.handleViewUnmounted(self)
        } else {
            updateTextLayout()
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        endTruncationTooltip()
        isTrackingMouse = false
        WorkbenchStaticTextSelectionCoordinator.shared.handleViewUnmounted(self)
    }

    func endTruncationTooltip() {
        tooltipSession?.handleViewDisappeared()
    }

    private func configureTruncationTooltip(interfaceLayers: InterfaceLayerRegistry?) {
        guard let scenarioID = truncationTooltipScenarioID, !scenarioID.isEmpty else {
            endTruncationTooltip()
            tooltipProbe?.removeFromSuperview()
            tooltipProbe = nil
            tooltipSession = nil
            return
        }
        let session = tooltipSession ?? {
            let created = PointerHoverSession()
            created.isTooltip = true
            created.windowHitRect = { [weak self] in self?.visibleWindowClipRect() }
            created.action = { [weak self] _ in self?.syncTruncationTooltip() }
            created.onDisappear = { [weak self, targetID = created.id] in
                let surface = (self?.window as? CueSeekerWindow)?.tooltipSurface
                TooltipCenter.shared.hoverEnded(targetID: targetID, surface: surface, allowSkipWindow: false)
            }
            created.onBoundsChanged = { [weak self] in
                self?.syncTruncationTooltip(allowSkipWindow: false)
            }
            let probe = PointerHoverProbeView(frame: layoutBounds)
            probe.session = created
            created.probeView = probe
            addSubview(probe)
            tooltipProbe = probe
            tooltipSession = created
            return created
        }()
        session.registry = interfaceLayers
        session.layer = interfaceLayerContext.layer
        session.sublayer = interfaceLayerContext.sublayer
        session.setFrozen(isFrozenOrCovered)
        tooltipProbe?.frame = layoutBounds
    }

    private var hasSyntheticTruncation: Bool {
        guard let fullCopyText, !fullCopyText.isEmpty else { return false }
        return fullCopyText != text
    }

    private func syncTruncationTooltip(allowSkipWindow: Bool = true) {
        guard let session = tooltipSession else { return }
        let isEligible = (isTextTruncated || hasSyntheticTruncation) && isPlayerUIVisible && canInteract
        if isTrackingMouse && session.gate.deliveredIsHovered && isEligible { return }
        TooltipCenter.shared.syncHover(
            targetID: session.id, isHovered: session.gate.deliveredIsHovered,
            isActive: isEligible, scenarioID: truncationTooltipScenarioID,
            window: window, windowRect: visibleWindowClipRect(),
            label: fullCopyText ?? text,
            isPlayerChrome: interfaceLayerContext.layer == .playbackPage,
            allowSkipWindow: allowSkipWindow
        )
    }

    private var effectiveInterfaceLayers: InterfaceLayerRegistry? { interfaceLayers ?? (window as? CueSeekerMainWindow)?.interfaceLayers }

    private func isPointOccluded(_ windowPoint: CGPoint) -> Bool {
        effectiveInterfaceLayers?.isPointOccluded(windowPoint, on: interfaceLayerContext.layer, sublayer: interfaceLayerContext.sublayer) ?? false
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = superview.map { convert(point, from: $0) } ?? point
        guard layoutBounds.contains(localPoint) else { return nil }
        if window != nil {
            let windowPoint = superview?.convert(point, to: nil) ?? convert(localPoint, to: nil)
            if pageChromeRole == .scrollableSummary,
               let pageViewport = pageScrollbar?.pageViewportWindowRect,
               !pageViewport.contains(windowPoint)
            {
                return nil
            }
            if isPointOccluded(windowPoint) { return nil }
        }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    func cancelPendingTap() {
        isTrackingMouse = false
    }

    func pointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard canInteract,
              let clipRect = visibleWindowClipRect(),
              clipRect.contains(windowPoint)
        else {
            return .arrow
        }
        let point = convert(windowPoint, from: nil)
        guard layoutBounds.contains(point) else {
            return .arrow
        }
        if let tapContainsWindowPoint, onTap != nil, !tapContainsWindowPoint(windowPoint) {
            return .arrow
        }
        if containsText(at: point) {
            return preferredPointerShape
        }
        return .arrow
    }

    func visibleWindowClipRect() -> CGRect? {
        clippedVisibleWindowRect(for: convert(layoutBounds, to: nil).standardized)
    }

    private func clippedVisibleWindowRect(for candidateWindowRect: CGRect) -> CGRect? {
        guard let window,
              !isHiddenOrHasHiddenAncestor,
              bounds.width > 0,
              bounds.height > 0,
              !candidateWindowRect.isNull,
              !candidateWindowRect.isEmpty
        else {
            return nil
        }

        var viewportRect = window.contentView.map {
            $0.convert($0.bounds, to: nil).standardized
        } ?? candidateWindowRect
        if pageChromeRole == .scrollableSummary,
           let pageViewport = pageScrollbar?.pageViewportWindowRect
        {
            viewportRect = viewportRect.intersection(pageViewport)
        }
        var current = superview
        while !viewportRect.isNull, !viewportRect.isEmpty, let ancestor = current {
            guard !ancestor.isHidden, ancestor.alphaValue > 0 else {
                return nil
            }
            if ancestor is NSClipView || ancestor is NSScrollView {
                let ancestorRect = ancestor.convert(ancestor.bounds, to: nil).standardized
                viewportRect = viewportRect.intersection(ancestorRect)
            }
            current = ancestor.superview
        }

        var rect = candidateWindowRect.intersection(viewportRect)
        if let effectiveInterfaceLayers {
            guard let unoccluded = effectiveInterfaceLayers.unoccludedWindowRect(rect, on: interfaceLayerContext.layer, sublayer: interfaceLayerContext.sublayer) else { return nil }
            rect = unoccluded
        }
        guard !rect.isNull, !rect.isEmpty else {
            return nil
        }
        return rect
    }

    // MARK: - Mouse & Keyboard Handling

    override func mouseDown(with event: NSEvent) {
        guard canInteract, !isPointOccluded(event.locationInWindow) else {
            super.mouseDown(with: event)
            return
        }
        (window as? CueSeekerWindow)?.cancelFocusedTextInputIfOutside(at: event.locationInWindow)

        if onTap != nil {
            isTrackingMouse = true
            return
        }

        isTrackingMouse = false
        guard allowsMultiClickSelection else { return }
        let clickCount = max(1, event.clickCount)
        guard clickCount >= 2 else { return }

        prepareLayoutForFlow()
        let offset = utf16Offset(at: convert(event.locationInWindow, from: nil))
        let initialSelection: NSRange?
        if clickCount >= 3 {
            let fullRange = NSRange(location: 0, length: textStorage.length)
            initialSelection = fullRange.length > 0 ? fullRange : nil
        } else {
            let word = wordRange(at: offset)
            initialSelection = word.length > 0 ? word : nil
        }

        WorkbenchStaticTextSelectionCoordinator.shared.prepareMultiClickDrag(
            in: self,
            startWindowPoint: event.locationInWindow,
            clickCount: clickCount,
            initialAnchorRange: initialSelection
        )
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isTrackingMouse else { return }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard isTrackingMouse else {
            super.mouseUp(with: event)
            return
        }
        isTrackingMouse = false
        guard canInteract, let onTap else { return }

        let windowPoint = event.locationInWindow
        let point = convert(windowPoint, from: nil)
        let isInsideHotspot = tapContainsWindowPoint?(windowPoint)
            ?? (visibleWindowClipRect()?.contains(windowPoint) == true && layoutBounds.contains(point))
        if !isPointOccluded(windowPoint), isInsideHotspot {
            onTap()
        }
    }

    // MARK: - Drawing & TextKit Layout

    override func draw(_ dirtyRect: NSRect) {
        guard !text.isEmpty else { return }
        updateTextLayout()
        let origin = textOrigin()
        let glyphRange = layoutManager.glyphRange(for: textContainer)
        guard glyphRange.length > 0 else { return }

        if let selectedRange = WorkbenchStaticTextSelectionCoordinator.shared.selectedRange(for: self),
           selectedRange.length > 0
        {
            NSColor.selectedTextBackgroundColor.setFill()
            for rect in selectionRects(forUTF16Range: selectedRange, at: origin) {
                let clippedMinX = max(bounds.minX, rect.minX)
                let clippedMaxX = min(bounds.maxX, rect.maxX)
                if clippedMaxX > clippedMinX, rect.height > 0 {
                    CGRect(
                        x: clippedMinX,
                        y: rect.minY,
                        width: clippedMaxX - clippedMinX,
                        height: rect.height
                    ).fill()
                }
            }
        }

        if showsUnderline {
            drawUnderline(
                at: origin,
                color: textColor,
                thickness: WorkbenchControlMetrics.redesignInteractiveTextUnderlineThickness,
                offset: WorkbenchControlMetrics.redesignInteractiveTextUnderlineOffset,
                backingScaleFactor: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            )
        }

        for fragment in lineFragmentLayouts(at: origin) {
            layoutManager.drawGlyphs(
                forGlyphRange: fragment.glyphRange,
                at: CGPoint(x: origin.x, y: origin.y + fragment.deltaY)
            )
        }
    }

    private func updateTextLayout() {
        let availableWidth = max(0, bounds.width)
        if !needsTextLayout,
           appliedTextStorageState != nil,
           abs(appliedBoundsWidth - availableWidth) < 0.001
        {
            return
        }
        let effectiveAlignment: NSTextAlignment
        let paragraphLineBreak: NSLineBreakMode
        let resolvedMaxLines: Int
        let resolvedContainerBreakMode: NSLineBreakMode
        let resolvedContainerWidth: CGFloat
        var singleLineTruncated: Bool?
        if lineLimit == 1 {
            let naturalWidth = Self.measuredSingleLineNaturalWidth(for: text, font: font)
            let truncatingBreakMode = Self.singleLineLineBreakMode(
                truncationMode: truncationMode,
                truncatesTail: truncatesTail
            )
            let wantsTruncation = truncatingBreakMode != .byClipping
            let isTruncated = wantsTruncation && availableWidth > 0 && availableWidth < naturalWidth - 0.01
            singleLineTruncated = isTruncated
            effectiveAlignment = .left
            paragraphLineBreak = isTruncated ? truncatingBreakMode : .byClipping
            resolvedMaxLines = 1
            resolvedContainerBreakMode = paragraphLineBreak
            if isTruncated {
                resolvedContainerWidth = Self.measuredSingleLineTruncatedContainerWidth(
                    for: text,
                    font: font,
                    breakMode: truncatingBreakMode,
                    availableWidth: availableWidth,
                    naturalWidth: naturalWidth
                ).containerWidth
            } else {
                resolvedContainerWidth = max(availableWidth, naturalWidth + 8)
            }
        } else {
            let maxLines = lineLimit ?? 0
            effectiveAlignment = alignment
            paragraphLineBreak = .byWordWrapping
            resolvedMaxLines = maxLines
            resolvedContainerBreakMode = (maxLines > 0 && truncatesTail) ? .byTruncatingTail : .byWordWrapping
            resolvedContainerWidth = max(0, availableWidth + 1.5)
        }

        let nextStorageState = AppliedTextStorageState(
            text: text,
            font: font,
            textColor: textColor,
            alignment: effectiveAlignment,
            lineBreakMode: paragraphLineBreak,
            lineHeight: lineHeight
        )
        let storageChanged = appliedTextStorageState != nextStorageState
        let maxLinesChanged = appliedContainerMaxLines != resolvedMaxLines
        let breakModeChanged = appliedContainerBreakMode != resolvedContainerBreakMode
        let containerWidthChanged = abs(appliedContainerWidth - resolvedContainerWidth) > 0.001
        let containerChanged = containerWidthChanged || maxLinesChanged || breakModeChanged

        if containerChanged {
            if maxLinesChanged {
                textContainer.maximumNumberOfLines = resolvedMaxLines
                appliedContainerMaxLines = resolvedMaxLines
            }
            if breakModeChanged {
                textContainer.lineBreakMode = resolvedContainerBreakMode
                appliedContainerBreakMode = resolvedContainerBreakMode
            }
            if containerWidthChanged {
                textContainer.size = CGSize(
                    width: resolvedContainerWidth,
                    height: .greatestFiniteMagnitude
                )
                appliedContainerWidth = resolvedContainerWidth
            } else if !storageChanged, textStorage.length > 0 {
                layoutManager.invalidateLayout(
                    forCharacterRange: NSRange(location: 0, length: textStorage.length),
                    actualCharacterRange: nil
                )
            }
        }
        if storageChanged {
            let attributes = Self.makeTextAttributes(
                font: font,
                textColor: textColor,
                alignment: effectiveAlignment,
                lineBreakMode: paragraphLineBreak,
                lineHeight: lineHeight
            )
            textStorage.setAttributedString(
                NSAttributedString(string: text, attributes: attributes)
            )
            appliedTextStorageState = nextStorageState
        }
        if storageChanged || containerChanged {
            layoutManager.ensureLayout(for: textContainer)
            isTextTruncated = singleLineTruncated ?? (
                (lineLimit ?? 0) > 0 && truncatesTail && availableWidth > 0 && !text.isEmpty && hasTruncatedGlyphLineFragment()
            )
        } else if let singleLineTruncated {
            isTextTruncated = singleLineTruncated
        }
        appliedBoundsWidth = availableWidth
        needsTextLayout = false
    }

    private func hasTruncatedGlyphLineFragment() -> Bool {
        let validGlyphRange = layoutManager.glyphRange(for: textContainer)
        var glyphIndex = validGlyphRange.location
        while glyphIndex < NSMaxRange(validGlyphRange) {
            var lineRange = NSRange(location: 0, length: 0)
            _ = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &lineRange)
            let range = layoutManager.truncatedGlyphRange(inLineFragmentForGlyphAt: glyphIndex)
            if range.location != NSNotFound && range.length > 0 { return true }
            guard lineRange.length > 0 else { break }
            glyphIndex = NSMaxRange(lineRange)
        }
        return false
    }

    nonisolated private static func makeTextAttributes(
        font: NSFont,
        textColor: NSColor? = nil,
        alignment: NSTextAlignment,
        lineBreakMode: NSLineBreakMode,
        lineHeight: CGFloat?
    ) -> [NSAttributedString.Key: Any] {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = alignment
        paragraphStyle.lineBreakMode = lineBreakMode
        paragraphStyle.tighteningFactorForTruncation = 0
        if let lineHeight, lineHeight > 0 {
            paragraphStyle.minimumLineHeight = lineHeight
            paragraphStyle.maximumLineHeight = lineHeight
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle,
        ]
        if let textColor {
            attributes[.foregroundColor] = textColor
        }
        return attributes
    }

    nonisolated static func singleLineLineBreakMode(
        truncationMode: Text.TruncationMode?,
        truncatesTail: Bool
    ) -> NSLineBreakMode {
        switch truncationMode {
        case .middle:
            return .byTruncatingMiddle
        case .head:
            return .byTruncatingHead
        case .tail, .none:
            return truncatesTail ? .byTruncatingTail : .byClipping
        @unknown default:
            return truncatesTail ? .byTruncatingTail : .byClipping
        }
    }

    nonisolated static func measuredSingleLineNaturalWidth(
        for text: String,
        font: NSFont
    ) -> CGFloat {
        singleLineMeasurementCache.naturalWidth(for: text, font: font)
    }

    nonisolated static func measuredSingleLineTruncatedContainerWidth(
        for text: String,
        font: NSFont,
        breakMode: NSLineBreakMode,
        availableWidth: CGFloat,
        naturalWidth: CGFloat
    ) -> (containerWidth: CGFloat, usedWidth: CGFloat) {
        singleLineMeasurementCache.truncatedContainerWidth(
            for: text,
            font: font,
            breakMode: breakMode,
            availableWidth: availableWidth,
            naturalWidth: naturalWidth
        )
    }

    nonisolated static func measuredSingleLineWidth(
        for text: String,
        font: NSFont,
        truncationMode: Text.TruncationMode? = nil,
        truncatesTail: Bool = true,
        availableWidth: CGFloat? = nil
    ) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        if let availableWidth, availableWidth.isFinite, availableWidth <= 0 {
            return 0
        }
        let naturalWidth = measuredSingleLineNaturalWidth(for: text, font: font)
        guard let availableWidth, availableWidth.isFinite else {
            return ceil(naturalWidth)
        }
        if availableWidth >= naturalWidth - 0.01 {
            return min(availableWidth, ceil(naturalWidth))
        }
        let breakMode = singleLineLineBreakMode(
            truncationMode: truncationMode,
            truncatesTail: truncatesTail
        )
        guard breakMode != .byClipping else {
            return availableWidth
        }

        let resolved = measuredSingleLineTruncatedContainerWidth(
            for: text,
            font: font,
            breakMode: breakMode,
            availableWidth: availableWidth,
            naturalWidth: naturalWidth
        )
        return min(availableWidth, ceil(resolved.usedWidth))
    }

    nonisolated static func measuredMultilineHeight(
        for text: String,
        font: NSFont,
        lineHeight: CGFloat? = nil,
        lineLimit: Int? = nil,
        truncatesTail: Bool = true,
        width: CGFloat
    ) -> CGFloat {
        let resolvedLineHeight = (lineHeight ?? 0) > 0 ? lineHeight : nil
        let defaultHeight = resolvedLineHeight ?? ceil(NSLayoutManager().defaultLineHeight(for: font))
        guard !text.isEmpty, width > 0 else {
            return defaultHeight
        }
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(
            size: CGSize(width: max(0, width + 1.5), height: .greatestFiniteMagnitude)
        )
        let maxLines = max(0, lineLimit ?? 0)
        textContainer.lineFragmentPadding = 0
        textContainer.maximumNumberOfLines = maxLines
        textContainer.lineBreakMode = (maxLines > 0 && truncatesTail) ? .byTruncatingTail : .byWordWrapping
        layoutManager.usesFontLeading = true
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)

        textStorage.setAttributedString(
            NSAttributedString(
                string: text,
                attributes: makeTextAttributes(
                    font: font,
                    alignment: .left,
                    lineBreakMode: .byWordWrapping,
                    lineHeight: resolvedLineHeight
                )
            )
        )
        layoutManager.ensureLayout(for: textContainer)
        let usedHeight = ceil(layoutManager.usedRect(for: textContainer).height)
        return max(defaultHeight, usedHeight)
    }

    private func textOrigin() -> CGPoint {
        let contentBounds = layoutBounds
        let usedRect = layoutManager.usedRect(for: textContainer)
        let originY = lineLimit == 1
            ? contentBounds.minY + max(0, (contentBounds.height - usedRect.height) / 2)
            : (lineHeight != nil
                ? contentBounds.minY
                : contentBounds.minY + max(0, (contentBounds.height - usedRect.height) / 2))
        if lineLimit == 1 {
            switch alignment {
            case .center:
                return CGPoint(
                    x: (contentBounds.width - usedRect.width) / 2 - usedRect.minX,
                    y: originY
                )
            case .right:
                return CGPoint(
                    x: contentBounds.width - usedRect.maxX,
                    y: originY
                )
            default:
                return CGPoint(x: 0, y: originY)
            }
        }
        return CGPoint(x: 0, y: originY)
    }

    func utf16Offset(at point: CGPoint) -> Int {
        prepareLayoutForFlow()
        guard textStorage.length > 0 else { return 0 }
        let validGlyphRange = layoutManager.glyphRange(for: textContainer)
        guard validGlyphRange.length > 0 else { return 0 }
        let origin = textOrigin()
        let lines = lineFragmentLayouts(at: origin)
        guard let firstLine = lines.first, let lastLine = lines.last else {
            return 0
        }

        // Strict reading-flow vertical clamping: zero horizontal tolerance band outside [firstLine.minY, lastLine.maxY].
        if point.y < firstLine.usedRect.minY {
            return 0
        }
        if point.y > lastLine.usedRect.maxY {
            return textStorage.length
        }

        var targetIndex = 0
        for index in lines.indices {
            if point.y < lines[index].usedRect.minY {
                return min(max(0, lines[index].charRange.location), textStorage.length)
            }
            if point.y <= lines[index].usedRect.maxY {
                targetIndex = index
                break
            }
            targetIndex = index
        }

        let targetLine = lines[targetIndex]
        if point.x <= targetLine.usedRect.minX {
            return min(max(0, targetLine.charRange.location), textStorage.length)
        }
        if point.x >= targetLine.usedRect.maxX {
            if targetLine.truncatedGlyphRange != nil || targetIndex == lines.count - 1 {
                return textStorage.length
            }
            return lineSelectionEndOffset(for: targetLine)
        }

        let localPoint = CGPoint(
            x: point.x - origin.x,
            y: targetLine.usedRect.midY - origin.y
        )
        var fraction: CGFloat = 0
        let rawGlyphIndex = layoutManager.glyphIndex(
            for: localPoint,
            in: textContainer,
            fractionOfDistanceThroughGlyph: &fraction
        )
        let glyphIndex = min(
            max(rawGlyphIndex, targetLine.glyphRange.location),
            NSMaxRange(targetLine.glyphRange) - 1
        )
        if let truncated = targetLine.truncatedGlyphRange {
            if NSMaxRange(truncated) >= NSMaxRange(targetLine.glyphRange) {
                let lastVisibleGlyph = truncated.location
                if glyphIndex > lastVisibleGlyph
                    || (glyphIndex == lastVisibleGlyph && fraction >= 0.5)
                {
                    return textStorage.length
                }
                let ellipsisMinX: CGFloat
                if lastVisibleGlyph > targetLine.glyphRange.location {
                    let prefixRange = NSRange(
                        location: targetLine.glyphRange.location,
                        length: lastVisibleGlyph - targetLine.glyphRange.location
                    )
                    let prefixRect = layoutManager.boundingRect(
                        forGlyphRange: prefixRange,
                        in: textContainer
                    )
                    ellipsisMinX = max(targetLine.usedRect.minX, origin.x + prefixRect.maxX)
                } else {
                    ellipsisMinX = targetLine.usedRect.minX
                }
                if ellipsisMinX < targetLine.usedRect.maxX,
                   point.x >= (ellipsisMinX + targetLine.usedRect.maxX) * 0.5
                {
                    return textStorage.length
                }
            } else if NSLocationInRange(glyphIndex, truncated) {
                let truncatedCharRange = layoutManager.characterRange(
                    forGlyphRange: truncated,
                    actualGlyphRange: nil
                )
                return fraction >= 0.5
                    ? NSMaxRange(truncatedCharRange)
                    : truncatedCharRange.location
            }
        }
        let characterRange = layoutManager.characterRange(
            forGlyphRange: NSRange(location: glyphIndex, length: 1),
            actualGlyphRange: nil
        )
        let characterIndex = fraction >= 0.5
            ? NSMaxRange(characterRange)
            : characterRange.location
        if targetIndex == lines.count - 1,
           hasSyntheticEllipsisSuffix,
           characterIndex >= textStorage.length - 1
        {
            return textStorage.length
        }
        return min(max(0, characterIndex), textStorage.length)
    }

    private func lineSelectionEndOffset(for line: LineFragmentLayout) -> Int {
        let nsText = textStorage.string as NSString
        var end = min(NSMaxRange(line.charRange), nsText.length)
        while end > line.charRange.location {
            let scalar = nsText.character(at: end - 1)
            if scalar == 0x0A || scalar == 0x0D {
                end -= 1
            } else {
                break
            }
        }
        return min(max(0, end), nsText.length)
    }

    func wordRange(at utf16Offset: Int) -> NSRange {
        prepareLayoutForFlow()
        guard textStorage.length > 0 else {
            return NSRange(location: 0, length: 0)
        }
        let clampedIndex = min(max(0, utf16Offset), textStorage.length - 1)
        return textStorage.doubleClick(at: clampedIndex)
    }

    private func containsText(at point: CGPoint) -> Bool {
        updateTextLayout()
        let origin = textOrigin()
        return lineUsedRects(at: origin).contains {
            $0.insetBy(dx: -2, dy: -2).contains(point)
        }
    }

    func selectionRects(forUTF16Range range: NSRange, at origin: CGPoint? = nil) -> [CGRect] {
        prepareLayoutForFlow()
        let resolvedOrigin = origin ?? textOrigin()
        let safeRange = NSIntersectionRange(
            range,
            NSRange(location: 0, length: textStorage.length)
        )
        guard safeRange.length > 0 else { return [] }
        let validGlyphRange = layoutManager.glyphRange(for: textContainer)
        guard validGlyphRange.length > 0 else { return [] }

        var glyphRange = layoutManager.glyphRange(
            forCharacterRange: safeRange,
            actualCharacterRange: nil
        )
        glyphRange = NSIntersectionRange(glyphRange, validGlyphRange)
        if NSMaxRange(safeRange) >= textStorage.length {
            let lastGlyph = NSMaxRange(validGlyphRange) - 1
            let truncated = layoutManager.truncatedGlyphRange(inLineFragmentForGlyphAt: lastGlyph)
            if truncated.location != NSNotFound,
               NSMaxRange(truncated) >= NSMaxRange(validGlyphRange)
            {
                let startGlyph = glyphRange.length > 0
                    ? glyphRange.location
                    : lastGlyph
                glyphRange = NSRange(
                    location: min(startGlyph, lastGlyph),
                    length: NSMaxRange(validGlyphRange) - min(startGlyph, lastGlyph)
                )
            }
        }
        guard glyphRange.length > 0 else { return [] }

        var rects: [CGRect] = []
        let fontSize = font.pointSize
        for fragment in lineFragmentLayouts(at: resolvedOrigin) {
            let lineSelectionRange = NSIntersectionRange(glyphRange, fragment.glyphRange)
            guard lineSelectionRange.length > 0 else { continue }
            let baselineY = resolvedOrigin.y
                + fragment.lineFragmentRect.minY
                + fragment.originalBaselineY
                + fragment.deltaY
            let band = ReadOnlyTextSelectionMetrics.verticalBounds(
                baselineY: baselineY,
                fontSize: fontSize
            )
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: lineSelectionRange,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: textContainer
            ) { rect, _ in
                guard rect.width > 0 else { return }
                rects.append(CGRect(
                    x: resolvedOrigin.x + rect.minX,
                    y: band.minY,
                    width: rect.width,
                    height: band.height
                ))
            }
        }
        return ReadOnlyTextSelectionMetrics.resolvingAdjacentLineOverlaps(rects)
    }

    private func lineFragmentLayouts(at origin: CGPoint? = nil) -> [LineFragmentLayout] {
        prepareLayoutForFlow()
        let resolvedOrigin = origin ?? textOrigin()
        let validGlyphRange = layoutManager.glyphRange(for: textContainer)
        guard validGlyphRange.length > 0 else { return [] }
        let fixedLineHeight = (lineHeight ?? 0) > 0 ? lineHeight : nil
        let centerOffset = ReadOnlyTextSelectionMetrics.fixedLineHeightBaselineCenterOffset(
            fontSize: font.pointSize
        )
        var fragments: [LineFragmentLayout] = []
        var glyphIndex = validGlyphRange.location
        while glyphIndex < NSMaxRange(validGlyphRange) {
            var lineRange = NSRange(location: 0, length: 0)
            let lineFragmentRect = layoutManager.lineFragmentRect(
                forGlyphAt: glyphIndex,
                effectiveRange: &lineRange
            )
            let usedRect = layoutManager.lineFragmentUsedRect(
                forGlyphAt: glyphIndex,
                effectiveRange: nil
            )
            let visibleLineGlyphs = NSIntersectionRange(lineRange, validGlyphRange)
            if usedRect.width > 0, usedRect.height > 0, visibleLineGlyphs.length > 0 {
                let charRange = layoutManager.characterRange(
                    forGlyphRange: visibleLineGlyphs,
                    actualGlyphRange: nil
                )
                let truncated = layoutManager.truncatedGlyphRange(
                    inLineFragmentForGlyphAt: visibleLineGlyphs.location
                )
                let truncatedRange = (truncated.location != NSNotFound && truncated.length > 0)
                    ? truncated
                    : nil
                let originalBaselineY = layoutManager.location(
                    forGlyphAt: visibleLineGlyphs.location
                ).y
                let lowestUnderlineOffset = lineLowestUnderlineOffset(
                    charRange: charRange,
                    visibleLineGlyphs: visibleLineGlyphs,
                    truncatedGlyphRange: truncatedRange
                )
                let deltaY = fixedLineHeight.map {
                    ($0 / 2) - (originalBaselineY - centerOffset)
                } ?? 0
                fragments.append(
                    LineFragmentLayout(
                        lineFragmentRect: lineFragmentRect,
                        usedRect: usedRect.offsetBy(dx: resolvedOrigin.x, dy: resolvedOrigin.y),
                        glyphRange: visibleLineGlyphs,
                        charRange: charRange,
                        truncatedGlyphRange: truncatedRange,
                        originalBaselineY: originalBaselineY,
                        lowestUnderlineOffset: lowestUnderlineOffset,
                        deltaY: deltaY
                    )
                )
            }
            guard lineRange.length > 0 else { break }
            glyphIndex = NSMaxRange(lineRange)
        }
        return fragments
    }

    private func lineLowestUnderlineOffset(
        charRange: NSRange,
        visibleLineGlyphs: NSRange,
        truncatedGlyphRange: NSRange?
    ) -> CGFloat {
        let metricText = NSMutableAttributedString()
        if let truncated = truncatedGlyphRange {
            let prefixGlyphCount = max(0, truncated.location - visibleLineGlyphs.location)
            let suffixStartGlyph = NSMaxRange(truncated)
            let suffixGlyphCount = max(0, NSMaxRange(visibleLineGlyphs) - suffixStartGlyph)
            if prefixGlyphCount > 0 {
                let prefixChars = trimmedCharacterRange(
                    layoutManager.characterRange(
                        forGlyphRange: NSRange(location: visibleLineGlyphs.location, length: prefixGlyphCount),
                        actualGlyphRange: nil
                    )
                )
                if prefixChars.length > 0 {
                    metricText.append(textStorage.attributedSubstring(from: prefixChars))
                }
            }
            let attrIndex = min(max(0, charRange.location), max(0, textStorage.length - 1))
            let attrs = textStorage.length > 0
                ? textStorage.attributes(at: attrIndex, effectiveRange: nil)
                : [.font: font]
            metricText.append(NSAttributedString(string: "\u{2026}", attributes: attrs))
            if suffixGlyphCount > 0 {
                let suffixChars = trimmedCharacterRange(
                    layoutManager.characterRange(
                        forGlyphRange: NSRange(location: suffixStartGlyph, length: suffixGlyphCount),
                        actualGlyphRange: nil
                    )
                )
                if suffixChars.length > 0 {
                    metricText.append(textStorage.attributedSubstring(from: suffixChars))
                }
            }
        } else {
            let trimmedChars = trimmedCharacterRange(charRange)
            if trimmedChars.length > 0 {
                metricText.append(textStorage.attributedSubstring(from: trimmedChars))
            }
        }

        let fallbackUnderline = -font.underlinePosition
        guard metricText.length > 0 else {
            return fallbackUnderline
        }

        let ctLine = CTLineCreateWithAttributedString(metricText)
        var maxUnderlineOffset: CGFloat?
        for case let run as CTRun in (CTLineGetGlyphRuns(ctLine) as NSArray) {
            let dict = CTRunGetAttributes(run) as NSDictionary
            if let runFont = (dict[kCTFontAttributeName] as? NSFont)
                ?? (dict[NSAttributedString.Key.font] as? NSFont)
            {
                maxUnderlineOffset = max(
                    maxUnderlineOffset ?? -runFont.underlinePosition,
                    -runFont.underlinePosition
                )
            }
        }
        return maxUnderlineOffset ?? fallbackUnderline
    }

    private func trimmedCharacterRange(_ range: NSRange) -> NSRange {
        let nsText = textStorage.string as NSString
        let clampedStart = min(max(0, range.location), nsText.length)
        var clampedEnd = min(max(clampedStart, NSMaxRange(range)), nsText.length)
        while clampedEnd > clampedStart {
            let scalar = nsText.character(at: clampedEnd - 1)
            if scalar == 0x0A || scalar == 0x0D {
                clampedEnd -= 1
            } else {
                break
            }
        }
        return NSRange(location: clampedStart, length: clampedEnd - clampedStart)
    }

    func lineUsedRects(at origin: CGPoint? = nil) -> [CGRect] {
        lineFragmentLayouts(at: origin).map(\.usedRect)
    }

    func underlineRects(
        at origin: CGPoint? = nil,
        thickness: CGFloat = WorkbenchControlMetrics.redesignInteractiveTextUnderlineThickness,
        offset: CGFloat = WorkbenchControlMetrics.redesignInteractiveTextUnderlineOffset,
        backingScaleFactor: CGFloat
    ) -> [CGRect] {
        let resolvedOrigin = origin ?? textOrigin()
        let scale = max(1, backingScaleFactor)
        let lineThickness = max(1 / scale, thickness)

        return lineFragmentLayouts(at: resolvedOrigin).compactMap { fragment in
            let baseline = resolvedOrigin.y
                + fragment.lineFragmentRect.minY
                + fragment.originalBaselineY
                + fragment.deltaY
            let y = ((baseline + fragment.lowestUnderlineOffset + offset) * scale).rounded() / scale
            let minX = floor(fragment.usedRect.minX * scale) / scale
            let maxX = ceil(fragment.usedRect.maxX * scale) / scale
            let width = max(0, maxX - minX)
            return width > 0 ? CGRect(x: minX, y: y, width: width, height: lineThickness) : nil
        }
    }

    private func drawUnderline(
        at origin: CGPoint,
        color: NSColor,
        thickness: CGFloat,
        offset: CGFloat,
        backingScaleFactor: CGFloat
    ) {
        color.setFill()
        for rect in underlineRects(
            at: origin,
            thickness: thickness,
            offset: offset,
            backingScaleFactor: backingScaleFactor
        ) {
            rect.fill()
        }
    }
}
