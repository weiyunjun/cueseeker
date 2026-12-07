import CoreGraphics
import CueSeekerCore
import SwiftUI

struct LibraryCoverBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: WorkbenchLibraryMetrics.timeBadgeSize, weight: .semibold))
            .foregroundStyle(WorkbenchRedesignColors.libraryTimeBadgeText)
            .monospacedDigit()
            .padding(.horizontal, WorkbenchLibraryMetrics.timeBadgeHorizontalPadding)
            .padding(.vertical, WorkbenchLibraryMetrics.timeBadgeVerticalPadding)
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchLibraryMetrics.timeBadgeRadius,
                    style: .continuous
                )
                .fill(WorkbenchRedesignColors.libraryTimeBadgeBg)
            )
            .padding(.leading, WorkbenchLibraryMetrics.timeBadgeInset)
            .padding(.bottom, WorkbenchLibraryMetrics.timeBadgeInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .allowsHitTesting(false)
    }
}

struct LibraryCoverMoreButton: View {
    @Environment(\.interfaceLayerContext) private var layerContext
    let isVisible: Bool
    let isOpen: Bool
    var accessibilityNodeID: String? = nil
    let anchor: MenuAnchorHandle
    var onHoverChange: (Bool) -> Void = { _ in }
    var onPressChange: (Bool) -> Void = { _ in }
    var onAccessibilityActivate: (() -> Void)? = nil
    let action: () -> Void

    @State private var isButtonHovered = false

    var body: some View {
        WorkbenchIconButton(
            icon: .dotsThree,
            iconWeight: .fill,
            isOpen: isOpen,
            surface: .coverOverlay,
            isFrozen: layerContext.isFrozen && !isOpen,
            isRevealed: isVisible,
            accessibilityNodeID: accessibilityNodeID,
            onHoverChange: { hovered in
                isButtonHovered = hovered
                onHoverChange(hovered && isVisible)
            },
            onPressChange: onPressChange,
            onAccessibilityActivate: onAccessibilityActivate,
            action: action
        )
        .background(MenuAnchorProbe(handle: anchor))
        .padding(.trailing, WorkbenchLibraryMetrics.timeBadgeInset)
        .padding(.bottom, WorkbenchLibraryMetrics.timeBadgeInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .onChange(of: isVisible) { visible in
            onHoverChange(isButtonHovered && visible)
        }
        .onDisappear { isButtonHovered = false }
    }
}

private struct LazyLibraryCoverMoreOverlayModifier: ViewModifier {
    let isVisible: Bool
    let isOpen: Bool
    let isCardSelected: Bool
    let accessibilityNodeID: String?
    let anchor: MenuAnchorHandle?
    let onHoverChange: (Bool) -> Void
    let onAccessibilityActivate: (() -> Void)?
    let action: (() -> Void)?

    @State private var isPressActive = false

