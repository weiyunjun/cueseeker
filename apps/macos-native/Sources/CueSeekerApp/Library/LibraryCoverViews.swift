import AppKit
import CoreGraphics
import CueSeekerCore
import QuartzCore
import SwiftUI

struct LibraryCoverBadge: View {
    let text: String

    var body: some View {
        LibraryCoverBadgeRepresentable(text: text)
            .padding(.horizontal, WorkbenchLibraryMetrics.timeBadgeInset)
            .padding(.bottom, WorkbenchLibraryMetrics.timeBadgeInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .allowsHitTesting(false)
    }
}

private struct LibraryCoverBadgeRepresentable: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> LibraryCoverBadgeNSView {
        let view = LibraryCoverBadgeNSView()
        view.apply(text: text, revealBox: context.environment.workbenchAccessibilityRevealContainer)
        return view
    }

    func updateNSView(_ nsView: LibraryCoverBadgeNSView, context: Context) {
        nsView.apply(text: text, revealBox: context.environment.workbenchAccessibilityRevealContainer)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: LibraryCoverBadgeNSView, context _: Context) -> CGSize? {
        LibraryCoverBadgeNSView.measuredSize(for: text, proposedWidth: proposal.width)
    }

    static func dismantleNSView(_ nsView: LibraryCoverBadgeNSView, coordinator _: ()) {
        MainActor.assumeIsolated { nsView.unbindRevealBox() }
    }
}

@MainActor
final class LibraryCoverBadgeNSView: NSView {
    private static let disabledLayerActions: [String: CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
        "cornerRadius": NSNull(), "backgroundColor": NSNull(), "contents": NSNull(),
        "contentsScale": NSNull(), "mask": NSNull(), "path": NSNull(),
        "hidden": NSNull(), "opacity": NSNull(),
    ]
    private static let badgeFont = NSFont.monospacedDigitSystemFont(
        ofSize: WorkbenchLibraryMetrics.timeBadgeSize,
        weight: .semibold
    )
    private static let truncatingParagraphStyle: NSParagraphStyle = {
        let s = NSMutableParagraphStyle()
        s.lineBreakMode = .byTruncatingTail
        s.tighteningFactorForTruncation = 0
        return (s.copy() as? NSParagraphStyle) ?? s
    }()
    private static let clippingParagraphStyle: NSParagraphStyle = {
        let s = NSMutableParagraphStyle()
        s.lineBreakMode = .byClipping
        return (s.copy() as? NSParagraphStyle) ?? s
    }()

    private var text = ""
    private var naturalTextSize: CGSize = .zero
    private weak var revealBox: AccessibilityRevealContainerBox?
    private var occlusionMaskLayer: CAShapeLayer?
    private var appliedMaskState: (bounds: CGRect, rect: CGRect, radius: CGFloat)?

