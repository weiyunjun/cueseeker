import AppKit
import CoreGraphics
import QuartzCore
import SwiftUI

struct PlaybackCollagePreviewPane: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    // Covered by the Command Panel, or under an open menu, the preview keeps
    // its hover where it is and takes no click.
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @ObservedObject var store: PlaybackCollagePreviewStore
    var isEmpty: Bool = false
    /// A click on a group's strip, with the reel ordinal of the first cue of
    /// the group drawn there.
    var onJumpToCue: (Int) -> Void = { _ in }

    var body: some View {
        ZStack {
            PlaybackCollagePreviewImageScrollView(
                image: store.image,
                segments: store.segments,
                isInteractionEnabled: !layerContext.isFrozen && !isEmpty,
                interfaceLayers: interfaceLayers,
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
                .accessibilityIdentifier("playback-collage-preview-empty")
            }
        }
        .padding(PlaybackSubtitleFocusMetrics.contentInset)
    }
}

struct PlaybackCollagePreviewImageScrollView: NSViewRepresentable {
    let image: CGImage?
    let segments: [PlaybackCollagePreviewSegment]
    let isInteractionEnabled: Bool
    var interfaceLayers: InterfaceLayerRegistry? = nil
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

    private func configure(_ view: PlaybackCollagePreviewScrollContainerView) {
        view.isInteractionEnabled = isInteractionEnabled
        view.interfaceLayers = interfaceLayers
        view.layerContext = layerContext
        view.onJumpToCue = onJumpToCue
        view.updateImage(image, segments: segments)
    }
}

final class PlaybackCollagePreviewScrollContainerView: NSView {
    private static let hoverScale = WorkbenchControlMetrics.redesignCollageGroupHoverScale
    private static let hoverDuration = WorkbenchControlMetrics.redesignCollageGroupHoverDuration

    private let scrollView = NSScrollView()
    private let imageDocumentView = PlaybackCollagePreviewImageDocumentView()
    private let imageView = PlaybackCollagePreviewImageView()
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
    private weak var activePressWindow: NSWindow?
    private var lastPointerWindowPoint: CGPoint?
    /// The strip under the pointer, growing or grown.
    private var hoveredStrip: PlaybackCollagePreviewStrip?
    /// Strips shrinking back to their place; gone once they arrive.
    private var retiringStrips: [PlaybackCollagePreviewStrip] = []
    nonisolated(unsafe) private var pointerMonitor: Any?

