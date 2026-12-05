import AppKit
import CueSeekerCore
import Foundation
import QuartzCore

@MainActor
final class SRTSubtitleOverlayView: NSView {
    var areSubtitlesVisible = true {
        didSet {
            guard !isApplyingPresentation,
                  oldValue != areSubtitlesVisible
            else { return }
            imageLayer.isHidden = !areSubtitlesVisible
            if !areSubtitlesVisible {
                cancelPendingTelemetry()
            }
            updateImage(force: true)
        }
    }
    var currentTimeMilliseconds = 0 {
        didSet {
            guard !isApplyingPresentation else { return }
            updateImage()
        }
    }
    var videoSize: CGSize? {
        didSet {
            guard !isApplyingPresentation, oldValue != videoSize else { return }
            rebuildLayout()
            needsLayout = true
        }
    }
    var style = SRTSubtitleStyle() {
        didSet {
            guard oldValue != style else { return }
            rebuildLayout()
        }
    }
    var onRenderingFailure: ((String) -> Void)?
    /// The subtitle file itself could not be read. Unlike the renderer's own
    /// in-flight failures this one is the user's to see, so it travels to the
    /// App and is shown in the player's error banner.
    var onSourceLoadFailure: ((URL) -> Void)?
    var onPreparedFrameReady: (() -> Void)?
    var defersLayerPresentation = false

    private struct PendingTelemetryRender {
        let attempt: PlaybackSubtitleFirstFrameAttempt
        var targetTimestampMilliseconds: Int
        var awaitingPrepCompletion: Bool
    }

    private var source: PlaybackSubtitleSource?
    private var loadTask: Task<Void, Never>?
    private var layoutTask: Task<Void, Never>?
    private var canvasResizeTask: Task<Void, Never>?
    private var pendingLayoutCanvasSize: CGSize?
    private var loadingSourceIdentity: URL?
    private var loadedSourceIdentity: URL?
    private var loadFailedForCurrentSource = false
    private var cues: [PlaybackSubtitleCue] = []
    private var preparedLayout: SRTSubtitleLayout?
    private var activeOrdinals: [Int] = []
    private var activeValidRangeMilliseconds: Range<Int>?
    private var renderedImage: CGImage?
    private var displayedImage: CGImage?
    private var displayedSubtitleInput: PlaybackScreenshotSubtitleRenderInput?
    private var displayedVideoSize: CGSize?
    private var stagedReadyAt: CFTimeInterval?
    private var isApplyingPresentation = false
    private var isSuppressingPreparedFrameReadyCallback = false
    private var currentPrepStartedAt: CFTimeInterval?
    private var pendingTelemetry: PendingTelemetryRender?
    private var isEvaluatingSynchronousTelemetry = false
    private let imageLayer = CALayer()