    var hasActiveOcclusionMask: Bool { appliedMaskState != nil || layer?.mask != nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerRadius = WorkbenchLibraryMetrics.timeBadgeRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.actions = Self.disabledLayerActions
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    static func measuredSize(for text: String, proposedWidth: CGFloat?) -> CGSize {
        let raw = (text as NSString).size(withAttributes: [.font: badgeFont])
        let naturalWidth = ceil(raw.width) + WorkbenchLibraryMetrics.timeBadgeHorizontalPadding * 2
        let naturalHeight = ceil(raw.height) + WorkbenchLibraryMetrics.timeBadgeVerticalPadding * 2
        let width = proposedWidth.flatMap { $0.isFinite ? min(naturalWidth, max(0, $0)) : nil } ?? naturalWidth
        return CGSize(width: width, height: naturalHeight)
    }

    func apply(text: String, revealBox nextBox: AccessibilityRevealContainerBox?) {
        if self.text != text {
            self.text = text
            let raw = (text as NSString).size(withAttributes: [.font: Self.badgeFont])
            naturalTextSize = CGSize(width: ceil(raw.width), height: ceil(raw.height))
            needsDisplay = true
        }
        if revealBox !== nextBox {
            if let oldBox = revealBox, oldBox.coverBadgeView === self { oldBox.coverBadgeView = nil }
            revealBox = nextBox
        }
        nextBox?.coverBadgeView = self
        syncOcclusionWithProbeIfNeeded()
    }

    func unbindRevealBox() {
        if let box = revealBox, box.coverBadgeView === self { box.coverBadgeView = nil }
        revealBox = nil
        applyMoreButtonOcclusion(rectInBadgeView: nil, cornerRadius: 0)
    }

    func applyMoreButtonOcclusion(rectInBadgeView: CGRect?, cornerRadius: CGFloat) {
        guard let rootLayer = layer else { return }
        let layerBounds = rootLayer.bounds
        guard let rectInBadgeView,
              layerBounds.width > 0, layerBounds.height > 0,
              layerBounds.intersects(rectInBadgeView)
        else {
            guard appliedMaskState != nil || rootLayer.mask != nil else { return }
            appliedMaskState = nil
            CATransaction.begin(); CATransaction.setDisableActions(true)
            rootLayer.mask = nil
            CATransaction.commit()
            return
        }
        let rectInLayer = rootLayer.contentsAreFlipped()
            ? rectInBadgeView
            : CGRect(x: rectInBadgeView.minX, y: layerBounds.height - rectInBadgeView.maxY, width: rectInBadgeView.width, height: rectInBadgeView.height)
        if let prev = appliedMaskState, prev.bounds == layerBounds, prev.rect == rectInLayer, prev.radius == cornerRadius, rootLayer.mask != nil {
            return
        }
        appliedMaskState = (layerBounds, rectInLayer, cornerRadius)
        let maskLayer = occlusionMaskLayer ?? {
            let s = CAShapeLayer()
            s.fillRule = .evenOdd; s.fillColor = NSColor.black.cgColor; s.actions = Self.disabledLayerActions
            occlusionMaskLayer = s
            return s
        }()
        let path = CGMutablePath()
        path.addRect(layerBounds.insetBy(dx: -1, dy: -1))
        path.addPath(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rectInLayer).cgPath)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        maskLayer.frame = layerBounds
        maskLayer.path = path
        if rootLayer.mask !== maskLayer { rootLayer.mask = maskLayer }
        CATransaction.commit()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        WorkbenchRedesignColors.NS.libraryTimeBadgeBg.setFill()
        bounds.fill(using: .copy)
        let padX = WorkbenchLibraryMetrics.timeBadgeHorizontalPadding
        let availableTextWidth = max(0, bounds.width - padX * 2)
        guard availableTextWidth > 0, !text.isEmpty else { return }
        let style = bounds.width + 0.5 < (naturalTextSize.width + padX * 2)
            ? Self.truncatingParagraphStyle
            : Self.clippingParagraphStyle
        let drawHeight = min(bounds.height, naturalTextSize.height)
        NSAttributedString(
            string: text,
            attributes: [
                .font: Self.badgeFont,
                .foregroundColor: WorkbenchRedesignColors.NS.libraryTimeBadgeText,
                .paragraphStyle: style,
            ]
        ).draw(
            with: CGRect(x: padX, y: (bounds.height - drawHeight) * 0.5, width: availableTextWidth, height: drawHeight),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); syncOcclusionWithProbeIfNeeded() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func setFrameOrigin(_ newOrigin: NSPoint) { let changed = frame.origin != newOrigin; super.setFrameOrigin(newOrigin); if changed { syncOcclusionWithProbeIfNeeded() } }
    override func layout() { super.layout(); syncOcclusionWithProbeIfNeeded() }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize; super.setFrameSize(newSize)
        if changed { needsDisplay = true; syncOcclusionWithProbeIfNeeded() }
    }

    private func syncOcclusionWithProbeIfNeeded() {
        guard let probe = revealBox?.view as? WorkbenchCardInteractionProbeView else {
            if hasActiveOcclusionMask { applyMoreButtonOcclusion(rectInBadgeView: nil, cornerRadius: 0) }
            return
        }
        if hasActiveOcclusionMask || probe.showsMoreButtonForBadgeMask { probe.syncCoverBadgeMask() }
    }
}

struct LibraryCoverWithProgress: View {
    let coverPath: String?
    let coverRevision: String?
    let positionMilliseconds: Int
    let duration: Double?

    private var presentation: LibraryCoverProgressPresentation {
        LibraryCoverProgressPresentation(positionMilliseconds: positionMilliseconds, duration: duration)
    }

    var body: some View {
        LibraryCoverFrame(clipsToCornerRadius: false) {
            LibraryCachedCoverImage(
                coverPath: coverPath,
                coverRevision: coverRevision,
                placeholderIcon: .video,
                progressFraction: presentation.progressFraction
            ) {
                LibraryCoverBadge(text: presentation.timeBadgeText)
            }
            .allowsHitTesting(false)
        }
    }
}

struct LibraryCoverProgressPresentation: Equatable {
    let positionMilliseconds: Int
    let duration: Double?