    func body(content: Content) -> some View {
        let shouldMount = anchor != nil && action != nil && (isVisible || isOpen || isCardSelected || isPressActive)
        content.overlay(alignment: .bottomTrailing) {
            if shouldMount, let anchor, let action {
                LibraryCoverMoreButton(
                    isVisible: isVisible,
                    isOpen: isOpen,
                    accessibilityNodeID: accessibilityNodeID,
                    anchor: anchor,
                    onHoverChange: onHoverChange,
                    onPressChange: { isPressActive = $0 },
                    onAccessibilityActivate: onAccessibilityActivate,
                    action: action
                )
            }
        }
    }
}

extension View {
    func libraryCoverMoreOverlay(
        isVisible: Bool,
        isOpen: Bool,
        isCardSelected: Bool = false,
        accessibilityNodeID: String? = nil,
        anchor: MenuAnchorHandle?,
        onHoverChange: @escaping (Bool) -> Void = { _ in },
        onAccessibilityActivate: (() -> Void)? = nil,
        action: (() -> Void)?
    ) -> some View {
        modifier(LazyLibraryCoverMoreOverlayModifier(
            isVisible: isVisible,
            isOpen: isOpen,
            isCardSelected: isCardSelected,
            accessibilityNodeID: accessibilityNodeID,
            anchor: anchor,
            onHoverChange: onHoverChange,
            onAccessibilityActivate: onAccessibilityActivate,
            action: action
        ))
    }
}

struct LibraryCoverWithProgress: View {
    let coverPath: String?
    let coverRevision: String?
    let positionMilliseconds: Int
    let duration: Double?
    var showsMoreButton: Bool = false
    var isMoreMenuOpen: Bool = false
    var isCardSelected: Bool = false
    var moreButtonNodeID: String? = nil
    var moreMenuAnchor: MenuAnchorHandle? = nil
    var onMoreHoverChange: (Bool) -> Void = { _ in }
    var onToggleMoreMenu: (() -> Void)? = nil
    var onAccessibilityActivateMoreMenu: (() -> Void)? = nil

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
        .libraryCoverMoreOverlay(
            isVisible: showsMoreButton, isOpen: isMoreMenuOpen, isCardSelected: isCardSelected, accessibilityNodeID: moreButtonNodeID,
            anchor: moreMenuAnchor, onHoverChange: onMoreHoverChange,
            onAccessibilityActivate: onAccessibilityActivateMoreMenu, action: onToggleMoreMenu
        )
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
        guard let duration, duration.isFinite, duration > 0 else {
            return Self.formatTime(milliseconds: positionMilliseconds)
        }

        let current = Self.formatTime(milliseconds: positionMilliseconds)
        return "\(current)/\(Self.formatTime(seconds: duration))"
    }

    func coverSummaryProgress(episodeNumber: Int) -> CoverSummaryProgress {
        let episodeLabel = String(format: "EP%02d", episodeNumber)
        let current = Self.formatTime(milliseconds: positionMilliseconds)
        let timeText: String
        let fraction: Double
        if let duration, duration.isFinite, duration > 0 {
            timeText = "\(current) / \(Self.formatTime(seconds: duration))"
            let durationMilliseconds = duration * 1_000
            fraction = durationMilliseconds > 0
                ? min(1, max(0, Double(max(0, positionMilliseconds)) / durationMilliseconds))
                : 0
        } else {
            timeText = current
            fraction = 0
        }
        return CoverSummaryProgress(
            labelText: "\(episodeLabel)  \(timeText)",
            fraction: fraction
        )
    }

    private static func formatTime(milliseconds: Int) -> String {
        formatTime(seconds: Double(max(0, milliseconds)) / 1_000)
    }

    private static func formatTime(seconds: Double) -> String {
        MediaDetailFormatter.formattedDuration(seconds: seconds, roundingRule: .down)
    }
}

struct LibraryCoverWithBadge: View {
    let coverPath: String?
    let coverRevision: String?
    let badgeText: String
    var showsMoreButton: Bool = false
    var isMoreMenuOpen: Bool = false
    var isCardSelected: Bool = false
    var moreButtonNodeID: String? = nil
    var moreMenuAnchor: MenuAnchorHandle? = nil
    var onMoreHoverChange: (Bool) -> Void = { _ in }
    var onToggleMoreMenu: (() -> Void)? = nil
    var onAccessibilityActivateMoreMenu: (() -> Void)? = nil

    var body: some View {
        LibraryCoverFrame(clipsToCornerRadius: false) {
            LibraryCachedCoverImage(coverPath: coverPath, coverRevision: coverRevision, placeholderIcon: .folder) {
                LibraryCoverBadge(text: badgeText)
            }
            .allowsHitTesting(false)
        }
        .libraryCoverMoreOverlay(
            isVisible: showsMoreButton, isOpen: isMoreMenuOpen, isCardSelected: isCardSelected, accessibilityNodeID: moreButtonNodeID,
            anchor: moreMenuAnchor, onHoverChange: onMoreHoverChange,
            onAccessibilityActivate: onAccessibilityActivateMoreMenu, action: onToggleMoreMenu
        )
    }
}

