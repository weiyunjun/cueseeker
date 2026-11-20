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
                isEmpty: isEmpty,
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
                .padding(PlaybackSubtitleFocusMetrics.contentInset)
                .accessibilityIdentifier("playback-collage-preview-empty")
            }
        }
    }
}

struct PlaybackCollagePreviewImageScrollView: NSViewRepresentable {
    let image: CGImage?
    let segments: [PlaybackCollagePreviewSegment]
    let isEmpty: Bool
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
        view.isEmpty = isEmpty
        view.interfaceLayers = interfaceLayers
        view.layerContext = layerContext
        view.isInteractionEnabled = isInteractionEnabled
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
    private var lastPointerWindowPoint: CGPoint?
    private var isForwardingScrollWheel = false
    /// The strip under the pointer, growing or grown.
    private var hoveredStrip: PlaybackCollagePreviewStrip?
    /// Strips shrinking back to their place; gone once they arrive.
    private var retiringStrips: [PlaybackCollagePreviewStrip] = []

    weak var interfaceLayers: InterfaceLayerRegistry?
    var layerContext = InterfaceLayerContext(layer: .playbackOverlay)
    var isEmpty = false
    private var effectiveIsInteractionEnabled: Bool {
        guard !isEmpty else { return false }
        if let interfaceLayers {
            return !interfaceLayers.isFrozen(layerContext.layer)
        }
        return isInteractionEnabled
    }
    var isInteractionEnabled = true {
        didSet {
            let enabled = effectiveIsInteractionEnabled
            scrollbarView.isInteractionFrozen = !enabled
            if !enabled {
                pressedSegmentIndex = nil
            } else if oldValue != isInteractionEnabled,
                      let window,
                      !PointerHoverScrollState.shared.isHoverSuppressed,
                      !AppCursorVisibility.isCursorHidden
            {
                pointerMoved(toWindowPoint: window.mouseLocationOutsideOfEventStream)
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
    }

    @objc private func hoverDidSuppress(_ notification: Notification) {
        let clearsFrozenHover =
            (notification.userInfo?["clearsFrozenHover"] as? Bool) == true
        guard clearsFrozenHover || effectiveIsInteractionEnabled else {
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
        if clearsHover, effectiveIsInteractionEnabled {
            setHoveredSegment(nil)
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
            if effectiveIsInteractionEnabled {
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
            pressedSegmentIndex = nil
            if effectiveIsInteractionEnabled {
                setHoveredSegment(nil)
            }
        }
    }

    override func layout() {
        super.layout()
        let inset = PlaybackSubtitleFocusMetrics.contentInset
        let contentFrame = bounds.insetBy(dx: inset, dy: inset)
        let normalizedFrame = CGRect(
            x: contentFrame.minX,
            y: contentFrame.minY,
            width: max(0, contentFrame.width),
            height: max(0, contentFrame.height)
        )
        scrollView.frame = normalizedFrame
        spillView.frame = bounds
        scrollbarView.frame = normalizedFrame
        updateImageLayout()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        let windowPoint = superview?.convert(point, to: nil) ?? convert(local, to: nil)
        guard bounds.contains(local),
              !isHidden,
              effectiveIsInteractionEnabled,
              !isPointOccluded(windowPoint)
        else {
            return nil
        }
        if let scrollbarHit = scrollbarView.hitTest(local) {
            return scrollbarHit
        }
        if segmentIndex(atLocalPoint: local) != nil {
            return self
        }
        return nil
    }

    override func scrollWheel(with event: NSEvent) {
        guard effectiveIsInteractionEnabled, !isForwardingScrollWheel else {
            super.scrollWheel(with: event)
            return
        }
        isForwardingScrollWheel = true
        scrollView.scrollWheel(with: event)
        isForwardingScrollWheel = false
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard !PointerHoverScrollState.shared.isHoverSuppressed else {
            return
        }
        pointerMoved(toWindowPoint: event.locationInWindow)
    }

    override func mouseDown(with event: NSEvent) {
        guard effectiveIsInteractionEnabled,
              let window,
              !isPointOccluded(event.locationInWindow),
              PointerHoverSession.pressState(in: window)?.blocksAllHover != true,
              scrollbarView.hitTest(convert(event.locationInWindow, from: nil)) == nil,
              segmentIndex(atWindowPoint: event.locationInWindow) != nil
        else {
            if effectiveIsInteractionEnabled {
                setHoveredSegment(nil)
            }
            super.mouseDown(with: event)
            return
        }
        press(atWindowPoint: event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressedSegmentIndex != nil else {
            if effectiveIsInteractionEnabled {
                setHoveredSegment(nil)
            }
            super.mouseDragged(with: event)
            return
        }
        pointerMoved(toWindowPoint: event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressedSegmentIndex != nil else {
            super.mouseUp(with: event)
            return
        }
        release(atWindowPoint: event.locationInWindow)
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
        guard effectiveIsInteractionEnabled else { return }
        pressedSegmentIndex = nil
        setHoveredSegment(nil)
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
        guard effectiveIsInteractionEnabled else {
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
            && scrollbarView.hitTest(convert(windowPoint, from: nil)) == nil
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
        if PointerHoverSession.hasActiveExternalPress(in: window) {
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
        pressedSegmentIndex = effectiveIsInteractionEnabled
            ? segmentIndex(atWindowPoint: windowPoint)
            : nil
    }

    /// The action is on release, inside the strip the press began on. The
    /// hover follows the click as it would any pointer hit, and the target is
    /// read from the segments of the picture on screen right now.
    func release(atWindowPoint windowPoint: CGPoint) {
        let pressed = pressedSegmentIndex
        pressedSegmentIndex = nil
        guard effectiveIsInteractionEnabled else {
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
            && !PointerHoverSession.hasActiveExternalPress(in: window)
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

    @objc private func focusDidChange(_ notification: Notification) {
        guard let window else {
            return
        }
        if let notificationWindow = notification.object as? NSWindow,
           notificationWindow !== window {
            return
        }
        let isOverWindow = isPointerOverWindow(window)
        guard effectiveIsInteractionEnabled,
              !AppCursorVisibility.isCursorHidden,
              !PointerHoverScrollState.shared.isHoverSuppressed,
              isOverWindow
        else {
            if effectiveIsInteractionEnabled, !isOverWindow {
                setHoveredSegment(nil)
            }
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