    var progressFraction: Double? {
        guard let duration, duration.isFinite, duration > 0 else {
            return nil
        }

        let durationMilliseconds = duration * 1_000
        guard durationMilliseconds > 0 else {
            return nil
        }

        let progress = min(1, max(0, Double(max(0, positionMilliseconds)) / durationMilliseconds))
        return progress > 0 ? progress : nil
    }

    var timeBadgeText: String {
        formattedTimeText(separator: "/")
    }

    func coverSummaryProgress(episodeNumber: Int) -> CoverSummaryProgress {
        let episodeLabel = String(format: "EP%02d", episodeNumber)
        return CoverSummaryProgress(
            labelText: "\(episodeLabel)  \(formattedTimeText(separator: " / "))",
            fraction: progressFraction ?? 0
        )
    }

    private func formattedTimeText(separator: String) -> String {
        let currentSeconds = max(0, positionMilliseconds) / 1_000
        guard let duration, duration.isFinite, duration > 0 else {
            return MediaDetailFormatter.formattedPlaybackTime(
                seconds: currentSeconds,
                videoDurationSeconds: currentSeconds
            )
        }
        let durationSeconds = MediaDetailFormatter.playbackDisplayedSeconds(for: duration)
        let current = MediaDetailFormatter.formattedPlaybackTime(
            seconds: currentSeconds,
            videoDurationSeconds: durationSeconds
        )
        let total = MediaDetailFormatter.formattedPlaybackTime(
            seconds: durationSeconds,
            videoDurationSeconds: durationSeconds
        )
        return "\(current)\(separator)\(total)"
    }
}

struct LibraryCoverWithBadge: View {
    let coverPath: String?
    let coverRevision: String?
    let badgeText: String

    var body: some View {
        LibraryCoverFrame(clipsToCornerRadius: false) {
            LibraryCachedCoverImage(coverPath: coverPath, coverRevision: coverRevision, placeholderIcon: .folder) {
                LibraryCoverBadge(text: badgeText)
            }
            .allowsHitTesting(false)
        }
    }
}

struct LibraryCachedCoverImage<Overlay: View>: View {
    @Environment(\.isLibraryCoverDecodeActive) private var isCoverDecodeActive
    @Environment(\.hidesCoverPlaceholderIcon) private var hidesCoverPlaceholderIcon
    let coverPath: String?
    let coverRevision: String?
    var imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    var placeholderIcon: AppCoverPlaceholderIcon = .video
    var progressFraction: Double? = nil
    private let overlay: Overlay

    @State private var loadedImage: LoadedImage?
    @State private var activeRequestID: UUID?
    @State private var loadFailed = false

    private struct LoadedImage {
        let key: LibraryCoverImageKey
        let image: CGImage
    }

    private struct LoadTaskTrigger: Equatable {
        let key: LibraryCoverImageKey?
        let isActive: Bool
    }

    init(
        coverPath: String?,
        coverRevision: String?,
        imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top,
        placeholderIcon: AppCoverPlaceholderIcon = .video,
        progressFraction: Double? = nil
    ) where Overlay == EmptyView {
        self.coverPath = coverPath
        self.coverRevision = coverRevision
        self.imageVerticalAlignment = imageVerticalAlignment
        self.placeholderIcon = placeholderIcon
        self.progressFraction = progressFraction
        self.overlay = EmptyView()
    }

    init(
        coverPath: String?,
        coverRevision: String?,
        imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top,
        placeholderIcon: AppCoverPlaceholderIcon = .video,
        progressFraction: Double? = nil,
        @ViewBuilder overlay: () -> Overlay
    ) {
        self.coverPath = coverPath
        self.coverRevision = coverRevision
        self.imageVerticalAlignment = imageVerticalAlignment
        self.placeholderIcon = placeholderIcon
        self.progressFraction = progressFraction
        self.overlay = overlay()
    }

    private var key: LibraryCoverImageKey? {
        LibraryCoverImageKey.current(path: coverPath, revision: coverRevision)
    }

    private var currentImage: CGImage? {
        if let key, let loadedImage, loadedImage.key == key {
            return loadedImage.image
        }
        if let key, let cached = LibraryCoverImagePipeline.shared.cachedImage(for: key) {
            return cached
        }
        return nil
    }

    private var isDecodeFailed: Bool {
        if loadFailed {
            return true
        }
        guard let key else {
            return false
        }
        return LibraryCoverImagePipeline.shared.hasFailedDecode(for: key)
    }

