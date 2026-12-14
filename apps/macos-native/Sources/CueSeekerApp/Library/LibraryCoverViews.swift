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
        view.apply(text: text, badgeHost: context.environment.workbenchCardCoverBadgeHost)
        return view
    }

    func updateNSView(_ nsView: LibraryCoverBadgeNSView, context: Context) {
        nsView.apply(text: text, badgeHost: context.environment.workbenchCardCoverBadgeHost)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LibraryCoverBadgeNSView, context _: Context) -> CGSize? {
        nsView.measuredSize(for: text, proposedWidth: proposal.width)
    }

    static func dismantleNSView(_ nsView: LibraryCoverBadgeNSView, coordinator _: ()) {
        MainActor.assumeIsolated { nsView.unbind() }
    }
}

@MainActor
final class LibraryCoverBadgeNSView: NSView {
    private static let disabledLayerActions: [String: CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
        "cornerRadius": NSNull(), "backgroundColor": NSNull(),
        "mask": NSNull(), "path": NSNull(),
    ]

    private let label: NSTextField
    private weak var badgeHost: WorkbenchCardCoverBadgeHost?
    private var occlusionMaskLayer: CAShapeLayer?
    private var appliedMaskState: (bounds: CGRect, rect: CGRect, radius: CGFloat)?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override init(frame frameRect: NSRect) {
        let label = NSTextField(labelWithString: "")
        label.font = NSFont.monospacedDigitSystemFont(
            ofSize: WorkbenchLibraryMetrics.timeBadgeSize,
            weight: .semibold
        )
        label.textColor = WorkbenchRedesignColors.NS.libraryTimeBadgeText
        label.usesSingleLineMode = true
        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityElement(false)
        self.label = label
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.cornerRadius = WorkbenchLibraryMetrics.timeBadgeRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.actions = Self.disabledLayerActions
        addSubview(label)
        syncBackgroundColor()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private func setText(_ text: String) {
        guard label.stringValue != text else { return }
        label.stringValue = text
        needsLayout = true
    }

    func measuredSize(for text: String, proposedWidth: CGFloat?) -> CGSize {
        setText(text)
        let fitting = label.fittingSize
        let naturalWidth = ceil(fitting.width) + WorkbenchLibraryMetrics.timeBadgeHorizontalPadding * 2
        let naturalHeight = ceil(fitting.height) + WorkbenchLibraryMetrics.timeBadgeVerticalPadding * 2
        let width = proposedWidth.flatMap { $0.isFinite ? min(naturalWidth, max(0, $0)) : nil } ?? naturalWidth
        return CGSize(width: width, height: naturalHeight)
    }

    func apply(text: String, badgeHost nextHost: WorkbenchCardCoverBadgeHost?) {
        setText(text)
        if badgeHost !== nextHost {
            if badgeHost?.badgeView === self { badgeHost?.badgeView = nil }
            badgeHost = nextHost
        }
        nextHost?.badgeView = self
        syncOcclusionWithProbeIfNeeded()
    }

    func unbind() {
        if badgeHost?.badgeView === self { badgeHost?.badgeView = nil }
        badgeHost = nil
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

    override func layout() {
        super.layout()
        let padX = WorkbenchLibraryMetrics.timeBadgeHorizontalPadding
        let labelHeight = min(bounds.height, ceil(label.fittingSize.height))
        label.frame = CGRect(
            x: padX,
            y: (bounds.height - labelHeight) * 0.5,
            width: max(0, bounds.width - padX * 2),
            height: labelHeight
        )
        syncOcclusionWithProbeIfNeeded()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncBackgroundColor()
        syncOcclusionWithProbeIfNeeded()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        syncBackgroundColor()
    }

    private func syncBackgroundColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = WorkbenchRedesignColors.NS.libraryTimeBadgeBg.cgColor
        }
    }

    private func syncOcclusionWithProbeIfNeeded() {
        guard let probe = badgeHost?.probeView else {
            applyMoreButtonOcclusion(rectInBadgeView: nil, cornerRadius: 0)
            return
        }
        if appliedMaskState != nil || layer?.mask != nil || probe.showsMoreButtonForBadgeMask {
            probe.syncCoverBadgeMask()
        }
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
