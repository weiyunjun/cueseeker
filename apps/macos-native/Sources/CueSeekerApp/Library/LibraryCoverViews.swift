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

    @State private var isPressLatched = false

    func body(content: Content) -> some View {
        let shouldMount = anchor != nil && action != nil && (isVisible || isOpen || isCardSelected || isPressLatched)
        content.overlay(alignment: .bottomTrailing) {
            if shouldMount, let anchor, let action {
                LibraryCoverMoreButton(
                    isVisible: isVisible,
                    isOpen: isOpen,
                    accessibilityNodeID: accessibilityNodeID,
                    anchor: anchor,
                    onHoverChange: onHoverChange,
                    onPressChange: { pressed in
                        if pressed {
                            isPressLatched = true
                        } else if !PointerHoverSession.hasActivePrimaryButtonPress() {
                            isPressLatched = false
                        }
                    },
                    onAccessibilityActivate: onAccessibilityActivate,
                    action: action
                )
                .onReceive(NotificationCenter.default.publisher(for: .cueSeekerMousePressEnded)) { _ in
                    isPressLatched = false
                }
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
            LibraryCachedCoverImage(coverPath: coverPath, coverRevision: coverRevision, placeholderIcon: .video) {
                if let progressFraction = presentation.progressFraction {
                    LibraryCoverProgressBarLayout(progressFraction: progressFraction, height: WorkbenchLibraryMetrics.progressBarHeight) {
                        Rectangle().fill(WorkbenchRedesignColors.libraryProgressTrack)
                        Rectangle().fill(WorkbenchRedesignColors.libraryProgressFill)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignLibraryCoverRadius, style: .continuous))
                }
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

private struct LibraryCoverProgressBarLayout: Layout {
    let progressFraction: Double
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        CGSize(width: proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let clamped = min(max(progressFraction, 0), 1)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: index == 0 ? bounds.width : bounds.width * clamped, height: bounds.height))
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

struct LibraryCachedCoverImage<Overlay: View>: View {
    @Environment(\.isLibraryCoverDecodeActive) private var isCoverDecodeActive
    let coverPath: String?
    let coverRevision: String?
    var imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    var placeholderIcon: AppCoverPlaceholderIcon = .video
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
        placeholderIcon: AppCoverPlaceholderIcon = .video
    ) where Overlay == EmptyView {
        self.coverPath = coverPath
        self.coverRevision = coverRevision
        self.imageVerticalAlignment = imageVerticalAlignment
        self.placeholderIcon = placeholderIcon
        self.overlay = EmptyView()
    }

    init(
        coverPath: String?,
        coverRevision: String?,
        imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top,
        placeholderIcon: AppCoverPlaceholderIcon = .video,
        @ViewBuilder overlay: () -> Overlay
    ) {
        self.coverPath = coverPath
        self.coverRevision = coverRevision
        self.imageVerticalAlignment = imageVerticalAlignment
        self.placeholderIcon = placeholderIcon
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
        ZStack(alignment: .bottomLeading) {
            if let currentImage {
                LibraryCoverFillImage(
                    image: currentImage,
                    verticalAlignment: imageVerticalAlignment
                )
                overlay
            } else if key != nil && !isDecodeFailed {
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
        }
    }

    private var defaultCover: some View {
        LibraryDefaultCoverPlaceholderView(icon: placeholderIcon)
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
