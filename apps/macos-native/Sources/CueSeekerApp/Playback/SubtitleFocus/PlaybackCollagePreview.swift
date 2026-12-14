import AppKit
import CoreGraphics
import QuartzCore
import SwiftUI

struct PlaybackCollagePreviewPane: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    // Covered by the Command Panel, or under an open menu, the preview keeps
    // its hover where it is and takes no click.
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let store: PlaybackCollagePreviewStore
    var isEmpty: Bool = false
    /// A click on a group's strip, with the reel ordinal of the first cue of
    /// the group drawn there.
    var onJumpToCue: (Int) -> Void = { _ in }

    var body: some View {
        ZStack {
            PlaybackCollagePreviewImageScrollView(
                store: store,
                isEmpty: isEmpty,
                reducesMotion: reduceMotion,
                layerContext: layerContext,
                onJumpToCue: onJumpToCue
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(isEmpty ? 0 : 1)
            .accessibilityIdentifier("playback-collage-preview-image")

            if isEmpty {
                WorkbenchEmptyHint(
                    icon: .collageHint,
                    message: L("playback.collage.empty_hint")
                )
                .padding(PlaybackSubtitleFocusMetrics.contentInset)
                .accessibilityIdentifier("playback-collage-preview-empty")
            }
        }
    }
}

struct PlaybackCollagePreviewImageScrollView: NSViewRepresentable {
    @ObservedObject var store: PlaybackCollagePreviewStore
    let isEmpty: Bool
    let reducesMotion: Bool
    var layerContext = InterfaceLayerContext(layer: .playbackOverlay)
    let onJumpToCue: (Int) -> Void

    func makeNSView(context: Context) -> PlaybackCollagePreviewScrollContainerView {
        let view = PlaybackCollagePreviewScrollContainerView()
        configure(view)
        return view
    }

    func updateNSView(
        _ nsView: PlaybackCollagePreviewScrollContainerView,
        context: Context
    ) {
        configure(nsView)
    }

    static func dismantleNSView(
        _ nsView: PlaybackCollagePreviewScrollContainerView,
        coordinator: Void
    ) {
        nsView.cancelRevealScroll()
    }

    private func configure(_ view: PlaybackCollagePreviewScrollContainerView) {
        view.updateInteraction(isEmpty: isEmpty, layerContext: layerContext)
        view.onJumpToCue = onJumpToCue
        view.updatePreview(store: store, reducesMotion: reducesMotion)
    }
}

final class PlaybackCollagePreviewScrollContainerView: NSView {
    @MainActor private static weak var activeView: PlaybackCollagePreviewScrollContainerView?

    @MainActor
    static func syncPointerMoved(in window: NSWindow, atWindowPoint windowPoint: CGPoint?) {
        guard let v = activeView, v.window === window, !window.isWindowChromeDragging else { return }
        if let windowPoint {
            if !PointerHoverScrollState.shared.isHoverSuppressed(in: window) { v.pointerMoved(toWindowPoint: windowPoint) }
        } else {
            v.clearHoverIfInteractive()
        }
    }

    private static let hoverScale = WorkbenchControlMetrics.redesignCollageGroupHoverScale
    private static let hoverDuration = WorkbenchControlMetrics.redesignCollageGroupHoverDuration
    private static let verticalContentPadding = WorkbenchControlMetrics.redesignSpacing5

    private let scrollView = NSScrollView()
    private let imageDocumentView = PlaybackCollagePreviewImageDocumentView()
    private let imageView = NSImageView()
    // Enlarged strips live here, above the scroll view and below the
    // scrollbar: outside the clip, so a strip can grow past the image's edges.
    private let spillView = PlaybackCollagePreviewSpillView()
    private let scrollbarView = TableScrollbarOverlayView()
    private var trackingArea: NSTrackingArea?
    private var image: CGImage?
    private var segments: [PlaybackCollagePreviewSegment] = []
    /// The strip under the pointer at its last real movement. Nothing else
    /// moves it: the wheel scrolls it along with the image, and a new image
    /// only ends it until the pointer moves again.
    private(set) var hoveredSegmentIndex: Int?
    private var pressedSegmentIndex: Int?
    private var lastPointerWindowPoint: CGPoint?
    private var isForwardingScrollWheel = false
    /// The strip under the pointer, growing or grown.
    private var hoveredStrip: PlaybackCollagePreviewStrip?
    /// Strips shrinking back to their place; gone once they arrive.
    private var retiringStrips: [PlaybackCollagePreviewStrip] = []