    var hasDisplayedSubtitleImage: Bool {
        !imageLayer.isHidden && imageLayer.contents != nil
    }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        imageLayer.contentsGravity = .resize
        imageLayer.magnificationFilter = .linear
        imageLayer.minificationFilter = .linear
        imageLayer.actions = [
            "contents": NSNull(), "position": NSNull(),
            "bounds": NSNull(), "frame": NSNull()
        ]
        layer?.addSublayer(imageLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit {
        loadTask?.cancel()
        layoutTask?.cancel()
        canvasResizeTask?.cancel()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let framingSize = defersLayerPresentation ? (displayedVideoSize ?? videoSize) : videoSize
        imageLayer.frame = videoRect(for: framingSize)
        scheduleDisplayCanvasSizeUpdateIfNeeded()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        imageLayer.contentsScale = currentBackingScaleFactor
        scheduleDisplayCanvasSizeUpdateIfNeeded()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        imageLayer.contentsScale = currentBackingScaleFactor
        scheduleDisplayCanvasSizeUpdateIfNeeded()
    }

    func isPreparedForPresentation(
        atMilliseconds targetMilliseconds: Int,
        videoSize targetVideoSize: CGSize?
    ) -> Bool {
        guard let source, source.format == .srt, areSubtitlesVisible else {
            return true
        }
        if loadFailedForCurrentSource {
            return true
        }
        if let targetVideoSize, videoSize != targetVideoSize {
            return false
        }
        guard videoSize != nil, loadTask == nil, layoutTask == nil else {
            return false
        }
        let expectedIdentity = Self.identity(for: source)
        guard loadedSourceIdentity == expectedIdentity else {
            return false
        }
        if cues.isEmpty {
            return true
        }
        guard preparedLayout != nil else {
            return false
        }
        let safeMilliseconds = max(0, targetMilliseconds)
        return activeValidRangeMilliseconds?.contains(safeMilliseconds) == true
    }

    func isPreparedForManualSwitch(
        for targetSource: PlaybackSubtitleSource,
        videoSize targetVideoSize: CGSize?
    ) -> Bool {
        let expectedIdentity = Self.identity(for: targetSource)
        guard let source,
              source.format == .srt,
              Self.identity(for: source) == expectedIdentity
        else {
            return false
        }
        guard areSubtitlesVisible else {
            return true
        }
        if loadFailedForCurrentSource {
            return false
        }
        if let targetVideoSize, videoSize != targetVideoSize {
            return false
        }
        guard videoSize != nil,
              loadTask == nil,
              layoutTask == nil,
              loadedSourceIdentity == expectedIdentity
        else {
            return false
        }
        return stagedReadyAt != nil || cues.isEmpty
    }

    func retargetDeferredPresentation(
        videoSize nextVideoSize: CGSize?,
        milliseconds: Int
    ) {
        let safeMilliseconds = max(0, milliseconds)
        if var pending = pendingTelemetry, !pending.attempt.isCancelled {
            pending.targetTimestampMilliseconds = safeMilliseconds
            pendingTelemetry = pending
        }
        let previousMilliseconds = currentTimeMilliseconds
        let videoSizeChanged = nextVideoSize != nil && videoSize != nextVideoSize
        isApplyingPresentation = true
        if let nextVideoSize {
            videoSize = nextVideoSize
        }
        currentTimeMilliseconds = safeMilliseconds
        isApplyingPresentation = false

        isSuppressingPreparedFrameReadyCallback = true
        defer { isSuppressingPreparedFrameReadyCallback = false }

        if videoSizeChanged {
            if var pending = pendingTelemetry, !pending.attempt.isCancelled {
                pending.awaitingPrepCompletion = true
                pendingTelemetry = pending
            }
            rebuildLayout()
            needsLayout = true
        } else if loadTask == nil,
                  layoutTask == nil,
                  preparedLayout != nil,
                  (previousMilliseconds != safeMilliseconds
                    || activeValidRangeMilliseconds?.contains(safeMilliseconds) != true) {
            updateImage()
        }
    }

    func flushDeferredLayerPresentation(
        isSynchronousCommit: Bool,
        committedAt: CFTimeInterval = CACurrentMediaTime()
    ) {
        defersLayerPresentation = false
        displayedVideoSize = videoSize
        let nextImage = (source != nil && areSubtitlesVisible && !loadFailedForCurrentSource)
            ? renderedImage
            : nil
        displayedImage = nextImage
        displayedSubtitleInput = makeSubtitleInput(for: nextImage)
        imageLayer.frame = videoRect(for: displayedVideoSize)
        imageLayer.contentsScale = currentBackingScaleFactor
        imageLayer.isHidden = !areSubtitlesVisible
        imageLayer.contents = nextImage

        let readyAt = stagedReadyAt ?? committedAt
        stagedReadyAt = nil
        if let pending = pendingTelemetry, !pending.awaitingPrepCompletion {
            pendingTelemetry = nil
            if !pending.attempt.isCancelled {
                if isSynchronousCommit {
                    pending.attempt.completeSynchronouslyAtCommit(
                        at: committedAt,
                        frameReadyAt: readyAt
                    )
                } else {
                    pending.attempt.completeAsynchronously(at: committedAt)
                }
            }
        }
    }

    func releaseDeferredLayerPresentationForTimeout(
        committedAt: CFTimeInterval = CACurrentMediaTime()
    ) {
        defersLayerPresentation = false
        stagedReadyAt = nil
        displayedImage = nil
        displayedSubtitleInput = nil
        displayedVideoSize = videoSize
        imageLayer.frame = videoRect(for: displayedVideoSize)
        imageLayer.isHidden = !areSubtitlesVisible
        imageLayer.contents = nil
        pendingTelemetry?.attempt.markVideoCommitted(at: committedAt)
    }

    func clearDisplayedLayersImmediately() {
        defersLayerPresentation = false
        stagedReadyAt = nil
        displayedImage = nil
        displayedSubtitleInput = nil
        displayedVideoSize = nil
        imageLayer.contents = nil
    }

    func cancelPendingTelemetry() {
        pendingTelemetry?.attempt.cancel()
        pendingTelemetry = nil
        isEvaluatingSynchronousTelemetry = false
    }

    func setSource(_ source: PlaybackSubtitleSource?) {
        guard let source, source.format == .srt else {
            cancelPendingTelemetry()
            loadTask?.cancel()
            layoutTask?.cancel()
            canvasResizeTask?.cancel()
            canvasResizeTask = nil
            pendingLayoutCanvasSize = nil
            self.source = nil
            loadingSourceIdentity = nil
            loadedSourceIdentity = nil
            loadFailedForCurrentSource = false
            currentPrepStartedAt = nil
            cues = []
            preparedLayout = nil
            activeOrdinals = []
            activeValidRangeMilliseconds = nil
            renderedImage = nil
            stagedReadyAt = nil
            if !defersLayerPresentation {
                displayedImage = nil
                displayedSubtitleInput = nil
                displayedVideoSize = nil
                imageLayer.contents = nil
            }
            return
        }

        let nextIdentity = Self.identity(for: source)
        let currentIdentity = self.source.map(Self.identity(for:))
        self.source = source
        if nextIdentity == currentIdentity,
           nextIdentity == loadingSourceIdentity
            || nextIdentity == loadedSourceIdentity {
            return
        }

        cancelPendingTelemetry()
        loadTask?.cancel()
        layoutTask?.cancel()
        canvasResizeTask?.cancel()
        canvasResizeTask = nil
        pendingLayoutCanvasSize = nil
        loadingSourceIdentity = nextIdentity
        loadedSourceIdentity = nil
        loadFailedForCurrentSource = false
        currentPrepStartedAt = CACurrentMediaTime()
        cues = []
        preparedLayout = nil
        activeOrdinals = []
        activeValidRangeMilliseconds = nil
        renderedImage = nil
        stagedReadyAt = nil
        if !defersLayerPresentation {
            displayedImage = nil
            displayedSubtitleInput = nil
            imageLayer.contents = nil
        }

        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                guard !Task.isCancelled else { return }
                let cues = try SRTSubtitleRenderer.loadPlaybackCues(
                    from: source,
                    isCancelled: { Task.isCancelled }
                )
                guard !Task.isCancelled else { return }
                await self?.finishLoading(
                    cues,
                    sourceIdentity: nextIdentity
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                await self?.finishLoading(
                    nil,
                    sourceIdentity: nextIdentity,
                    errorMessage: "SRT renderer failed to load source: \(error.localizedDescription)"
                )
            }
        }
    }