    var body: some View {
        let resolvedKey = key
        let resolvedImage = currentImage
        let isLoading = resolvedImage == nil && resolvedKey != nil && !isDecodeFailed
        ZStack(alignment: .bottomLeading) {
            LibraryCoverFillImage(
                image: resolvedImage,
                verticalAlignment: imageVerticalAlignment,
                progressFraction: isLoading ? nil : progressFraction,
                showsPlaceholderBackground: !isLoading
            )
            if resolvedImage == nil && !isLoading && !hidesCoverPlaceholderIcon {
                AppCoverPlaceholderIconView(icon: placeholderIcon)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            overlay
                .opacity(isLoading ? 0 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if isLoading {
                Color.clear
                    .task(id: LoadTaskTrigger(key: resolvedKey, isActive: isCoverDecodeActive)) {
                        await loadImage(for: resolvedKey, isDecodeActive: isCoverDecodeActive)
                    }
            }
        }
        .onChange(of: resolvedKey) { nextKey in
            if nextKey == nil || loadedImage?.key != nextKey {
                activeRequestID = nil
                if loadedImage?.key != nextKey { loadedImage = nil }
                if loadFailed { loadFailed = false }
            }
        }
        .onDisappear {
            activeRequestID = nil
        }
    }

    @MainActor
    private func loadImage(
        for key: LibraryCoverImageKey?,
        isDecodeActive: Bool
    ) async {
        guard let key else {
            activeRequestID = nil
            if loadedImage != nil {
                loadedImage = nil
            }
            if loadFailed {
                loadFailed = false
            }
            return
        }

        if LibraryCoverImagePipeline.shared.cachedImage(for: key) != nil {
            #if DEBUG
            DebugGridScrollDiagnostics.recordCoverCacheHit()
            #endif
            if activeRequestID != nil {
                activeRequestID = nil
            }
            if loadFailed {
                loadFailed = false
            }
            return
        }

        guard isDecodeActive else {
            activeRequestID = nil
            return
        }

        let requestID = UUID()
        activeRequestID = requestID

        if loadedImage?.key != key {
            loadFailed = false
        }

        #if DEBUG
        DebugGridScrollDiagnostics.recordCoverDecodeStart()
        #endif
        do {
            let image = try await LibraryCoverImagePipeline.shared.image(for: key)
            try Task.checkCancellation()

            guard activeRequestID == requestID else {
                return
            }

            if let image {
                loadedImage = LoadedImage(key: key, image: image)
                loadFailed = false
            } else {
                loadedImage = nil
                loadFailed = true
            }
        } catch is CancellationError {
            return
        } catch {
            guard activeRequestID == requestID else {
                return
            }
            loadedImage = nil
            loadFailed = true
        }
    }
}

enum LibraryWatchStatus: Equatable {
    case unwatched
    case watching
    case finished

    init(positionMilliseconds: Int, duration: Double?) {
        self.init(
            LibraryWatchState(
                positionMilliseconds: positionMilliseconds,
                duration: duration
            )
        )
    }

    init(_ state: LibraryWatchState) {
        switch state {
        case .unwatched:
            self = .unwatched
        case .watching:
            self = .watching
        case .finished:
            self = .finished
        }
    }

    var title: String {
        switch self {
        case .unwatched:
            return L("facet.watch_status.unwatched")
        case .watching:
            return L("facet.watch_status.watching")
        case .finished:
            return L("facet.watch_status.finished")
        }
    }

    var foregroundColor: Color {
        switch self {
        case .unwatched:
            return WorkbenchRedesignColors.watchStatusUnwatchedText
        case .watching:
            return WorkbenchRedesignColors.watchStatusWatchingText
        case .finished:
            return WorkbenchRedesignColors.watchStatusFinishedText
        }
    }

    var fillColor: Color {
        switch self {
        case .unwatched:
            return WorkbenchRedesignColors.watchStatusUnwatchedBg
        case .watching:
            return WorkbenchRedesignColors.watchStatusWatchingBg
        case .finished:
            return WorkbenchRedesignColors.watchStatusFinishedBg
        }
    }

    var borderColor: Color {
        switch self {
        case .unwatched:
            return WorkbenchRedesignColors.watchStatusUnwatchedBorder
        case .watching:
            return WorkbenchRedesignColors.watchStatusWatchingBorder
        case .finished:
            return WorkbenchRedesignColors.watchStatusFinishedBorder
        }
    }
}

struct WatchStatusBadge: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let status: LibraryWatchStatus

    var body: some View {
        WorkbenchBadge(
            title: status.title,
            foregroundColor: status.foregroundColor,
            fillColor: status.fillColor,
            borderColor: status.borderColor
        )
    }
}