    weak var interfaceLayers: InterfaceLayerRegistry?
    var layerContext = InterfaceLayerContext(layer: .playbackOverlay)
    var isInteractionEnabled = true {
        didSet {
            scrollbarView.isInteractionFrozen = !isInteractionEnabled
            if !isInteractionEnabled {
                pressedSegmentIndex = nil
            }
        }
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
        scrollbarView.isInteractionFrozen = !isInteractionEnabled
        scrollbarView.bindScrollView(
            { [weak self] in self?.scrollView },
            axes: { [.vertical] }
        )
        addSubview(scrollView)
        addSubview(spillView)
        addSubview(scrollbarView)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollBoundsDidChange),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        for name in [
            NSApplication.didBecomeActiveNotification,
            NSWindow.didBecomeKeyNotification,
            .cueSeekerScrollDebounceSettled,
        ] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(focusDidChange(_:)),
                name: name,
                object: nil
            )
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(hoverDidSuppress(_:)),
            name: .cueSeekerHoverSuppressed,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(mousePressDidEnd(_:)),
            name: .cueSeekerMousePressEnded,
            object: nil
        )
        for name in [
            NSApplication.didResignActiveNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification,
        ] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowOrAppDidResign(_:)),
                name: name,
                object: nil
            )
        }
    }

    @objc private func hoverDidSuppress(_ notification: Notification) {
        let clearsFrozenHover =
            (notification.userInfo?["clearsFrozenHover"] as? Bool) == true
        let isFrozen = interfaceLayers?.isFrozen(layerContext.layer) ?? !isInteractionEnabled
        guard clearsFrozenHover || !isFrozen else {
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
        activePressWindow = nil
        if clearsHover, isInteractionEnabled {
            setHoveredSegment(nil)
        }
    }

    @objc private func windowOrAppDidResign(_ notification: Notification) {
        if let notificationWindow = notification.object as? NSWindow,
           let window,
           notificationWindow !== window
        {
            return
        }
        guard pressedSegmentIndex != nil else {
            return
        }
        pressedSegmentIndex = nil
        activePressWindow = nil
        if isInteractionEnabled {
            setHoveredSegment(nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let pointerMonitor {
            NSEvent.removeMonitor(pointerMonitor)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if let window, !isPointerOverWindow(window) {
            if isInteractionEnabled {
                setHoveredSegment(nil)
            }
            return
        }
        guard !PointerHoverScrollState.shared.isHoverSuppressed else {
            return
        }
        pointerMoved(toWindowPoint: event.locationInWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            removePointerMonitor()
            if pressedSegmentIndex != nil {
                let oldWindow = activePressWindow
                pressedSegmentIndex = nil
                activePressWindow = nil
                if let oldWindow {
                    PointerHoverSession.endPressIfNeeded(in: oldWindow, clearsHover: true)
                }
                if isInteractionEnabled {
                    setHoveredSegment(nil)
                }
            }
        } else {
            installPointerMonitorIfNeeded()
        }
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        spillView.frame = bounds
        scrollbarView.frame = bounds
        updateImageLayout()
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
        guard let layers = interfaceLayers ?? (window as? CueSeekerWindow)?.interfaceLayers else {
            return false
        }
        return layers.isPointOccluded(
            windowPoint,
            on: layerContext.layer,
            sublayer: layerContext.sublayer
        )
    }

    private func isPointerOverWindow(_ window: NSWindow) -> Bool {
        window.windowNumber <= 0
            || NSWindow.windowNumber(
                at: NSEvent.mouseLocation,
                belowWindowWithWindowNumber: 0
            ) == window.windowNumber
    }

    /// A real pointer movement, from the window's event: the hover goes to
    /// the strip under the pointer, or away when there is none.
    func pointerMoved(toWindowPoint windowPoint: CGPoint) {
        lastPointerWindowPoint = windowPoint
        guard isInteractionEnabled else {
            return
        }
        guard let window else {
            setHoveredSegment(nil)
            return
        }
        if (NSEvent.pressedMouseButtons & ~1) != 0
            || PointerHoverSession.pressState(in: window)?.blocksAllHover == true
        {
            pressedSegmentIndex = nil
            activePressWindow = nil
            setHoveredSegment(nil)
            return
        }
        let isAccessible = !isPointOccluded(windowPoint) && isPointerOverWindow(window)
        if let pressedSegmentIndex {
            guard isAccessible,
                  segmentIndex(atWindowPoint: windowPoint) == pressedSegmentIndex
            else {
                setHoveredSegment(nil)
                return
            }
            setHoveredSegment(pressedSegmentIndex)
            return
        }
        if (NSEvent.pressedMouseButtons & 0b111) != 0
            || PointerHoverSession.hasActivePress(in: window)
        {
            setHoveredSegment(nil)
            return
        }
        guard isAccessible else {
            setHoveredSegment(nil)
            return
        }
        setHoveredSegment(segmentIndex(atWindowPoint: windowPoint))
    }

    func press(atWindowPoint windowPoint: CGPoint) {
        pressedSegmentIndex = isInteractionEnabled
            ? segmentIndex(atWindowPoint: windowPoint)
            : nil
    }

    /// The action is on release, inside the strip the press began on. The
    /// hover follows the click as it would any pointer hit, and the target is
    /// read from the segments of the picture on screen right now.
    func release(atWindowPoint windowPoint: CGPoint) {
        let pressed = pressedSegmentIndex
        pressedSegmentIndex = nil
        guard isInteractionEnabled else {
            return
        }
        guard let window else {
            setHoveredSegment(nil)
            return
        }
        let isAccessible = !isPointOccluded(windowPoint) && isPointerOverWindow(window)
        let canEvaluateHover = isAccessible
            && !PointerHoverScrollState.shared.isHoverSuppressed
            && !AppCursorVisibility.isCursorHidden
            && (NSEvent.pressedMouseButtons & 0b111) == 0
        let hitIndex = (
            isAccessible
                && scrollbarView.hitTest(convert(windowPoint, from: nil)) == nil
        ) ? segmentIndex(atWindowPoint: windowPoint) : nil

        if let hitIndex, hitIndex == pressed {
            if canEvaluateHover {
                setHoveredSegment(hitIndex)
            }
            onJumpToCue(segments[hitIndex].firstCueOrdinal)
            return
        }
        if canEvaluateHover,
           scrollbarView.hitTest(convert(windowPoint, from: nil)) == nil
        {
            setHoveredSegment(hitIndex)
        } else {
            setHoveredSegment(nil)
        }
    }

    private func installPointerMonitorIfNeeded() {
        guard pointerMonitor == nil else {
            return
        }
        // One monitor answers every pointer event from the event's own
        // location, so an enlarged strip is hit wherever it has grown to —
        // past the container's edge included, where view hit testing would
        // never reach — and a synthesized move drives it too. A click that
        // lands on a strip is the preview's and goes no further.
        pointerMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [
                .mouseMoved,
                .leftMouseDragged,
                .leftMouseDown,
                .leftMouseUp,
                .rightMouseDown,
                .otherMouseDown,
            ]
        ) { [weak self] event in
            var consumed = false
            MainActor.assumeIsolated {
                guard let self, let window = self.window else {
                    return
                }
                if event.window !== window {
                    if event.type == .leftMouseUp, self.pressedSegmentIndex != nil {
                        self.pressedSegmentIndex = nil
                        self.activePressWindow = nil
                        if self.isInteractionEnabled {
                            self.setHoveredSegment(nil)
                        }
                        if (NSEvent.pressedMouseButtons & 0b111) == 0 {
                            PointerHoverSession.endPressIfNeeded(in: window, clearsHover: false)
                            PointerHoverScrollState.shared.syncAfterMouseButtonReleased(
                                atScreenLocation: NSEvent.mouseLocation
                            )
                        }
                    } else if event.type == .leftMouseDragged, self.pressedSegmentIndex != nil {
                        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
                        self.pointerMoved(toWindowPoint: windowPoint)
                    }
                    return
                }
                consumed = self.handlePointerEvent(
                    type: event.type,
                    atWindowPoint: event.locationInWindow,
                    in: window
                )
            }
            return consumed ? nil : event
        }
    }

    @objc private func focusDidChange(_ notification: Notification) {
        guard let window else {
            return
        }
        if let notificationWindow = notification.object as? NSWindow,
           notificationWindow !== window {
            return
        }
        let isOverWindow = isPointerOverWindow(window)
        guard isInteractionEnabled,
              !AppCursorVisibility.isCursorHidden,
              !PointerHoverScrollState.shared.isHoverSuppressed,
              isOverWindow
        else {
            if isInteractionEnabled, !isOverWindow {
                setHoveredSegment(nil)
            }
            return
        }
        pointerMoved(toWindowPoint: window.mouseLocationOutsideOfEventStream)
    }

    /// Returns whether the event was the preview's to keep.
    private func handlePointerEvent(
        type: NSEvent.EventType,
        atWindowPoint point: CGPoint,
        in window: NSWindow
    ) -> Bool {
        switch type {
        case .leftMouseDown:
            guard isInteractionEnabled, !isPointOccluded(point) else {
                return false
            }
            guard (NSEvent.pressedMouseButtons & ~1) == 0,
                  scrollbarView.hitTest(convert(point, from: nil)) == nil,
                  segmentIndex(atWindowPoint: point) != nil
            else {
                setHoveredSegment(nil)
                return false
            }
            press(atWindowPoint: point)
            let shouldConsume = NSApp.isActive && window.isKeyWindow
            if shouldConsume {
                WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
                activePressWindow = window
                PointerHoverSession.beginPress(in: window, atWindowPoint: point, buttonMask: 1)
            }
            return shouldConsume
        case .leftMouseUp:
            guard pressedSegmentIndex != nil else {
                return false
            }
            release(atWindowPoint: point)
            activePressWindow = nil
            if (NSEvent.pressedMouseButtons & 0b111) == 0 {
                PointerHoverSession.endPressIfNeeded(in: window, clearsHover: false)
                PointerHoverScrollState.shared.syncAfterMouseButtonReleased(
                    atScreenLocation: NSEvent.mouseLocation
                )
            }
            return true
        case .rightMouseDown, .otherMouseDown:
            if isInteractionEnabled {
                pressedSegmentIndex = nil
                activePressWindow = nil
                setHoveredSegment(nil)
            }
            return false
        case .leftMouseDragged:
            if pressedSegmentIndex == nil {
                if isInteractionEnabled {
                    setHoveredSegment(nil)
                }
                return false
            }
            pointerMoved(toWindowPoint: point)
            return false
        default:
            guard !PointerHoverScrollState.shared.isHoverSuppressed else {
                return false
            }
            pointerMoved(toWindowPoint: point)
            return false
        }
    }

    private func removePointerMonitor() {
        guard let pointerMonitor else {
            return
        }
        NSEvent.removeMonitor(pointerMonitor)
        self.pointerMonitor = nil
    }

    // MARK: Hit testing

    /// The enlarged strip is hit over the whole rectangle it has grown to,
    /// and wins where that overlaps its neighbours.
    private func segmentIndex(atWindowPoint windowPoint: CGPoint) -> Int? {
        let local = convert(windowPoint, from: nil)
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
        var top: CGFloat = 0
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
            x: 0,
            y: pixels.minY * scale,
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

    /// Where the strip may draw: the viewport plus its own growth, so the
    /// image's edges do not clip it, yet nothing scrolled out of view shows.
    private func spillRect(of index: Int) -> CGRect {
        let growth = growth(of: baseRect(of: index))
        return scrollView.frame.insetBy(dx: -growth.width, dy: -growth.height)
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
        let rect = baseRect(of: strip.index)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.clip.frame = spill
        strip.content.frame = rect.offsetBy(dx: -spill.minX, dy: -spill.minY)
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

        imageDocumentView.frame = CGRect(
            origin: .zero,
            size: CGSize(
                width: viewportSize.width,
                height: max(viewportSize.height, imageSize.height)
            )
        )
        imageView.frame = CGRect(origin: .zero, size: imageSize)

        let maximumOffset = max(
            0,
            imageDocumentView.frame.height - viewportSize.height
        )
        var origin = scrollView.contentView.bounds.origin
        origin.x = 0
        origin.y = min(max(0, origin.y), maximumOffset)
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        positionStrips()

        scrollbarView.isPresented = imageSize.height > viewportSize.height + 0.5
        scrollbarView.scrollbarMetricsDidChange()
    }

    @objc
    private func scrollBoundsDidChange() {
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

private final class PlaybackCollagePreviewImageView: NSImageView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

private final class PlaybackCollagePreviewImageDocumentView: NSView {
    override var isFlipped: Bool {
        true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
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