    func setPresentation(
        source nextSource: PlaybackSubtitleSource?,
        videoSize nextVideoSize: CGSize?,
        milliseconds: Int,
        isVisible: Bool
    ) {
        _ = setPresentation(
            source: nextSource,
            videoSize: nextVideoSize,
            milliseconds: milliseconds,
            isVisible: isVisible,
            telemetryAttempt: nil
        )
    }

    @discardableResult
    func setPresentation(
        source nextSource: PlaybackSubtitleSource?,
        videoSize nextVideoSize: CGSize?,
        milliseconds: Int,
        isVisible: Bool,
        telemetryAttempt: PlaybackSubtitleFirstFrameAttempt?
    ) -> PlaybackSubtitleCommitSyncState {
        cancelPendingTelemetry()
        let opStartedAt = telemetryAttempt?.startedAt ?? CACurrentMediaTime()
        let previousVideoSize = videoSize
        let previousIdentity = source.map(Self.identity(for:))
        let safeMilliseconds = max(0, milliseconds)
        let nextIdentity = nextSource.map(Self.identity(for:))
        let targetCanvasSize = renderCanvasSize(for: nextVideoSize)
        let matchesPreparedCanvas = preparedLayout != nil
            && layoutTask == nil
            && preparedLayout?.canvasSize == targetCanvasSize
        let willReusePreparedLayoutSynchronously = nextSource != nil
            && nextSource?.format == .srt
            && isVisible
            && previousIdentity == nextIdentity
            && loadedSourceIdentity == previousIdentity
            && previousVideoSize == nextVideoSize
            && matchesPreparedCanvas

        isApplyingPresentation = true
        videoSize = nextVideoSize
        currentTimeMilliseconds = safeMilliseconds
        areSubtitlesVisible = isVisible
        isApplyingPresentation = false
        imageLayer.isHidden = !isVisible

        setSource(nextSource)

        guard let nextSource, nextSource.format == .srt else {
            telemetryAttempt?.cancel()
            return .noSubtitle
        }

        if previousIdentity == Self.identity(for: nextSource) {
            if previousVideoSize != nextVideoSize || !matchesPreparedCanvas {
                rebuildLayout()
                needsLayout = true
            } else {
                if willReusePreparedLayoutSynchronously,
                   let attempt = telemetryAttempt,
                   !attempt.isCancelled {
                    attempt.markReusedSource(renderStartedAt: opStartedAt)
                    isEvaluatingSynchronousTelemetry = true
                    pendingTelemetry = PendingTelemetryRender(
                        attempt: attempt,
                        targetTimestampMilliseconds: safeMilliseconds,
                        awaitingPrepCompletion: false
                    )
                }
                updateImage(force: true)
                isEvaluatingSynchronousTelemetry = false
            }
        }

        guard isVisible else {
            cancelPendingTelemetry()
            telemetryAttempt?.cancel()
            return .hidden
        }

        if willReusePreparedLayoutSynchronously {
            return .syncReady
        }

        if let attempt = telemetryAttempt, !attempt.isCancelled {
            let waitingForDeferredVideoSize = defersLayerPresentation
                && !loadFailedForCurrentSource
                && nextVideoSize == nil
            if loadTask != nil || layoutTask != nil || waitingForDeferredVideoSize {
                attempt.markPrepStarted(at: currentPrepStartedAt ?? opStartedAt)
                pendingTelemetry = PendingTelemetryRender(
                    attempt: attempt,
                    targetTimestampMilliseconds: safeMilliseconds,
                    awaitingPrepCompletion: true
                )
            } else {
                attempt.cancel()
            }
        }
        return .asyncPending
    }

