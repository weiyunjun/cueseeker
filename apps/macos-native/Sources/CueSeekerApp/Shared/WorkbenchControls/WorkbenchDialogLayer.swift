import AppKit
import SwiftUI

/// The dialog layer: Edit Cover, the Excerpt List Editor, Rename, Export to
/// Anki, the Task panel and Confirmation, drawn inside the main window rather
/// than as system sheets. A sheet holds its window's red light and the App's
/// quit, and only a Confirmation may do that — by the App's own rule, not by a
/// sheet.
///
/// Everything the sheet gave a dialog is drawn here instead, as measured from
/// the sheet on macOS 15.5: the veil over the whole window, the dialog centred
/// in it, its corner, edge and shadow, and its motion in and out. The window
/// controls stay above the veil, and the band where the page's top bar lies
/// still moves and zooms the window.
///
/// Only a Confirmation stacks on another dialog. The dialog under it takes a
/// veil of its own, and the page under both stays veiled once, as the nested
/// sheet left it.
///
/// See `docs/human/requirements/20260911-UI-In-Window Dialogs And Only
/// Confirmation Blocks Closing.md`.
struct WorkbenchDialogLayer<Dialogs: View>: View {
    /// The base (level 1) and stacked (level >= 2) open dialogs, bottom first.
    let baseDialogIDs: [AnyHashable]
    let stackedDialogIDs: [AnyHashable]
    /// The height of the page's top bar.
    let topBandHeight: CGFloat
    @ViewBuilder let dialogs: () -> Dialogs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceLayers) private var interfaceLayers
    @State private var previousDialogIDs: [AnyHashable] = []
    @State private var measuredLayerSize: CGSize = .zero
    @State private var isExitTransitionActive = false
    @State private var exitTransitionTask: Task<Void, Never>?

    init(
        baseDialogIDs: [AnyHashable] = [],
        stackedDialogIDs: [AnyHashable] = [],
        topBandHeight: CGFloat,
        @ViewBuilder dialogs: @escaping () -> Dialogs
    ) {
        self.baseDialogIDs = baseDialogIDs
        self.stackedDialogIDs = stackedDialogIDs
        self.topBandHeight = topBandHeight
        self.dialogs = dialogs
    }

    init(
        dialogIDs: [AnyHashable],
        topBandHeight: CGFloat,
        @ViewBuilder dialogs: @escaping () -> Dialogs
    ) {
        self.init(
            baseDialogIDs: dialogIDs,
            stackedDialogIDs: [],
            topBandHeight: topBandHeight,
            dialogs: dialogs
        )
    }

    private func resolvedLayerSize(for needsMeasurement: Bool) -> CGSize {
        guard needsMeasurement else { return .zero }
        if measuredLayerSize.width > 0, measuredLayerSize.height > 0 {
            return measuredLayerSize
        }
        return interfaceLayers?.window?.contentView?.bounds.size
            ?? interfaceLayers?.window?.frame.size
            ?? .zero
    }

    var body: some View {
        let allDialogIDs = baseDialogIDs + stackedDialogIDs
        let hasOpenDialogs = !allDialogIDs.isEmpty
        let needsLayerSize = hasOpenDialogs || !previousDialogIDs.isEmpty || isExitTransitionActive
        let layerSize = resolvedLayerSize(for: needsLayerSize)
        let availableSize = needsLayerSize
            ? CGSize(
                width: max(0, layerSize.width - 2 * WorkbenchControlMetrics.redesignDialogWindowMargin),
                height: max(0, layerSize.height - 2 * WorkbenchControlMetrics.redesignDialogWindowMargin)
            )
            : WorkbenchDialogAvailableSizeKey.defaultValue

        ZStack {
            // Keep the scrim mounted across open/close transitions so toggling
            // `hasOpenDialogs` always crossfades opacity smoothly, and keep it
            // active underneath any stacked macOS file panel or alert.
            WorkbenchRedesignColors.dialogScrim
                .opacity(hasOpenDialogs ? 1 : 0)
                .allowsHitTesting(hasOpenDialogs)
                .accessibilityHidden(true)
                .animation(
                    WorkbenchDialogMotion.scrimAnimation(reducesMotion: reduceMotion),
                    value: hasOpenDialogs
                )
                .zIndex(0)

            if hasOpenDialogs {
                // Moving and zooming the window belong to the window, not to
                // the veil covering the page below. Keeping it separate avoids
                // tearing down or fading the band during scrim transitions.
                TitlebarBackgroundView(
                    backgroundColor: Color.clear
                )
                .frame(height: topBandHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .zIndex(0.5)
            }

            // Isolate the dialog stack animation from scrim transitions
            // while preserving sibling `.zIndex(level)` ordering inside `dialogs()`.
            ZStack {
                dialogs()
            }
            .animation(
                WorkbenchDialogMotion.dialogTransactionAnimation(reducesMotion: reduceMotion),
                value: allDialogIDs
            )
            .zIndex(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if needsLayerSize {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            if measuredLayerSize != proxy.size {
                                measuredLayerSize = proxy.size
                            }
                        }
                        .onChange(of: proxy.size) { size in
                            if measuredLayerSize != size {
                                measuredLayerSize = size
                            }
                        }
                }
            }
        }
        .environment(\.workbenchDialogLayerSize, layerSize)
        .environment(\.workbenchDialogAvailableSize, availableSize)
        // This is where the dialogs are drawn over the page, so this is where
        // `.dialog` and `.stackedDialog` are registered.
        .onAppear {
            previousDialogIDs = allDialogIDs
            interfaceLayers?.setOpen(.dialog, !baseDialogIDs.isEmpty)
            interfaceLayers?.setOpen(.stackedDialog, !stackedDialogIDs.isEmpty)
        }
        .onDisappear {
            exitTransitionTask?.cancel()
            exitTransitionTask = nil
        }
        .onChange(of: allDialogIDs) { newDialogIDs in
            let oldDialogIDs = previousDialogIDs
            previousDialogIDs = newDialogIDs
            if !newDialogIDs.isEmpty {
                exitTransitionTask?.cancel()
                exitTransitionTask = nil
                isExitTransitionActive = false
            } else if !oldDialogIDs.isEmpty {
                exitTransitionTask?.cancel()
                isExitTransitionActive = true
                let settleDuration = reduceMotion
                    ? WorkbenchDialogMotion.reduceMotionDuration
                    : WorkbenchDialogMotion.duration
                exitTransitionTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64((settleDuration + 0.05) * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    isExitTransitionActive = false
                    measuredLayerSize = .zero
                    exitTransitionTask = nil
                }
            }
            let replacedTopSameLayer = !oldDialogIDs.isEmpty
                && newDialogIDs.count == oldDialogIDs.count
                && newDialogIDs.last != oldDialogIDs.last
            if replacedTopSameLayer {
                let targetTopLayer: InterfaceLayer = stackedDialogIDs.isEmpty ? .dialog : .stackedDialog
                WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
                    in: interfaceLayers?.window,
                    onOrAboveLayer: targetTopLayer
                )
            }
            if let lastID = newDialogIDs.last {
                DebugInteractionLatencyProbe.beginDialogOpenIfNeeded(
                    dialogID: String(describing: lastID),
                    trigger: "dialog_layer"
                )
            }
            let baseChanged = !baseDialogIDs.isEmpty != (interfaceLayers?.isOpen(.dialog) ?? false)
            let stackedChanged = !stackedDialogIDs.isEmpty != (interfaceLayers?.isOpen(.stackedDialog) ?? false)
            if !oldDialogIDs.isEmpty,
               !newDialogIDs.isEmpty,
               !baseChanged,
               !stackedChanged,
               newDialogIDs.last != oldDialogIDs.last
            {
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
            }
        }
        .onChange(of: baseDialogIDs.isEmpty) { isEmpty in
            interfaceLayers?.setOpen(.dialog, !isEmpty)
        }
        .onChange(of: stackedDialogIDs.isEmpty) { isEmpty in
            interfaceLayers?.setOpen(.stackedDialog, !isEmpty)
        }
    }
}