    private var layerContext = InterfaceLayerContext(layer: .playbackOverlay)
    private var isEmpty = false
    private var reducesMotion = false
    private weak var previewStore: PlaybackCollagePreviewStore?
    private var hasRestoredScrollOffset = false
    private lazy var scrollAnimator: PlaybackSubtitleFocusReelPositionAnimator = {
        let animator = PlaybackSubtitleFocusReelPositionAnimator(
            onUpdate: { [weak self] offsetY in
                self?.applyVerticalScrollOffset(offsetY)
            },
            onCompletion: {}
        )
        animator.hostView = self
        return animator
    }()
    private var isInteractionEnabled: Bool {
        !isEmpty
            && (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
            && !((window as? CueSeekerWindow)?.interfaceLayers?.isFrozen(layerContext.layer) ?? layerContext.isFrozen)
    }
    var onJumpToCue: (Int) -> Void = { _ in }

    override var isFlipped: Bool {
        true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .allowed
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true

        imageView.imageAlignment = .alignTop
        imageView.imageFrameStyle = .none
        imageView.imageScaling = .scaleAxesIndependently
        imageView.isEditable = false
        imageDocumentView.addSubview(imageView)
        scrollView.documentView = imageDocumentView

        scrollbarView.visibleAxes = [.vertical]
        scrollbarView.bindScrollView(
            { [weak self] in self?.scrollView },
            axes: { [.vertical] }
        )
        scrollbarView.onDragStateChanged = { [weak self] isDragging in
            if isDragging {
                self?.scrollAnimator.cancel()
            }
        }
        scrollbarView.onScrollWheel = { [weak self] event in
            self?.scrollWheel(with: event)
        }
        addSubview(scrollView)
        addSubview(spillView)
        addSubview(scrollbarView)

        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(scrollBoundsDidChange),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        for (name, selector) in [
            (Notification.Name.cueSeekerScrollDebounceSettled, #selector(focusDidChange(_:))),
            (Notification.Name.cueSeekerHoverSuppressed, #selector(hoverDidSuppress(_:))),
            (Notification.Name.cueSeekerMousePressEnded, #selector(mousePressDidEnd(_:))),
        ] {
            center.addObserver(self, selector: selector, name: name, object: nil)
        }
    }

    func updateInteraction(isEmpty: Bool, layerContext: InterfaceLayerContext) {
        self.isEmpty = isEmpty
        self.layerContext = layerContext
        syncInteractionState(recomputeHoverIfEnabled: true)
    }

    private func syncInteractionState(recomputeHoverIfEnabled: Bool) {
        let enabled = isInteractionEnabled
        let wasEnabled = !scrollbarView.isInteractionFrozen
        scrollbarView.isInteractionFrozen = !enabled
        if !enabled {
            pressedSegmentIndex = nil
            if isEmpty {
                scrollAnimator.cancel()
            }
            if isEmpty || (window as? CueSeekerWindow)?.isSizeTransitionFrozen() == true {
                setHoveredSegment(nil)
            }
        } else if recomputeHoverIfEnabled,
                  !wasEnabled,
                  let window,
                  !window.isWindowChromeDragging,
                  !PointerHoverScrollState.shared.isHoverSuppressed(in: window),
                  !AppCursorVisibility.isCursorHidden
        {
            pointerMoved(toWindowPoint: window.mouseLocationOutsideOfEventStream)
        }
    }

    @objc private func hoverDidSuppress(_ notification: Notification) {
        if let surface = notification.userInfo?["surface"] as? TooltipSurface,
           surface != ((window as? CueSeekerWindow)?.tooltipSurface ?? .main)
        {
            return
        }
        let clearsFrozenHover =
            (notification.userInfo?["clearsFrozenHover"] as? Bool) == true
        guard clearsFrozenHover || isInteractionEnabled else {
            return
        }
        setHoveredSegment(nil)
    }

    @objc private func mousePressDidEnd(_ notification: Notification) {
        if let notificationWindow = notification.object as? NSWindow,
           let window,
           notificationWindow !== window
        {
            return
        }
        let clearsHover = (notification.userInfo?["clearsHover"] as? Bool) == true
        pressedSegmentIndex = nil
        if clearsHover {
            clearHoverIfInteractive()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let options: NSTrackingArea.Options = (window is CueSeekerWindow)
            ? [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
            : [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
        let area = NSTrackingArea(rect: .zero, options: options, owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard window?.isWindowChromeDragging != true else {
            return
        }
        if let window, !isPointerOverWindow(window) {
            clearHoverIfInteractive()
            return
        }
        guard !PointerHoverScrollState.shared.isHoverSuppressed(in: window) else {
            return
        }
        pointerMoved(toWindowPoint: event.locationInWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            if Self.activeView === self { Self.activeView = nil }
            scrollAnimator.cancel(); pressedSegmentIndex = nil; clearHoverIfInteractive()
        } else {
            Self.activeView = self
            syncInteractionState(recomputeHoverIfEnabled: false)
        }
    }

    override func layout() {
        super.layout()
        let inset = PlaybackSubtitleFocusMetrics.contentInset
        let contentFrame = CGRect(
            x: bounds.minX + inset,
            y: bounds.minY,
            width: max(0, bounds.width - inset * 2),
            height: max(0, bounds.height)
        )
        if scrollView.frame != contentFrame {
            scrollAnimator.cancel()
        }
        scrollView.frame = contentFrame
        spillView.frame = bounds
        scrollbarView.frame = bounds
        updateImageLayout()
        revealPendingSegmentIfReady()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, isInteractionEnabled, frame.contains(point) else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point
        let windowPoint = superview?.convert(point, to: nil) ?? convert(local, to: nil)
        guard bounds.contains(local), !isPointOccluded(windowPoint) else { return nil }
        if let scrollbarHit = scrollbarView.hitTest(local) { return scrollbarHit }
        return self
    }

    override func scrollWheel(with event: NSEvent) {
        guard isInteractionEnabled, !isForwardingScrollWheel else {
            super.scrollWheel(with: event)
            return
        }
        scrollAnimator.cancel()
        isForwardingScrollWheel = true
        scrollView.scrollWheel(with: event)
        isForwardingScrollWheel = false
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if let window { Self.syncPointerMoved(in: window, atWindowPoint: event.locationInWindow) }
    }

    override func mouseDown(with event: NSEvent) {
        guard isInteractionEnabled,
              let window,
              !isPointOccluded(event.locationInWindow),
              PointerHoverSession.pressState(in: window)?.blocksAllHover != true,
              !isPointOnScrollbar(event.locationInWindow),
              let index = segmentIndex(atWindowPoint: event.locationInWindow)
        else {
            clearHoverIfInteractive()
            super.mouseDown(with: event)
            return
        }
        pressedSegmentIndex = index
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressedSegmentIndex != nil else {
            clearHoverIfInteractive()
            super.mouseDragged(with: event)
            return
        }
        pointerMoved(toWindowPoint: event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        guard let pressed = pressedSegmentIndex else {
            super.mouseUp(with: event)
            return
        }
        pressedSegmentIndex = nil
        guard isInteractionEnabled else { return }
        guard let window else {
            setHoveredSegment(nil)
            return
        }
        let windowPoint = event.locationInWindow
        let isAccessible = !isPointOccluded(windowPoint) && isPointerOverWindow(window)
        let canEvaluateHover = isAccessible
            && !window.isWindowChromeDragging
            && !PointerHoverScrollState.shared.isHoverSuppressed(in: window)
            && !AppCursorVisibility.isCursorHidden
            && !PointerHoverSession.hasActiveExternalPress(in: window)
        let hitIndex = (isAccessible && !isPointOnScrollbar(windowPoint))
            ? segmentIndex(atWindowPoint: windowPoint)
            : nil
        if let hitIndex, hitIndex == pressed {
            if canEvaluateHover { setHoveredSegment(hitIndex) }
            onJumpToCue(segments[hitIndex].firstCueOrdinal)
            return
        }
        setHoveredSegment(canEvaluateHover ? hitIndex : nil)
    }

    override func rightMouseDown(with event: NSEvent) {
        cancelHoverForSecondaryPress()
        super.rightMouseDown(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        cancelHoverForSecondaryPress()
        super.otherMouseDown(with: event)
    }

    private func cancelHoverForSecondaryPress() {
        guard isInteractionEnabled else { return }
        pressedSegmentIndex = nil
        setHoveredSegment(nil)
    }

    private func clearHoverIfInteractive() {
        if isInteractionEnabled {
            setHoveredSegment(nil)
        }
    }

    private func isPointOnScrollbar(_ windowPoint: CGPoint) -> Bool {
        scrollbarView.hitTest(convert(windowPoint, from: nil)) != nil
    }

    func cancelRevealScroll() {
        scrollAnimator.cancel()
    }

    func updatePreview(
        store: PlaybackCollagePreviewStore,
        reducesMotion: Bool
    ) {
        self.reducesMotion = reducesMotion
        if previewStore !== store {
            previewStore = store
            hasRestoredScrollOffset = false
        }
        updateImage(store.image, segments: store.segments)
        revealPendingSegmentIfReady()
    }

    private func revealPendingSegmentIfReady() {
        guard let store = previewStore,
              let cueID = store.pendingRevealCueID,
              let image
        else {
            return
        }
        let viewportHeight = scrollView.contentView.bounds.height
        let currentOffset = scrollView.contentView.bounds.origin.y
        let result = Self.revealVerticalOffset(
            forCueID: cueID,
            segments: segments,
            imageSize: imageView.frame.size,
            imagePixelWidth: image.width,
            currentOffset: currentOffset,
            viewportHeight: viewportHeight
        )
        guard result.matched else {
            return
        }
        store.pendingRevealCueID = nil
        guard let targetOffset = result.targetOffset,
              abs(targetOffset - currentOffset) > 0.01
        else {
            return
        }
        let duration = PlaybackSubtitleFocusMetrics.resolvedReelTransitionDuration(
            reducesMotion: reducesMotion
        )
        scrollAnimator.retarget(
            from: currentOffset,
            to: targetOffset,
            duration: duration
        )
    }

    static func revealVerticalOffset(
        forCueID cueID: Int64,
        segments: [PlaybackCollagePreviewSegment],
        imageSize: CGSize,
        imagePixelWidth: Int,
        currentOffset: CGFloat,
        viewportHeight: CGFloat
    ) -> (matched: Bool, targetOffset: CGFloat?) {
        guard imagePixelWidth > 0,
              imageSize.width > 0,
              imageSize.height > 0,
              viewportHeight > 0,
              let index = segments.firstIndex(where: { $0.cueIDs.contains(cueID) })
        else {
            return (false, nil)
        }
        let scale = imageSize.width / CGFloat(imagePixelWidth)
        let pixelTop = segments.prefix(index).reduce(0) { $0 + $1.height }
        let padding = verticalContentPadding
        let rowMinY = padding + CGFloat(pixelTop) * scale
        let rowMaxY = rowMinY + CGFloat(segments[index].height) * scale
        let contentHeight = max(viewportHeight, imageSize.height + padding * 2)
        let targetOffset = WorkbenchScrollViewController.verticalOffset(
            rowMinY: rowMinY,
            rowMaxY: rowMaxY,
            alignment: .minimal(edgePadding: padding),
            currentOffset: currentOffset,
            contentHeight: contentHeight,
            viewportHeight: viewportHeight
        )
        return (true, targetOffset)
    }

    private func clampedVerticalScrollOffset(_ offsetY: CGFloat) -> CGFloat {
        let maximumOffset = max(
            0,
            imageDocumentView.frame.height - scrollView.contentView.bounds.height
        )
        return min(max(0, offsetY), maximumOffset)
    }

    private func applyVerticalScrollOffset(_ offsetY: CGFloat) {
        var origin = scrollView.contentView.bounds.origin
        origin.x = 0
        origin.y = clampedVerticalScrollOffset(offsetY)
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func updateImage(
        _ image: CGImage?,
        segments: [PlaybackCollagePreviewSegment] = []
    ) {
        if let currentImage = self.image,
           let image,
           currentImage === image {
            return
        }
        if self.image == nil, image == nil {
            return
        }

        // A new picture ends the hover until the pointer moves again. The size
        // stays continuous: whatever strip of the new picture lies under the
        // pointer starts at the size shown there now and shrinks back.
        let inheritedScale = displayedScaleAtPointer()
        scrollAnimator.cancel()
        removeAllStrips()
        self.image = image
        self.segments = segments
        hoveredSegmentIndex = nil
        pressedSegmentIndex = nil
        imageView.image = image.map {
            NSImage(
                cgImage: $0,
                size: NSSize(width: $0.width, height: $0.height)
            )
        }
        updateImageLayout()

        guard inheritedScale > 1,
              let pointer = lastPointerWindowPoint,
              let index = baseSegmentIndex(atLocalPoint: convert(pointer, from: nil))
        else {
            return
        }
        let strip = makeStrip(for: index)
        strip.setScale(inheritedScale)
        retire(strip)
    }

    private func isPointOccluded(_ windowPoint: CGPoint) -> Bool {
        (window as? CueSeekerWindow)?.interfaceLayers?.isPointOccluded(
            windowPoint,
            on: layerContext.layer,
            sublayer: layerContext.sublayer
        ) ?? false
    }

    private func isPointerOverWindow(_ window: NSWindow) -> Bool {
        window.windowNumber <= 0 || PointerHoverSession.isTopmostWindowOwner(window)
    }

    /// A real pointer movement, from the window's event: the hover goes to
    /// the strip under the pointer, or away when there is none.
    private func pointerMoved(toWindowPoint windowPoint: CGPoint) {
        lastPointerWindowPoint = windowPoint
        guard window?.isWindowChromeDragging != true, isInteractionEnabled else {
            return
        }
        guard let window else {
            setHoveredSegment(nil)
            return
        }
        if PointerHoverSession.pressState(in: window)?.blocksAllHover == true {
            pressedSegmentIndex = nil
            setHoveredSegment(nil)
            return
        }
        let isAccessible = !isPointOccluded(windowPoint)
            && isPointerOverWindow(window)
            && !isPointOnScrollbar(windowPoint)
        if let pressedSegmentIndex {
            let staysInPressed = isAccessible && segmentIndex(atWindowPoint: windowPoint) == pressedSegmentIndex
            setHoveredSegment(staysInPressed ? pressedSegmentIndex : nil)
            return
        }
        guard isAccessible, !PointerHoverSession.hasActiveExternalPress(in: window) else {
            setHoveredSegment(nil)
            return
        }
        setHoveredSegment(segmentIndex(atWindowPoint: windowPoint))
    }

    @objc private func focusDidChange(_ notification: Notification) {
        guard let window else { return }
        if let notificationWindow = notification.object as? NSWindow,
           notificationWindow !== window {
            return
        }
        syncInteractionState(recomputeHoverIfEnabled: false)
        guard isInteractionEnabled, !window.isWindowChromeDragging else { return }
        if !isPointerOverWindow(window) {
            setHoveredSegment(nil)
            return
        }
        guard !AppCursorVisibility.isCursorHidden,
              !PointerHoverScrollState.shared.isHoverSuppressed(in: window)
        else {
            return
        }
        pointerMoved(toWindowPoint: window.mouseLocationOutsideOfEventStream)
    }

    // MARK: Hit testing

    /// The enlarged strip is hit over the whole rectangle it has grown to,
    /// and wins where that overlaps its neighbours.
    private func segmentIndex(atWindowPoint windowPoint: CGPoint) -> Int? {
        segmentIndex(atLocalPoint: convert(windowPoint, from: nil))
    }

    private func segmentIndex(atLocalPoint local: CGPoint) -> Int? {
        guard bounds.contains(local) else {
            return nil
        }
        if let hoveredStrip,
           scaledRect(of: hoveredStrip.index).contains(local) {
            return hoveredStrip.index
        }
        return baseSegmentIndex(atLocalPoint: local)
    }

    private func baseSegmentIndex(atLocalPoint local: CGPoint) -> Int? {
        guard scrollView.frame.contains(local) else {
            return nil
        }
        let point = imageDocumentView.convert(local, from: self)
        guard imageView.frame.contains(point) else {
            return nil
        }
        let scale = segmentScale
        var top = imageView.frame.minY
        for (index, segment) in segments.enumerated() {
            let bottom = top + CGFloat(segment.height) * scale
            if point.y < bottom {
                return index
            }
            top = bottom
        }
        return nil
    }

    // MARK: Geometry

    private var segmentScale: CGFloat {
        guard let image, image.width > 0 else {
            return 0
        }
        return imageView.frame.width / CGFloat(image.width)
    }

    /// The strip's rectangle in the image, in image pixels.
    private func pixelRect(of index: Int) -> CGRect {
        let top = segments.prefix(index).reduce(0) { $0 + $1.height }
        return CGRect(
            x: 0,
            y: top,
            width: image?.width ?? 0,
            height: segments[index].height
        )
    }

    /// The strip's rectangle at rest, in this view's coordinates.
    private func baseRect(of index: Int) -> CGRect {
        let scale = segmentScale
        let pixels = pixelRect(of: index)
        let documentRect = CGRect(
            x: imageView.frame.minX,
            y: imageView.frame.minY + pixels.minY * scale,
            width: imageView.frame.width,
            height: pixels.height * scale
        )
        return imageDocumentView.convert(documentRect, to: self)
    }

    /// How far the strip grows on each side at the hover scale.
    private func growth(of rect: CGRect) -> CGSize {
        let factor = (Self.hoverScale - 1) / 2
        return CGSize(width: rect.width * factor, height: rect.height * factor)
    }

    /// Where the strip may draw: horizontally expanded into the side inset so
    /// the image's edges do not clip it, vertically bounded by this container
    /// so enlarged strips never cross the topbar or footer dividers.
    private func spillRect(of index: Int) -> CGRect {
        let growth = growth(of: baseRect(of: index))
        let clamped = scrollView.frame
            .insetBy(dx: -growth.width, dy: -growth.height)
            .intersection(bounds)
        return clamped.isNull ? .zero : clamped
    }

    /// The strip's rectangle once enlarged, as far as it may draw.
    private func scaledRect(of index: Int) -> CGRect {
        let rect = baseRect(of: index)
        let growth = growth(of: rect)
        return rect.insetBy(dx: -growth.width, dy: -growth.height)
            .intersection(spillRect(of: index))
    }

    // MARK: Strips

    private func setHoveredSegment(_ index: Int?) {
        guard index != hoveredSegmentIndex else {
            return
        }
        hoveredSegmentIndex = index
        if let hoveredStrip {
            self.hoveredStrip = nil
            retire(hoveredStrip)
        }
        guard let index else {
            return
        }
        let strip = takeStrip(for: index)
        hoveredStrip = strip
        animate(strip, toScale: Self.hoverScale)
    }

    /// A strip still shrinking is taken back rather than made again, so the
    /// pointer returning to it grows it from where it is.
    private func takeStrip(for index: Int) -> PlaybackCollagePreviewStrip {
        if let position = retiringStrips.firstIndex(where: { $0.index == index }) {
            return retiringStrips.remove(at: position)
        }
        return makeStrip(for: index)
    }

    private func makeStrip(for index: Int) -> PlaybackCollagePreviewStrip {
        let strip = PlaybackCollagePreviewStrip(index: index)
        strip.content.contents = image?.cropping(to: pixelRect(of: index))
        strip.content.contentsScale = window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 2
        spillView.layer?.addSublayer(strip.clip)
        position(strip)
        return strip
    }

    private func retire(_ strip: PlaybackCollagePreviewStrip) {
        retiringStrips.append(strip)
        animate(strip, toScale: 1) { [weak self, weak strip] in
            guard let self, let strip,
                  let position = self.retiringStrips.firstIndex(where: { $0 === strip })
            else {
                return
            }
            self.retiringStrips.remove(at: position)
            strip.clip.removeFromSuperlayer()
        }
    }

    private func removeAllStrips() {
        for strip in retiringStrips {
            strip.clip.removeFromSuperlayer()
        }
        retiringStrips = []
        hoveredStrip?.clip.removeFromSuperlayer()
        hoveredStrip = nil
    }

    /// The size shown at the pointer right now: the hovered strip's, or that
    /// of a strip still shrinking under it; 1 when nothing is enlarged there.
    private func displayedScaleAtPointer() -> CGFloat {
        if let hoveredStrip {
            return hoveredStrip.displayedScale
        }
        guard let pointer = lastPointerWindowPoint else {
            return 1
        }
        let local = convert(pointer, from: nil)
        return retiringStrips
            .first { baseRect(of: $0.index).contains(local) }?
            .displayedScale ?? 1
    }

    /// Every change of size starts from the size on screen at that moment and
    /// runs at one speed — the hover scale's distance in the hover duration —
    /// so a strip caught mid-way neither jumps nor slows down.
    private func animate(
        _ strip: PlaybackCollagePreviewStrip,
        toScale target: CGFloat,
        completion: (() -> Void)? = nil
    ) {
        let current = strip.displayedScale
        let duration = Self.hoverDuration
            * Double(abs(target - current) / (Self.hoverScale - 1))
        strip.animationGeneration += 1
        let generation = strip.animationGeneration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak strip] in
            guard let strip, strip.animationGeneration == generation else {
                return
            }
            completion?()
        }
        strip.targetScale = target
        strip.content.transform = CATransform3DMakeScale(target, target, 1)
        let animation = CABasicAnimation(keyPath: "transform.scale")
        animation.fromValue = current
        animation.toValue = target
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        strip.content.add(animation, forKey: "scale")
        CATransaction.commit()
    }

    private func position(_ strip: PlaybackCollagePreviewStrip) {
        let spill = spillRect(of: strip.index)
        let localRect = baseRect(of: strip.index).offsetBy(
            dx: -spill.minX,
            dy: -spill.minY
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.clip.frame = spill
        strip.content.bounds = CGRect(origin: .zero, size: localRect.size)
        strip.content.position = CGPoint(x: localRect.midX, y: localRect.midY)
        CATransaction.commit()
    }

    private func positionStrips() {
        guard image != nil else {
            return
        }
        for strip in retiringStrips {
            position(strip)
        }
        if let hoveredStrip {
            position(hoveredStrip)
        }
    }

    private func updateImageLayout() {
        scrollView.tile()
        let viewportSize = scrollView.contentView.bounds.size
        guard viewportSize.width > 0, viewportSize.height > 0 else {
            return
        }

        let imageSize: CGSize
        if let image, image.width > 0, image.height > 0 {
            let width = viewportSize.width
            imageSize = CGSize(
                width: width,
                height: width * CGFloat(image.height) / CGFloat(image.width)
            )
        } else {
            imageSize = .zero
        }

        let verticalPadding = Self.verticalContentPadding
        let paddedContentHeight = imageSize.height > 0
            ? imageSize.height + verticalPadding * 2
            : 0
        imageDocumentView.frame = CGRect(
            origin: .zero,
            size: CGSize(
                width: viewportSize.width,
                height: max(viewportSize.height, paddedContentHeight)
            )
        )
        imageView.frame = CGRect(
            origin: CGPoint(x: 0, y: imageSize.height > 0 ? verticalPadding : 0),
            size: imageSize
        )

        let targetOffsetY: CGFloat
        if !hasRestoredScrollOffset, imageSize.height > 0 {
            hasRestoredScrollOffset = true
            targetOffsetY = previewStore?.scrollOffsetY ?? 0
        } else {
            targetOffsetY = scrollView.contentView.bounds.origin.y
        }
        applyVerticalScrollOffset(targetOffsetY)
        if hasRestoredScrollOffset, imageSize.height > 0 {
            previewStore?.scrollOffsetY = scrollView.contentView.bounds.origin.y
        }
        positionStrips()

        scrollbarView.isPresented = paddedContentHeight > viewportSize.height + 0.5
        scrollbarView.scrollbarMetricsDidChange()
    }

    @objc
    private func scrollBoundsDidChange() {
        if hasRestoredScrollOffset, image != nil {
            previewStore?.scrollOffsetY = clampedVerticalScrollOffset(
                scrollView.contentView.bounds.origin.y
            )
        }
        positionStrips()
        scrollbarView.scrollbarMetricsDidChange()
    }
}

/// One group's strip drawn above the image: a clip the size of the viewport
/// plus the strip's own growth, holding the strip's pixels scaled about
/// their centre.
private final class PlaybackCollagePreviewStrip {
    let index: Int
    let clip = CALayer()
    let content = CALayer()
    var targetScale: CGFloat = 1
    var animationGeneration = 0

    init(index: Int) {
        self.index = index
        clip.masksToBounds = true
        content.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        content.contentsGravity = .resize
        clip.addSublayer(content)
    }

    /// The scale on screen right now, mid-animation included.
    var displayedScale: CGFloat {
        (content.presentation() ?? content).transform.m11
    }

    func setScale(_ scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        targetScale = scale
        content.transform = CATransform3DMakeScale(scale, scale, 1)
        CATransaction.commit()
    }
}

private final class PlaybackCollagePreviewImageDocumentView: NSView {
    override var isFlipped: Bool {
        true
    }
}

/// Hosts the enlarged strips; takes no clicks of its own.
private final class PlaybackCollagePreviewSpillView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