    func commitPreservedPresentation(
        videoSize nextVideoSize: CGSize?,
        milliseconds: Int,
        attempt: PlaybackSubtitleFirstFrameAttempt?
    ) -> PlaybackSubtitleCommitSyncState {
        if attempt != nil {
            cancelPendingTelemetry()
        }
        let opStartedAt = attempt?.startedAt ?? CACurrentMediaTime()
        let safeMilliseconds = max(0, milliseconds)

        let targetCanvasSize = renderCanvasSize(for: nextVideoSize)
        if let attempt, !attempt.isCancelled, source != nil, areSubtitlesVisible {
            let canPotentiallySync = (videoSize == nextVideoSize)
                && layoutTask == nil
                && preparedLayout != nil
                && preparedLayout?.canvasSize == targetCanvasSize
            if canPotentiallySync {
                attempt.markReusedSource(renderStartedAt: opStartedAt)
                isEvaluatingSynchronousTelemetry = true
                pendingTelemetry = PendingTelemetryRender(
                    attempt: attempt,
                    targetTimestampMilliseconds: safeMilliseconds,
                    awaitingPrepCompletion: false
                )
            }
        }

        let previousVideoSize = videoSize
        videoSize = nextVideoSize
        if previousVideoSize == nextVideoSize,
           let source,
           loadedSourceIdentity == Self.identity(for: source),
           !cues.isEmpty,
           (pendingLayoutCanvasSize ?? preparedLayout?.canvasSize) != targetCanvasSize {
            rebuildLayout()
        }
        currentTimeMilliseconds = safeMilliseconds
        isEvaluatingSynchronousTelemetry = false

        guard source != nil else {
            cancelPendingTelemetry()
            attempt?.cancel()
            return .noSubtitle
        }
        guard areSubtitlesVisible else {
            cancelPendingTelemetry()
            attempt?.cancel()
            return .hidden
        }

        if preparedLayout != nil,
           loadTask == nil,
           layoutTask == nil,
           preparedLayout?.canvasSize == targetCanvasSize {
            if defersLayerPresentation {
                if stagedReadyAt == nil {
                    stagedReadyAt = CACurrentMediaTime()
                }
            } else if pendingTelemetry != nil {
                completePendingTelemetryIfPresenting(isSynchronous: true)
            }
            return .syncReady
        }

        if let attempt, !attempt.isCancelled {
            if loadTask != nil || layoutTask != nil {
                attempt.markPrepStarted(at: currentPrepStartedAt ?? opStartedAt)
                pendingTelemetry = PendingTelemetryRender(
                    attempt: attempt,
                    targetTimestampMilliseconds: safeMilliseconds,
                    awaitingPrepCompletion: true
                )
            } else {
                attempt.cancel()
            }
        }
        return .asyncPending
    }