private struct WorkbenchDialogLayerSizeKey: EnvironmentKey {
    static let defaultValue = CGSize.zero
}

private struct WorkbenchDialogAvailableSizeKey: EnvironmentKey {
    /// Outside the layer nothing narrows a dialog.
    static let defaultValue = CGSize(width: CGFloat.infinity, height: .infinity)
}

private extension EnvironmentValues {
    var workbenchDialogLayerSize: CGSize {
        get { self[WorkbenchDialogLayerSizeKey.self] }
        set { self[WorkbenchDialogLayerSizeKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// The most a dialog may take: the window less `--spacing-6` on every side.
    var workbenchDialogAvailableSize: CGSize {
        get { self[WorkbenchDialogAvailableSizeKey.self] }
        set { self[WorkbenchDialogAvailableSizeKey.self] = newValue }
    }
}

extension View {
    /// Sizes a dialog to its width tier, narrowed to what the window leaves it.
    func workbenchDialogWidth(_ width: CGFloat) -> some View {
        modifier(WorkbenchDialogWidth(width: width))
    }
}

private struct WorkbenchDialogWidth: ViewModifier {
    let width: CGFloat
    @Environment(\.workbenchDialogAvailableSize) private var availableSize

    func body(content: Content) -> some View {
        content.frame(width: min(width, availableSize.width), alignment: .topLeading)
    }
}

/// A dialog's header, content and footer, top to bottom. When the three would
/// be taller than `maxHeight`, the header and the footer keep their height and
/// the content, a scroll view, gives up the difference: the title and the
/// buttons stay in view and the content scrolls between them. A scroll view
/// asked for no particular height answers with its content's, so a content
/// that fits takes exactly its own height.
struct WorkbenchDialogColumn: Layout {
    let spacing: CGFloat
    let maxHeight: CGFloat

    struct Cache {
        var width: CGFloat?
        var maxHeight: CGFloat?
        var subviewCount: Int = 0
        var heights: [CGFloat] = []
    }

    func makeCache(subviews _: Subviews) -> Cache {
        Cache()
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.width
            ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max()
            ?? 0
        let heights = resolvedHeights(width: width, subviews: subviews, cache: &cache)
        return CGSize(
            width: width,
            height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        var y = bounds.minY
        let heights = resolvedHeights(width: bounds.width, subviews: subviews, cache: &cache)
        for (subview, height) in zip(subviews, heights) {
            subview.place(
                at: CGPoint(x: bounds.minX, y: y),
                proposal: ProposedViewSize(width: bounds.width, height: height)
            )
            y += height + spacing
        }
    }

    private func resolvedHeights(width: CGFloat?, subviews: Subviews, cache: inout Cache) -> [CGFloat] {
        if cache.width == width,
           cache.maxHeight == maxHeight,
           cache.subviewCount == subviews.count,
           cache.heights.count == subviews.count {
            return cache.heights
        }
        var heights = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        if heights.count == 3 {
            heights[1] = max(0, min(heights[1], maxHeight - heights[0] - heights[2] - 2 * spacing))
        } else if heights.count == 2 {
            heights[1] = max(0, min(heights[1], maxHeight - heights[0] - spacing))
        }
        cache.width = width
        cache.maxHeight = maxHeight
        cache.subviewCount = subviews.count
        cache.heights = heights
        return heights
    }
}

private extension View {
    /// Centres a dialog on whole points the way the sheet was centred: its
    /// origin, counted from the window's bottom-left, rounded to the nearest
    /// point with halves going up.
    func workbenchDialogCentred(in layer: CGSize) -> some View {
        alignmentGuide(HorizontalAlignment.center) { dialog in
            layer.width / 2 - (((layer.width - dialog.width) / 2).rounded(.toNearestOrAwayFromZero))
        }
        .alignmentGuide(VerticalAlignment.center) { dialog in
            let bottom = ((layer.height - dialog.height) / 2).rounded(.toNearestOrAwayFromZero)
            return layer.height / 2 - (layer.height - dialog.height - bottom)
        }
    }
}

extension View {
    /// Places a dialog in the dialog layer, `level` above the veil. Only
    /// level >= 2 dialogs (Confirmation and Task Info) stack on another
    /// dialog. A covered dialog is veiled and takes no input.
    func workbenchDialog(level: Double = 1) -> some View {
        modifier(WorkbenchDialogChrome(level: level))
            .transition(.workbenchDialog)
            // A view on its way out loses its place in the stack unless it
            // carries one: the veil would cover a closing dialog, and a closing
            // Confirmation would drop under the Task panel.
            .zIndex(level)
    }
}

/// The corner, edge and shadow the system sheet drew around a dialog. The
/// dialogs draw their own background, and some their own border; the sheet
/// clipped them to its corner, kept a hairline just outside that corner, lit
/// the edge just inside it in dark, and cast the shadow.
private struct WorkbenchDialogChrome: ViewModifier {
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.workbenchDialogLayerSize) private var layerSize

    private var dialogLayer: InterfaceLayer {
        level >= 2 ? .stackedDialog : .dialog
    }

    private var isCovered: Bool {
        layerContext.coveredLayers.contains(dialogLayer)
            || (interfaceLayers?.isCovered(dialogLayer) ?? false)
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignDialogCornerRadius,
            style: .circular
        )
        let isCovered = self.isCovered

        WorkbenchDialogFrame {
            content
                // A dialog owns its own layer; its own controls must not read
                // the freeze it put on the layers below.
                .interfaceLayer(dialogLayer)
        }
        .allowsHitTesting(!isCovered)
            // What shows of the sheet itself where its whole points outgrow
            // the dialog.
            .background(WorkbenchRedesignColors.bgDialog)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(WorkbenchRedesignColors.dialogEdgeHighlight, lineWidth: 1)
            )
            .overlay(
                shape
                    .fill(WorkbenchRedesignColors.dialogScrim)
                    .opacity(isCovered ? 1 : 0)
                    .allowsHitTesting(isCovered)
                    .animation(
                        WorkbenchDialogMotion.scrimAnimation(reducesMotion: reduceMotion),
                        value: isCovered
                    )
            )
            // One device pixel wide, left showing strictly outside the circular
            // dialog shape so it never overlaps translucent layers behind it.
            .background(
                shape
                    .inset(by: -1 / displayScale)
                    .fill(WorkbenchRedesignColors.dialogOutline)
                    .clipShape(
                        WorkbenchExteriorClipShape(
                            cornerRadius: WorkbenchControlMetrics.redesignDialogCornerRadius,
                            outset: 1 / displayScale + 1,
                            cornerStyle: .circular
                        ),
                        style: FillStyle(eoFill: true)
                    )
            )
            .shadowToken(
                WorkbenchRedesignColors.shadowDialog,
                cornerRadius: WorkbenchControlMetrics.redesignDialogCornerRadius
            )
            // Keep one persistent offscreen compositing group across rest and
            // transition frames so finishing an enter transition never switches
            // composition paths and flashes.
            .compositingGroup()
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            noteSize(proxy.size, isCovered: isCovered)
                        }
                        .onChange(of: proxy.size) { size in
                            noteSize(size, isCovered: isCovered)
                        }
                        .onChange(of: isCovered) { isCovered in
                            noteSize(proxy.size, isCovered: isCovered)
                        }
                }
            )
            .workbenchDialogCentred(in: layerSize)
    }

    /// The window keeps the keyboard inside the top dialog, which it finds
    /// from this size: every dialog is centred in the window.
    private func noteSize(_ size: CGSize, isCovered: Bool) {
        guard !isCovered else {
            return
        }
        interfaceLayers?.topDialogSize = size
    }
}

