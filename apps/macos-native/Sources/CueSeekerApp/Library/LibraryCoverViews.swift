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
