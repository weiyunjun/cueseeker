import AppKit
import SwiftUI

struct WorkbenchTextAreaInput: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var autofocus: Bool = false
    var isDialogField: Bool = false
    let onFocusChange: (Bool) -> Void
    var onBindContainerView: ((WorkbenchTextAreaContainerView) -> Void)? = nil

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.interfaceLayerContext) private var layerContext

    private var resolvedInterfaceLayer: InterfaceLayer {
        if layerContext.layer.isDialog {
            return layerContext.layer
        }
        return isDialogField ? .dialog : layerContext.layer
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WorkbenchTextAreaContainerView {
        let view = WorkbenchTextAreaContainerView()
        context.coordinator.containerView = view
        view.textView.delegate = context.coordinator
        view.textView.onFirstResponderChange = { [weak coordinator = context.coordinator] in
            coordinator?.setFocus($0)
        }
        view.configure(
            placeholder: placeholder,
            interfaceLayer: resolvedInterfaceLayer,
            isEnabled: isEnabled,
            autofocus: autofocus
        )
        context.coordinator.applyExternalText(text, to: view)
        onBindContainerView?(view)
        return view
    }

    func updateNSView(
        _ nsView: WorkbenchTextAreaContainerView,
        context: Context
    ) {
        context.coordinator.parent = self
        nsView.configure(
            placeholder: placeholder,
            interfaceLayer: resolvedInterfaceLayer,
            isEnabled: isEnabled,
            autofocus: autofocus
        )
        onBindContainerView?(nsView)
        if nsView.shouldApplyExternalText(text) {
            context.coordinator.applyExternalText(text, to: nsView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: WorkbenchTextAreaInput
        weak var containerView: WorkbenchTextAreaContainerView?
        private var isApplyingExternalText = false

        init(parent: WorkbenchTextAreaInput) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalText,
                  let textView = notification.object as? NSTextView
            else {
                return
            }
            containerView?.textDidChange()
            guard !textView.hasMarkedText() else {
                return
            }
            if parent.text != textView.string {
                parent.text = textView.string
                TooltipCenter.shared.hideImmediately(
                    for: (textView.window as? CueSeekerWindow)?.tooltipSurface
                )
            }
        }

        func textView(
            _ textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else {
                return false
            }
            if textView.hasMarkedText() {
                WorkbenchSingleLineInputSupport.discardMarkedText(in: textView)
            }
            return true
        }

        func setFocus(_ isFocused: Bool) {
            parent.onFocusChange(isFocused)
        }

        func applyExternalText(
            _ text: String,
            to containerView: WorkbenchTextAreaContainerView
        ) {
            isApplyingExternalText = true
            containerView.setText(text)
            isApplyingExternalText = false
        }
    }
}

@MainActor
final class WorkbenchTextAreaContainerView: NSView {
    static let contentInset = NSSize(
        width: WorkbenchControlMetrics.redesignFieldPaddingX,
        height: 10
    )

    let textView = WorkbenchTextAreaNativeTextView()
    var interfaceLayer: InterfaceLayer = .workbenchPage {
        didSet {
            textView.interfaceLayer = interfaceLayer
        }
    }

    private enum InitialAutofocusState { case idle, pending, scheduled, done }

    private let scrollView = NSScrollView()
    private let scrollbarView = WorkbenchTextAreaScrollbarView()
    private var isUpdatingDocumentSize = false
    private var initialAutofocusState: InitialAutofocusState = .idle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureViews()
    }

    convenience init() {
        self.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        scrollbarView.frame = bounds
        updateDocumentSize()
        updateScrollbarPresentation()
    }

    override func scrollWheel(with event: NSEvent) {
        guard !scrollbarView.hasVerticalOverflow else { return }
        super.scrollWheel(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleInitialAutofocusIfNeeded()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors(isEnabled: textView.isEditable)
    }

    func configure(
        placeholder: String,
        interfaceLayer: InterfaceLayer,
        isEnabled: Bool,
        autofocus: Bool = false
    ) {
        if self.interfaceLayer != interfaceLayer {
            self.interfaceLayer = interfaceLayer
        }
        if textView.placeholder != placeholder {
            textView.placeholder = placeholder
        }
        if autofocus, initialAutofocusState == .idle {
            initialAutofocusState = .pending
        } else if !autofocus, initialAutofocusState == .pending {
            initialAutofocusState = .idle
        }
        if textView.isEditable != isEnabled || textView.isSelectable != isEnabled {
            if !isEnabled {
                initialAutofocusState = .done
                resignTextViewIfFirstResponder()
            }
            textView.isEditable = isEnabled
            textView.isSelectable = isEnabled
            applyColors(isEnabled: isEnabled)
        }
        if isEnabled {
            scheduleInitialAutofocusIfNeeded()
        }
    }

    func shouldApplyExternalText(_ text: String) -> Bool {
        !textView.hasMarkedText() && textView.string != text
    }

    func setText(_ text: String) {
        let selection = textView.selectedRange()
        textView.string = text
        let textLength = (text as NSString).length
        let clampedLocation = min(max(0, selection.location), textLength)
        let clampedRange = NSRange(
            location: clampedLocation,
            length: min(max(0, selection.length), textLength - clampedLocation)
        )
        textView.setSelectedRange(clampedRange)
        if !(textLength > 0 && clampedRange.location == 0 && clampedRange.length == textLength) {
            textView.scrollRangeToVisible(clampedRange)
        }
        textDidChange()
    }

    func textDidChange() {
        textView.needsDisplay = true
        updateDocumentSize()
        scrollbarView.scrollbarMetricsDidChange()
        updateScrollbarPresentation()
    }

    func focusTextViewIfPossible() {
        guard textView.isEditable,
              let window,
              window.firstResponder !== textView
        else {
            return
        }
        window.makeFirstResponder(textView)
    }

    private func resignTextViewIfFirstResponder() {
        guard isTextViewFirstResponder else {
            return
        }
        if textView.hasMarkedText() {
            WorkbenchSingleLineInputSupport.discardMarkedText(in: textView)
        }
        _ = window?.makeFirstResponder(nil)
        textView.needsDisplay = true
    }

    private func scheduleInitialAutofocusIfNeeded() {
        guard initialAutofocusState == .pending, window != nil, textView.isEditable else {
            return
        }
        initialAutofocusState = .scheduled
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.initialAutofocusState == .scheduled else { return }
                self.initialAutofocusState = .done
                guard let window = self.window,
                      window.isKeyWindow,
                      self.textView.isEditable,
                      !self.isHiddenOrHasHiddenAncestor
                else {
                    return
                }
                self.focusTextViewIfPossible()
            }
        }
    }

    func focusFromAccessibility(selectsAll: Bool) {
        guard textView.isEditable else {
            return
        }
        focusTextViewIfPossible()
        let length = (textView.string as NSString).length
        let targetRange = selectsAll
            ? NSRange(location: 0, length: length)
            : NSRange(location: length, length: 0)
        textView.setSelectedRange(targetRange)
        if !selectsAll {
            textView.scrollRangeToVisible(targetRange)
        }
        textView.needsDisplay = true
    }

    func unfocusFromAccessibility() {
        guard isTextViewFirstResponder else {
            return
        }
        _ = window?.makeFirstResponder(nil)
        textView.needsDisplay = true
    }

    var isTextViewFirstResponder: Bool {
        window?.firstResponder === textView
    }

    func containsWindowPoint(_ windowPoint: NSPoint) -> Bool {
        let localPoint = convert(windowPoint, from: nil)
        return bounds.contains(localPoint)
    }

    private func configureViews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.contentView.postsBoundsChangedNotifications = true

        // Force TextKit 1 before configuring textContainer so the custom 1pt
        // insertion point override runs from the first focus.
        _ = textView.layoutManager
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainerInset = Self.contentInset
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.font = NSFont.systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .regular
        )

        scrollView.documentView = textView
        addSubview(scrollView)

        scrollbarView.scrollView = scrollView
        addSubview(scrollbarView)
        applyColors(isEnabled: true)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollBoundsDidChange),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
    }

    private func applyColors(isEnabled: Bool) {
        let textColor = isEnabled
            ? WorkbenchRedesignColors.NS.textPrimary
            : WorkbenchRedesignColors.NS.textDisabled
        textView.textColor = textColor
        textView.insertionPointColor = isEnabled
            ? WorkbenchRedesignColors.NS.textPrimary
            : WorkbenchRedesignColors.NS.textDisabled
        textView.placeholderColor = isEnabled
            ? WorkbenchRedesignColors.NS.textPlaceholder
            : WorkbenchRedesignColors.NS.textDisabled
        textView.typingAttributes = [
            .font: textView.font as Any,
            .foregroundColor: textColor,
        ]
        textView.needsDisplay = true
    }

    private func updateDocumentSize() {
        guard !isUpdatingDocumentSize else { return }
        let viewportSize = scrollView.contentSize
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }

        isUpdatingDocumentSize = true
        defer { isUpdatingDocumentSize = false }

        let initialHeight = max(viewportSize.height, textView.frame.height)
        textView.setFrameSize(NSSize(
            width: viewportSize.width,
            height: initialHeight
        ))
        if let textContainer = textView.textContainer,
           let layoutManager = textView.layoutManager {
            textContainer.containerSize = NSSize(
                width: max(1, viewportSize.width - 2 * Self.contentInset.width),
                height: CGFloat.greatestFiniteMagnitude
            )
            layoutManager.ensureLayout(for: textContainer)
            let usedHeight = layoutManager.usedRect(for: textContainer).height
            let targetHeight = max(
                viewportSize.height,
                ceil(usedHeight + 2 * Self.contentInset.height)
            )
            textView.setFrameSize(NSSize(
                width: viewportSize.width,
                height: targetHeight
            ))

            let maximumOffset = max(0, targetHeight - viewportSize.height)
            var origin = scrollView.contentView.bounds.origin
            origin.x = 0
            origin.y = min(maximumOffset, max(0, origin.y))
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        scrollbarView.scrollbarMetricsDidChange()
    }

    @objc
    private func scrollBoundsDidChange() {
        scrollbarView.scrollbarMetricsDidChange()
    }

    private func updateScrollbarPresentation() {
        scrollbarView.isPresented = scrollbarView.hasVerticalOverflow
        if scrollbarView.isPresented {
            scrollbarView.scrollbarMetricsDidChange()
        }
    }
}