/// A dialog at its own size, rounded up to whole points with the dialog centred
/// in it, which is the size the sheet window took.
private struct WorkbenchDialogFrame: Layout {
    func sizeThatFits(proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: .unspecified
        )
    }
}

/// Tokenized macOS dialog motion and backdrop scrim curves (`Dialog Motion` tokens).
/// Dialogs translate and fade on GPU-backed transitions matching native sheets,
/// falling back to pure opacity fade when Reduce Motion is active.
enum WorkbenchDialogMotion {
    /// --duration-dialog-motion
    static let duration = 0.27
    /// --duration-dialog-fade-in
    static let fadeInDuration = 0.12
    /// --duration-dialog-fade-out
    static let fadeOutDuration = 0.22
    /// --duration-dialog-reduce-motion
    static let reduceMotionDuration = 0.18
    /// --distance-dialog-motion: how far above its place a dialog enters from
    /// and leaves to.
    static let distance: CGFloat = 34
    /// --easing-dialog-enter
    static let enterEasing = UnitBezier(x1: 0.4, y1: 0.2, x2: 0.58, y2: 1)
    /// --easing-dialog-exit
    static let exitEasing = UnitBezier(x1: 0.42, y1: 0, x2: 0.58, y2: 1)
    /// --easing-dialog-fade-in
    static let fadeInEasing = UnitBezier(x1: 0, y1: 0, x2: 0.58, y2: 1)
    /// --easing-dialog-fade-out
    static let fadeOutEasing = UnitBezier(x1: 0.42, y1: 0, x2: 0.58, y2: 1)
    /// --easing-dialog-scrim
    static let scrimEasing = UnitBezier(x1: 0.42, y1: 0, x2: 0.58, y2: 1)
    /// Alias for callers referencing the primary dialog enter curve.
    static let easing = enterEasing