private struct LibraryCoverDecodeBatchKey: EnvironmentKey {
    static let defaultValue: LibraryCoverDecodeBatch? = nil
}

private struct LibraryCoverSurfaceIDKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

private struct LibraryCoverDecodeGridEpochKey: EnvironmentKey {
    static let defaultValue: LibraryCoverDecodeEpochBox? = nil
}

private struct LibraryCoverDecodePlacementKey: EnvironmentKey {
    static let defaultValue: LibraryCoverDecodePriority.Placement = .gridItem
}

private struct LibraryCoverDecodeOrderKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

extension EnvironmentValues {
    var libraryCoverDecodeBatch: LibraryCoverDecodeBatch? {
        get { self[LibraryCoverDecodeBatchKey.self] }
        set { self[LibraryCoverDecodeBatchKey.self] = newValue }
    }

    var libraryCoverSurfaceID: String? {
        get { self[LibraryCoverSurfaceIDKey.self] }
        set { self[LibraryCoverSurfaceIDKey.self] = newValue }
    }

    var libraryCoverDecodeGridEpoch: LibraryCoverDecodeEpochBox? {
        get { self[LibraryCoverDecodeGridEpochKey.self] }
        set { self[LibraryCoverDecodeGridEpochKey.self] = newValue }
    }

    var libraryCoverDecodePlacement: LibraryCoverDecodePriority.Placement {
        get { self[LibraryCoverDecodePlacementKey.self] }
        set { self[LibraryCoverDecodePlacementKey.self] = newValue }
    }

    var libraryCoverDecodeOrder: Int {
        get { self[LibraryCoverDecodeOrderKey.self] }
        set { self[LibraryCoverDecodeOrderKey.self] = newValue }
    }
}

struct LibraryCachedCoverImage<Overlay: View>: View {
    @Environment(\.isLibraryCoverDecodeActive) private var isCoverDecodeActive
    @Environment(\.libraryCoverDecodeBatch) private var decodeBatch
    @Environment(\.libraryCoverSurfaceID) private var coverSurfaceID
    @Environment(\.libraryCoverDecodeGridEpoch) private var gridEpochBox
    @Environment(\.libraryCoverDecodePlacement) private var decodePlacement
    @Environment(\.libraryCoverDecodeOrder) private var decodeOrder
    let coverPath: String?
    let coverRevision: String?
    var imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    var placeholderIcon: AppCoverPlaceholderIcon = .video
    var progressFraction: Double? = nil
    private let overlay: Overlay

    @State private var loadedImage: LoadedImage?
    @State private var activeRequestID: UUID?
    @State private var loadFailed = false
    @State private var telemetrySlotID = UUID()
    @State private var pendingTelemetryBatchID: UUID?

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

    private var matchingDecodeBatch: LibraryCoverDecodeBatch? {
        guard let decodeBatch,
              let coverSurfaceID,
              decodeBatch.surfaceID == coverSurfaceID
        else {
            return nil
        }
        return decodeBatch
    }