@MainActor
final class WorkbenchTextAreaNativeTextView: NSTextView {
    var onFirstResponderChange: (Bool) -> Void = { _ in }
    var interfaceLayer: InterfaceLayer = .workbenchPage
    private var isDrawing = false

    var placeholder = "" {
        didSet {
            guard placeholder != oldValue else { return }
            needsDisplay = true
        }
    }

    var placeholderColor = NSColor.placeholderTextColor {
        didSet {
            guard placeholderColor != oldValue else { return }
            needsDisplay = true
        }
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func doCommand(by selector: Selector) {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            if hasMarkedText() {
                WorkbenchSingleLineInputSupport.discardMarkedText(in: self)
            }
            return
        }
        super.doCommand(by: selector)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool {
        false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        AppPointerShape.syncPointerShapeTarget(self)
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1,
           !event.modifierFlags.contains(.shift),
           selectedRange().length > 0 {
            setSelectedRange(NSRange(location: selectedRange().location, length: 0))
        }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {}

    override func menu(for event: NSEvent) -> NSMenu? {
        nil
    }

    override func becomeFirstResponder() -> Bool {
        let didBecomeFirstResponder = super.becomeFirstResponder()
        if didBecomeFirstResponder {
            onFirstResponderChange(true)
        }
        return didBecomeFirstResponder
    }

    override func resignFirstResponder() -> Bool {
        let didResignFirstResponder = super.resignFirstResponder()
        if didResignFirstResponder {
            if selectedRange().length > 0 {
                setSelectedRange(NSRange(location: selectedRange().location, length: 0))
            }
            onFirstResponderChange(false)
        }
        return didResignFirstResponder
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        WorkbenchSingleLineInputSupport.drawThinInsertionPoint(
            in: self,
            rect: rect,
            color: color,
            turnedOn: flag,
            isInsideDraw: isDrawing
        )
    }

    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        super.setNeedsDisplay(
            WorkbenchSingleLineInputSupport.insertionPointInvalidationRect(for: rect),
            avoidAdditionalLayout: flag
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        isDrawing = true
        defer { isDrawing = false }
        super.draw(dirtyRect)
        guard string.isEmpty,
              let font
        else {
            return
        }

        let origin = textContainerOrigin
        let availableWidth = max(
            0,
            bounds.width - origin.x - textContainerInset.width
        )
        (placeholder as NSString).draw(
            in: CGRect(
                x: origin.x,
                y: origin.y,
                width: availableWidth,
                height: max(0, bounds.height - origin.y)
            ),
            withAttributes: [
                .font: font,
                .foregroundColor: placeholderColor,
            ]
        )
    }
}

@MainActor
private final class WorkbenchTextAreaScrollbarView: TableScrollbarOverlayView {
    weak var scrollView: NSScrollView? {
        didSet {
            scrollbarMetricsDidChange()
        }
    }

    var hasVerticalOverflow: Bool {
        currentPresentation()?.vertical != nil
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        visibleAxes = [.vertical]
        bindScrollView(
            { [weak self] in self?.scrollView },
            axes: { [.vertical] }
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