    struct TransitionFrame: Equatable {
        let opacity: Double
        let offsetY: CGFloat
    }

    static var reduceMotionAnimation: Animation {
        .easeInOut(duration: reduceMotionDuration)
    }

    static func scrimAnimation(reducesMotion: Bool) -> Animation {
        reducesMotion ? reduceMotionAnimation : scrimEasing.animation(duration: duration)
    }

    static func dialogTransactionAnimation(reducesMotion: Bool) -> Animation {
        reducesMotion ? reduceMotionAnimation : .linear(duration: duration)
    }

    static var animation: Animation {
        dialogTransactionAnimation(reducesMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Computes the synchronized container opacity and vertical offset for a
    /// single linear transition `progress` (`0 -> 1` on enter, `1 -> 0` on exit).
    static func transitionFrame(
        progress: Double,
        isEntering: Bool,
        reducesMotion: Bool
    ) -> TransitionFrame {
        let clampedProgress = min(1, max(0, progress))
        guard !reducesMotion else {
            return TransitionFrame(opacity: clampedProgress, offsetY: 0)
        }

        if isEntering {
            let fadeProgress = min(1, clampedProgress * duration / fadeInDuration)
            return TransitionFrame(
                opacity: fadeInEasing.value(at: fadeProgress),
                offsetY: -distance * (1 - enterEasing.value(at: clampedProgress))
            )
        }

        let elapsed = 1 - clampedProgress
        let fadeProgress = min(1, elapsed * duration / fadeOutDuration)
        return TransitionFrame(
            opacity: 1 - fadeOutEasing.value(at: fadeProgress),
            offsetY: -distance * exitEasing.value(at: elapsed)
        )
    }
}

/// A CSS `cubic-bezier` timing curve.
struct UnitBezier: Equatable {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double

    func animation(duration: TimeInterval) -> Animation {
        .timingCurve(x1, y1, x2, y2, duration: duration)
    }

    /// The curve's progress at `time`, both from 0 to 1.
    func value(at time: Double) -> Double {
        guard time > 0 else {
            return 0
        }
        guard time < 1 else {
            return 1
        }
        // The curve only moves forward in time, so halving finds the point.
        var lower = 0.0
        var upper = 1.0
        for _ in 0..<24 {
            let middle = (lower + upper) / 2
            if Self.sample(middle, x1, x2) < time {
                lower = middle
            } else {
                upper = middle
            }
        }
        return Self.sample((lower + upper) / 2, y1, y2)
    }

    private static func sample(_ s: Double, _ p1: Double, _ p2: Double) -> Double {
        let inverse = 1 - s
        return 3 * inverse * inverse * s * p1 + 3 * inverse * s * s * p2 + s * s * s
    }
}

extension AnyTransition {
    static var workbenchDialog: AnyTransition {
        workbenchDialog(reducesMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    static func workbenchDialog(reducesMotion: Bool) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: WorkbenchDialogMotionEffect(
                    progress: 0,
                    isEntering: true,
                    reducesMotion: reducesMotion
                ),
                identity: WorkbenchDialogMotionEffect(
                    progress: 1,
                    isEntering: true,
                    reducesMotion: reducesMotion
                )
            ),
            removal: .modifier(
                active: WorkbenchDialogMotionEffect(
                    progress: 0,
                    isEntering: false,
                    reducesMotion: reducesMotion
                ),
                identity: WorkbenchDialogMotionEffect(
                    progress: 1,
                    isEntering: false,
                    reducesMotion: reducesMotion
                )
            )
        )
    }
}

private struct WorkbenchDialogMotionEffect: ViewModifier, Animatable {
    /// 0 is off its place and transparent, 1 is in place.
    var progress: Double
    let isEntering: Bool
    let reducesMotion: Bool
    @Environment(\.accessibilityReduceMotion) private var environmentReduceMotion

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let _ = DebugInteractionLatencyProbe.recordDialogAnimationFrame(
            progress: CGFloat(progress),
            isEntering: isEntering
        )
        let frame = WorkbenchDialogMotion.transitionFrame(
            progress: progress,
            isEntering: isEntering,
            reducesMotion: reducesMotion || environmentReduceMotion
        )
        content
            .opacity(frame.opacity)
            .offset(y: frame.offsetY)
    }
}