    var body: some View {
        let resolvedImage = currentImage
        let decodeFailed = resolvedImage == nil && isDecodeFailed
        let _ = {
            guard isCoverDecodeActive,
                  key != nil,
                  let batchID = matchingDecodeBatch?.batchID,
                  resolvedImage != nil || !decodeFailed
            else {
                return
            }
            DebugInteractionLatencyProbe.recordNavigationCoverSlotPresented(
                batchID: batchID,
                surfaceID: coverSurfaceID,
                slotID: telemetrySlotID,
                isSyncHit: resolvedImage != nil
            )
        }()

        ZStack(alignment: .bottomLeading) {
            if let resolvedImage {
                LibraryCoverFillImage(
                    image: resolvedImage,
                    verticalAlignment: imageVerticalAlignment,
                    progressFraction: progressFraction
                )
                overlay
            } else if key != nil && !decodeFailed {
                Color.clear
            } else {
                defaultCover
                overlay
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: LoadTaskTrigger(key: key, isActive: isCoverDecodeActive)) {
            await loadImage(for: key, isDecodeActive: isCoverDecodeActive)
        }
        .onDisappear {
            activeRequestID = nil
            resolvePendingTelemetry(
                batchID: pendingTelemetryBatchID ?? matchingDecodeBatch?.batchID,
                result: .cancelled
            )
            pendingTelemetryBatchID = nil
        }
    }

    private var defaultCover: some View {
        LibraryDefaultCoverPlaceholderView(icon: placeholderIcon, progressFraction: progressFraction)
    }

    @MainActor
    private func resolvePendingTelemetry(
        batchID: UUID?,
        result: DebugInteractionLatencyProbe.NavigationCoverSlotOutcome
    ) {
        guard let targetBatchID = batchID ?? pendingTelemetryBatchID else {
            return
        }
        DebugInteractionLatencyProbe.recordNavigationCoverSlotResolved(
            batchID: targetBatchID,
            slotID: telemetrySlotID,
            result: result
        )
        if pendingTelemetryBatchID == targetBatchID {
            pendingTelemetryBatchID = nil
        }
    }

    @MainActor
    private func loadImage(
        for key: LibraryCoverImageKey?,
        isDecodeActive: Bool
    ) async {
        let activeBatch = matchingDecodeBatch
        let activeBatchID = activeBatch?.batchID

        guard let key else {
            activeRequestID = nil
            resolvePendingTelemetry(batchID: pendingTelemetryBatchID, result: .cancelled)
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
            resolvePendingTelemetry(batchID: activeBatchID, result: .decoded)
            if activeRequestID != nil {
                activeRequestID = nil
            }
            if loadFailed {
                loadFailed = false
            }
            return
        }

        if LibraryCoverImagePipeline.shared.hasFailedDecode(for: key) {
            resolvePendingTelemetry(batchID: activeBatchID, result: .failed)
            if activeRequestID != nil {
                activeRequestID = nil
            }
            if !loadFailed {
                loadFailed = true
            }
            return
        }

        guard isDecodeActive else {
            activeRequestID = nil
            resolvePendingTelemetry(batchID: activeBatchID, result: .cancelled)
            return
        }

        let requestID = UUID()
        activeRequestID = requestID
        pendingTelemetryBatchID = activeBatchID

        if loadedImage?.key != key {
            loadFailed = false
        }

        let priority: LibraryCoverDecodePriority
        if let activeBatch {
            let effectiveEpoch = max(activeBatch.epoch, gridEpochBox?.epoch ?? 0)
            priority = LibraryCoverDecodePriority(
                epoch: effectiveEpoch,
                placement: decodePlacement,
                order: decodeOrder
            )
        } else if coverSurfaceID == nil {
            priority = LibraryCoverDecodePriority(
                epoch: LibraryCoverDecodeEpoch.current,
                placement: .coverSummary,
                order: decodeOrder
            )
        } else {
            priority = LibraryCoverDecodePriority(
                epoch: gridEpochBox?.epoch ?? 0,
                placement: decodePlacement,
                order: decodeOrder
            )
        }

        #if DEBUG
        DebugGridScrollDiagnostics.recordCoverDecodeStart()
        #endif
        do {
            let image = try await LibraryCoverImagePipeline.shared.image(
                for: key,
                priority: priority
            )
            try Task.checkCancellation()

            guard activeRequestID == requestID else {
                return
            }

            if let image {
                loadedImage = LoadedImage(key: key, image: image)
                loadFailed = false
                resolvePendingTelemetry(batchID: activeBatchID, result: .decoded)
            } else {
                loadedImage = nil
                loadFailed = true
                resolvePendingTelemetry(batchID: activeBatchID, result: .failed)
            }
        } catch is CancellationError {
            if activeRequestID == requestID {
                resolvePendingTelemetry(batchID: activeBatchID, result: .cancelled)
            }
            return
        } catch {
            guard activeRequestID == requestID else {
                return
            }
            loadedImage = nil
            loadFailed = true
            resolvePendingTelemetry(batchID: activeBatchID, result: .failed)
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