    func bindTelemetryAttemptAfterLoadSetup(
        milliseconds: Int,
        attempt: PlaybackSubtitleFirstFrameAttempt
    ) {
        cancelPendingTelemetry()
        guard source != nil, areSubtitlesVisible, !attempt.isCancelled else {
            attempt.cancel()
            return
        }
        let safeMilliseconds = max(0, milliseconds)
        if loadTask != nil || layoutTask != nil {
            attempt.markPrepStarted(at: currentPrepStartedAt ?? attempt.startedAt)
            pendingTelemetry = PendingTelemetryRender(
                attempt: attempt,
                targetTimestampMilliseconds: safeMilliseconds,
                awaitingPrepCompletion: true
            )
            return
        }
        if preparedLayout != nil {
            attempt.markReusedSource(renderStartedAt: attempt.startedAt)
            attempt.completeSynchronouslyAtCommit(at: CACurrentMediaTime())
            return
        }
        attempt.cancel()
    }

    private func finishLoading(
        _ cues: [PlaybackSubtitleCue]?,
        sourceIdentity expectedSourceIdentity: URL,
        errorMessage: String? = nil
    ) {
        guard source.map(Self.identity(for:)) == expectedSourceIdentity,
              loadingSourceIdentity == expectedSourceIdentity
        else {
            return
        }
        loadTask = nil
        loadingSourceIdentity = nil
        if let errorMessage {
            loadedSourceIdentity = nil
            loadFailedForCurrentSource = true
            currentPrepStartedAt = nil
            cancelPendingTelemetry()
            onRenderingFailure?(errorMessage)
            if let sourceURL = source?.url {
                onSourceLoadFailure?(sourceURL)
            }
            return
        }
        loadFailedForCurrentSource = false
        loadedSourceIdentity = expectedSourceIdentity
        self.cues = cues ?? []
        rebuildLayout()
    }

    private func rebuildLayout() {
        canvasResizeTask?.cancel()
        canvasResizeTask = nil
        layoutTask?.cancel()
        layoutTask = nil
        pendingLayoutCanvasSize = nil
        guard let source,
              let videoSize,
              let canvasSize = renderCanvasSize(for: videoSize)
        else {
            preparedLayout = nil
            activeValidRangeMilliseconds = nil
            renderedImage = nil
            stagedReadyAt = nil
            if !defersLayerPresentation {
                displayedImage = nil
                displayedSubtitleInput = nil
                imageLayer.contents = nil
            }
            let waitingForDeferredVideoSize = defersLayerPresentation
                && source != nil
                && !loadFailedForCurrentSource
                && videoSize == nil
            if loadTask == nil && !waitingForDeferredVideoSize {
                currentPrepStartedAt = nil
                cancelPendingTelemetry()
            }
            return
        }
        let sourceIdentity = Self.identity(for: source)
        guard loadedSourceIdentity == sourceIdentity else {
            return
        }
        if cues.isEmpty {
            preparedLayout = nil
            renderedImage = nil
            activeOrdinals = []
            activeValidRangeMilliseconds = 0..<Int.max
            currentPrepStartedAt = nil
            if var pending = pendingTelemetry, pending.awaitingPrepCompletion {
                if pending.attempt.isCancelled {
                    pendingTelemetry = nil
                } else {
                    pending.attempt.markPrepFinished(at: CACurrentMediaTime())
                    pending.awaitingPrepCompletion = false
                    pendingTelemetry = pending
                }
            }
            if defersLayerPresentation {
                stagedReadyAt = CACurrentMediaTime()
                if !isSuppressingPreparedFrameReadyCallback {
                    onPreparedFrameReady?()
                }
            } else {
                displayedImage = nil
                displayedSubtitleInput = nil
                displayedVideoSize = videoSize
                imageLayer.frame = videoRect(for: displayedVideoSize)
                imageLayer.contents = nil
                completePendingTelemetryIfPresenting(isSynchronous: isEvaluatingSynchronousTelemetry)
            }
            return
        }
        if defersLayerPresentation {
            preparedLayout = nil
            renderedImage = nil
            stagedReadyAt = nil
            activeOrdinals = []
            activeValidRangeMilliseconds = nil
        }
        if currentPrepStartedAt == nil {
            currentPrepStartedAt = CACurrentMediaTime()
        }
        pendingLayoutCanvasSize = canvasSize
        let cues = self.cues
        let style = self.style
        layoutTask = Task.detached(priority: .userInitiated) { [weak self] in
            let layout = SRTSubtitleRenderer.makeLayout(
                cues: cues,
                canvasSize: canvasSize,
                style: style,
                isCancelled: { Task.isCancelled }
            )
            guard !Task.isCancelled else { return }
            await self?.finishLayout(
                layout,
                sourceIdentity: sourceIdentity,
                videoSize: videoSize,
                canvasSize: canvasSize,
                style: style
            )
        }
    }

    private func finishLayout(
        _ layout: SRTSubtitleLayout?,
        sourceIdentity expectedSourceIdentity: URL,
        videoSize expectedVideoSize: CGSize,
        canvasSize expectedCanvasSize: CGSize,
        style expectedStyle: SRTSubtitleStyle
    ) {
        guard source.map(Self.identity(for:)) == expectedSourceIdentity,
              loadedSourceIdentity == expectedSourceIdentity,
              videoSize == expectedVideoSize,
              pendingLayoutCanvasSize == expectedCanvasSize,
              style == expectedStyle
        else {
            return
        }
        layoutTask = nil
        pendingLayoutCanvasSize = nil
        preparedLayout = layout
        currentPrepStartedAt = nil
        guard layout != nil else {
            cancelPendingTelemetry()
            updateImage(force: true)
            return
        }
        if var pending = pendingTelemetry, pending.awaitingPrepCompletion {
            if pending.attempt.isCancelled {
                pendingTelemetry = nil
            } else {
                pending.attempt.markPrepFinished(at: CACurrentMediaTime())
                pending.awaitingPrepCompletion = false
                pendingTelemetry = pending
            }
        }
        updateImage(force: true)
        scheduleDisplayCanvasSizeUpdateIfNeeded()
    }

    private func scheduleDisplayCanvasSizeUpdateIfNeeded() {
        canvasResizeTask?.cancel()
        canvasResizeTask = nil
        guard let source,
              loadedSourceIdentity == Self.identity(for: source),
              !cues.isEmpty,
              let nextCanvasSize = renderCanvasSize(),
              (pendingLayoutCanvasSize ?? preparedLayout?.canvasSize) != nextCanvasSize
        else { return }
        canvasResizeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled, let self else { return }
            self.canvasResizeTask = nil
            if let latest = self.renderCanvasSize(),
               (self.pendingLayoutCanvasSize ?? self.preparedLayout?.canvasSize) != latest {
                self.rebuildLayout()
            }
        }
    }

    private func updateImage(force: Bool = false) {
        guard areSubtitlesVisible, let preparedLayout else {
            activeValidRangeMilliseconds = nil
            renderedImage = nil
            if !defersLayerPresentation {
                displayedImage = nil
                displayedSubtitleInput = nil
                imageLayer.contents = nil
            }
            return
        }
        if !force,
           let activeValidRangeMilliseconds,
           activeValidRangeMilliseconds.contains(currentTimeMilliseconds) {
            if defersLayerPresentation {
                if stagedReadyAt == nil {
                    stagedReadyAt = CACurrentMediaTime()
                }
                if !isSuppressingPreparedFrameReadyCallback {
                    onPreparedFrameReady?()
                }
            } else {
                completePendingTelemetryIfPresenting(isSynchronous: isEvaluatingSynchronousTelemetry)
            }
            return
        }
        let nextValidRange = Self.validRange(
            for: preparedLayout.track.cues,
            at: currentTimeMilliseconds
        )
        activeValidRangeMilliseconds = nextValidRange
        let ordinals = preparedLayout.track
            .activeCues(atMilliseconds: currentTimeMilliseconds)
            .map(\.sourceOrdinal)
        guard force || ordinals != activeOrdinals else {
            if defersLayerPresentation {
                if stagedReadyAt == nil {
                    stagedReadyAt = CACurrentMediaTime()
                }
                if !isSuppressingPreparedFrameReadyCallback {
                    onPreparedFrameReady?()
                }
            } else {
                completePendingTelemetryIfPresenting(isSynchronous: isEvaluatingSynchronousTelemetry)
            }
            return
        }
        activeOrdinals = ordinals
        renderedImage = SRTSubtitleRenderer.image(
            layout: preparedLayout,
            atMilliseconds: currentTimeMilliseconds
        )
        if defersLayerPresentation {
            stagedReadyAt = CACurrentMediaTime()
            if !isSuppressingPreparedFrameReadyCallback {
                onPreparedFrameReady?()
            }
        } else {
            displayedImage = renderedImage
            displayedSubtitleInput = makeSubtitleInput(for: renderedImage)
            displayedVideoSize = videoSize
            imageLayer.frame = videoRect(for: displayedVideoSize)
            imageLayer.contentsScale = currentBackingScaleFactor
            imageLayer.contents = renderedImage
            completePendingTelemetryIfPresenting(isSynchronous: isEvaluatingSynchronousTelemetry)
        }
    }

    private func completePendingTelemetryIfPresenting(isSynchronous: Bool) {
        guard let pending = pendingTelemetry,
              !pending.awaitingPrepCompletion
        else {
            return
        }
        pendingTelemetry = nil
        guard !pending.attempt.isCancelled else {
            return
        }
        let presentedAt = CACurrentMediaTime()
        if isSynchronous {
            pending.attempt.completeSynchronouslyAtCommit(at: presentedAt)
        } else {
            pending.attempt.completeAsynchronously(at: presentedAt)
        }
    }

    func nextScheduledRenderMilliseconds(after timestampMilliseconds: Int) -> Int? {
        guard areSubtitlesVisible, source != nil else { return nil }
        guard let preparedLayout else {
            return timestampMilliseconds + 33
        }
        let range = activeValidRangeMilliseconds ?? Self.validRange(
            for: preparedLayout.track.cues,
            at: timestampMilliseconds
        )
        guard range.contains(timestampMilliseconds) else {
            return timestampMilliseconds
        }
        guard range.upperBound < Int.max else { return nil }
        return max(timestampMilliseconds + 1, range.upperBound)
    }

    private static func validRange(
        for cues: [PlaybackSubtitleCue],
        at timestampMilliseconds: Int
    ) -> Range<Int> {
        var lowerBound = 0
        var upperBound = Int.max
        for cue in cues {
            let startMs = max(0, cue.startMilliseconds)
            let endMs = max(startMs, cue.endMilliseconds)
            guard endMs > startMs else { continue }
            if timestampMilliseconds >= startMs && timestampMilliseconds < endMs {
                if startMs > lowerBound { lowerBound = startMs }
                if endMs < upperBound { upperBound = endMs }
            } else if endMs <= timestampMilliseconds {
                if endMs > lowerBound { lowerBound = endMs }
            } else if startMs > timestampMilliseconds {
                if startMs < upperBound { upperBound = startMs }
            }
        }
        if upperBound <= lowerBound {
            upperBound = max(lowerBound + 1, timestampMilliseconds + 1)
        }
        return lowerBound..<upperBound
    }

    func currentPresentationImage() -> CGImage? {
        guard areSubtitlesVisible else { return nil }
        return defersLayerPresentation ? displayedImage : renderedImage
    }

    func currentPresentationSubtitleInput() -> PlaybackScreenshotSubtitleRenderInput? {
        guard areSubtitlesVisible else { return nil }
        return defersLayerPresentation ? displayedSubtitleInput : makeSubtitleInput(for: renderedImage)
    }

    private func makeSubtitleInput(for image: CGImage?) -> PlaybackScreenshotSubtitleRenderInput? {
        guard image != nil, let source else { return nil }
        return .srt(source: source, cues: cues, style: style, timestampMilliseconds: currentTimeMilliseconds)
    }

    private var currentBackingScaleFactor: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private func renderCanvasSize(for targetVideoSize: CGSize? = nil) -> CGSize? {
        SourceFaithfulASSSubtitleLayout.displayCanvasSize(
            videoSize: targetVideoSize ?? videoSize,
            bounds: bounds,
            backingScaleFactor: currentBackingScaleFactor
        )
    }

    nonisolated private static func identity(
        for source: PlaybackSubtitleSource
    ) -> URL {
        source.url.standardizedMediaURL
    }

    private func videoRect(for targetVideoSize: CGSize?) -> CGRect {
        SourceFaithfulASSSubtitleLayout.videoRect(
            videoSize: targetVideoSize,
            in: bounds
        )
    }

}
