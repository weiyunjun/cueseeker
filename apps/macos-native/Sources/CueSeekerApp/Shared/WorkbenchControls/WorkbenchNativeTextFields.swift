import AppKit
import SwiftUI

private enum WorkbenchTextFieldFontMetrics {
    private static let layoutManager = NSLayoutManager()

    static func defaultLineHeight(for font: NSFont) -> CGFloat {
        layoutManager.defaultLineHeight(for: font)
    }
}

@MainActor
protocol WorkbenchAccessibilityTextInputHost: AnyObject {
    var window: NSWindow? { get }
    var isAccessibilityTextInputFocused: Bool { get }
    func focusFromAccessibility()
    func unfocusFromAccessibility()
}

@MainActor
final class WorkbenchSingleLineFieldReference {
    weak var field: (any WorkbenchManagedSingleLineTextField)? {
        didSet { syncLink() }
    }
    weak var overlay: WorkbenchSingleLineContainerOverlayView? {
        didSet { syncLink() }
    }

    private func syncLink() {
        overlay?.textField = field
        field?.containerOverlay = overlay
    }
}

@MainActor
protocol WorkbenchSingleLineEditableCell: NSTextFieldCell {
    var selectsAllOnEditSessionStart: Bool { get set }
}

extension WorkbenchSingleLineEditableCell {
    func configureSingleLineCellDefaults() {
        isEditable = true
        isSelectable = true
        isBordered = false
        drawsBackground = false
        usesSingleLineMode = true
        wraps = false
        isScrollable = true
    }

    func resolvedSelectionRange(start: Int, length: Int) -> (start: Int, length: Int) {
        selectsAllOnEditSessionStart ? (start, length) : (0, 0)
    }
}

struct WorkbenchSingleLineAppearanceSignature: Equatable {
    let placeholder: String
    let placeholderCGColor: CGColor
    let placeholderAlignment: NSTextAlignment
    let textCGColor: CGColor
    let font: NSFont
    let accessibilityLabel: String
    let isEnabled: Bool
    let appearanceName: NSAppearance.Name
}

@MainActor
protocol WorkbenchManagedSingleLineTextField: NSTextField, WorkbenchAccessibilityTextInputHost {
    var containerOverlay: WorkbenchSingleLineContainerOverlayView? { get set }
    var onFocusChange: ((Bool) -> Void)? { get set }
    var isApplyingProgrammaticText: Bool { get set }
    var isApplyingClearAction: Bool { get }
    var interfaceLayer: InterfaceLayer { get set }
    var wantsFocusFromSwiftUI: Bool { get set }
    var appliedAppearanceSignature: WorkbenchSingleLineAppearanceSignature? { get set }
    func willInteractFromUserInput()
    func didUpdateAlignmentForCurrentText()
    func resolveAndUpdateAlignment(for text: String) -> NSTextAlignment
    func normalizeFullString(_ raw: String) -> String
    func markIntentionalFocus()
    func didEndEditingCleanup()
    func scheduleFocusSyncIfNeeded()
}

extension WorkbenchManagedSingleLineTextField {
    var isCurrentlyFocused: Bool {
        guard let window, let responder = window.firstResponder else {
            return false
        }
        return responder === self || responder === currentEditor()
    }

    var isAccessibilityTextInputFocused: Bool {
        isCurrentlyFocused
    }

    var isApplyingClearAction: Bool { false }

    func normalizeFullString(_ raw: String) -> String {
        SearchInputNormalizer.singleLine(raw)
    }

    func scheduleFocusSyncIfNeeded() {}

    func configureSingleLineFieldDefaults(cell: some WorkbenchSingleLineEditableCell) {
        cell.configureSingleLineCellDefaults()
        self.cell = cell
        isEditable = true
        isSelectable = true
        isBordered = false
        drawsBackground = false
        usesSingleLineMode = true
        font = .systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .regular
        )
    }

    func defaultIntrinsicContentSize() -> NSSize {
        let resolvedFont = font ?? .systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .regular
        )
        let lineHeight = ceil(WorkbenchTextFieldFontMetrics.defaultLineHeight(for: resolvedFont))
        return NSSize(width: NSView.noIntrinsicMetric, height: lineHeight)
    }

    func ensureFieldEditorUsesTextKit1() {
        _ = (window?.fieldEditor(true, for: self) as? NSTextView)?.layoutManager
    }

    func applySingleLineAppearance(
        placeholder: String,
        placeholderColor: NSColor,
        placeholderAlignment: NSTextAlignment,
        textColor: NSColor,
        font: NSFont,
        accessibilityLabel: String,
        isEnabled: Bool
    ) {
        var resolvedPlaceholderCGColor = placeholderColor.cgColor
        var resolvedTextCGColor = textColor.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolvedPlaceholderCGColor = placeholderColor.cgColor
            resolvedTextCGColor = textColor.cgColor
        }
        let signature = WorkbenchSingleLineAppearanceSignature(
            placeholder: placeholder,
            placeholderCGColor: resolvedPlaceholderCGColor,
            placeholderAlignment: placeholderAlignment,
            textCGColor: resolvedTextCGColor,
            font: font,
            accessibilityLabel: accessibilityLabel,
            isEnabled: isEnabled,
            appearanceName: effectiveAppearance.name
        )
        guard appliedAppearanceSignature != signature else {
            return
        }
        appliedAppearanceSignature = signature

        if self.isEnabled != isEnabled { self.isEnabled = isEnabled }
        if self.isEditable != isEnabled { self.isEditable = isEnabled }
        if self.isSelectable != isEnabled { self.isSelectable = isEnabled }
        if self.accessibilityLabel() != accessibilityLabel {
            self.setAccessibilityLabel(accessibilityLabel)
        }
        if self.font != font { self.font = font }
        if self.textColor != textColor { self.textColor = textColor }
        if placeholder.isEmpty {
            if self.placeholderAttributedString != nil { self.placeholderAttributedString = nil }
            if self.placeholderString != nil { self.placeholderString = nil }
        } else {
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = placeholderAlignment
            paragraphStyle.lineBreakMode = .byTruncatingTail
            self.placeholderAttributedString = NSAttributedString(
                string: placeholder,
                attributes: [
                    .font: font,
                    .foregroundColor: placeholderColor,
                    .paragraphStyle: paragraphStyle,
                ]
            )
        }
        cell?.usesSingleLineMode = true
        cell?.wraps = false
        cell?.isScrollable = true
        applyTextStyleToCurrentEditor()
        needsDisplay = true
    }

    private func storageNeedsStyleUpdate(
        _ storage: NSTextStorage,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment
    ) -> Bool {
        let fullRange = NSRange(location: 0, length: storage.length)
        var location = 0
        while location < storage.length {
            var effectiveRange = NSRange(location: 0, length: 0)
            let attrs = storage.attributes(
                at: location,
                longestEffectiveRange: &effectiveRange,
                in: fullRange
            )
            let currentFont = attrs[.font] as? NSFont
            let currentColor = attrs[.foregroundColor] as? NSColor
            let currentParagraph = attrs[.paragraphStyle] as? NSParagraphStyle
            if currentFont != font
                || currentColor != color
                || currentParagraph?.alignment != alignment
                || currentParagraph?.lineBreakMode != .byClipping
            {
                return true
            }
            location = NSMaxRange(effectiveRange)
        }
        return false
    }

    func applyTextStyle(to editor: NSTextView) {
        _ = editor.layoutManager
        let resolvedFont = font ?? .systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .regular
        )
        let resolvedColor = textColor ?? .labelColor
        let resolvedInsertionColor = isEnabled
            ? WorkbenchRedesignColors.NS.borderFocus
            : WorkbenchRedesignColors.NS.textDisabled
        let effectiveAlignment = resolveAndUpdateAlignment(for: editor.string)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = effectiveAlignment
        paragraphStyle.lineBreakMode = .byClipping
        paragraphStyle.tighteningFactorForTruncation = 0
        let attributes: [NSAttributedString.Key: Any] = [
            .font: resolvedFont,
            .foregroundColor: resolvedColor,
            .paragraphStyle: paragraphStyle,
        ]
        var didChange = false
        if editor.font != resolvedFont {
            editor.font = resolvedFont
            didChange = true
        }
        if editor.textColor != resolvedColor {
            editor.textColor = resolvedColor
            didChange = true
        }
        if editor.insertionPointColor != resolvedInsertionColor {
            editor.insertionPointColor = resolvedInsertionColor
            didChange = true
        }
        if editor.alignment != effectiveAlignment {
            editor.alignment = effectiveAlignment
            didChange = true
        }
        editor.typingAttributes = attributes

        let hasMarkedText = editor.hasMarkedText()
        if !hasMarkedText,
           let storage = editor.textStorage,
           storage.length > 0,
           storageNeedsStyleUpdate(
               storage,
               font: resolvedFont,
               color: resolvedColor,
               alignment: effectiveAlignment
           )
        {
            storage.addAttributes(
                attributes,
                range: NSRange(location: 0, length: storage.length)
            )
            didChange = true
        }
        guard didChange else {
            return
        }
        if let layoutManager = editor.layoutManager,
           let textContainer = editor.textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }
        (window as? CueSeekerWindow)?.refreshFocusedTextInputInsertionPoint()
    }

    func applyTextStyleToCurrentEditor() {
        if let editor = currentEditor() as? NSTextView {
            applyTextStyle(to: editor)
        }
    }

    func syncExternalText(
        _ normalized: String,
        preserveInitialSelection: Bool = false,
        selectsAll: Bool = false
    ) {
        if let editor = currentEditor() as? NSTextView {
            if editor.string != normalized, !editor.hasMarkedText() {
                let selection = editor.selectedRange()
                isApplyingProgrammaticText = true
                editor.string = normalized
                applyTextStyle(to: editor)
                let length = (normalized as NSString).length
                if preserveInitialSelection {
                    let targetRange = selectsAll
                        ? NSRange(location: 0, length: length)
                        : NSRange(location: length, length: 0)
                    editor.setSelectedRange(targetRange)
                    if !selectsAll {
                        editor.scrollRangeToVisible(targetRange)
                    }
                } else {
                    let clampedLocation = min(max(0, selection.location), length)
                    let clampedRange = NSRange(
                        location: clampedLocation,
                        length: min(max(0, selection.length), length - clampedLocation)
                    )
                    editor.setSelectedRange(clampedRange)
                    editor.scrollRangeToVisible(clampedRange)
                }
                isApplyingProgrammaticText = false
            }
        } else if stringValue != normalized {
            stringValue = normalized
            needsDisplay = true
        }
    }

    func collapseSelectionBeforeSingleClick(_ event: NSEvent) {
        if event.clickCount == 1,
           !event.modifierFlags.contains(.shift),
           let editor = currentEditor() as? NSTextView,
           editor.selectedRange().length > 0 {
            editor.setSelectedRange(NSRange(location: editor.selectedRange().location, length: 0))
        }
    }

    func handleMouseDown(with event: NSEvent, superMouseDown: (NSEvent) -> Void) {
        willInteractFromUserInput()
        markIntentionalFocus()
        ensureFieldEditorUsesTextKit1()
        didUpdateAlignmentForCurrentText()
        collapseSelectionBeforeSingleClick(event)
        superMouseDown(event)
        applyTextStyleToCurrentEditor()
    }

    func placeCaretInCurrentEditor(atWindowPoint windowPoint: NSPoint) {
        guard let editor = currentEditor() as? NSTextView else {
            return
        }
        applyTextStyle(to: editor)
        let pointInField = convert(windowPoint, from: nil)
        let clampedFieldPoint = NSPoint(
            x: min(max(pointInField.x, 0), bounds.width),
            y: bounds.midY
        )
        let pointInEditor = editor.convert(clampedFieldPoint, from: self)
        let clampedPoint = NSPoint(x: pointInEditor.x, y: editor.bounds.midY)
        let index = editor.characterIndexForInsertion(at: clampedPoint)
        editor.setSelectedRange(NSRange(location: index, length: 0))
        (window as? CueSeekerWindow)?.refreshFocusedTextInputInsertionPoint()
    }

    func performBecomeFirstResponder(_ superBecome: () -> Bool) -> Bool {
        ensureFieldEditorUsesTextKit1()
        didUpdateAlignmentForCurrentText()
        let shouldSelectAll = (cell as? any WorkbenchSingleLineEditableCell)?.selectsAllOnEditSessionStart == true
        let accepted = superBecome()
        if accepted {
            if let editor = currentEditor() as? NSTextView {
                applyTextStyle(to: editor)
                if shouldSelectAll {
                    let length = (editor.string as NSString).length
                    editor.setSelectedRange(NSRange(location: 0, length: length))
                } else {
                    editor.setSelectedRange(NSRange(location: 0, length: 0))
                    (editor.superview as? NSClipView)?.scroll(to: .zero)
                }
            }
            onFocusChange?(true)
        }
        return accepted
    }

    func performTextDidBeginEditing(_ superBegin: () -> Void) {
        superBegin()
        applyTextStyleToCurrentEditor()
        onFocusChange?(true)
    }

    func performTextDidChange(_ superChange: () -> Void) {
        willInteractFromUserInput()
        superChange()
        if let editor = currentEditor() as? NSTextView {
            applyTextStyle(to: editor)
            editor.scrollRangeToVisible(editor.selectedRange())
        }
    }

    func performTextDidEndEditing(_ superEnd: () -> Void) {
        let preservesVisualFocus = (window as? CueSeekerWindow)?.preservesVisualFocus(for: self) == true
        if !preservesVisualFocus, let editor = currentEditor() as? NSTextView {
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            (editor.superview as? NSClipView)?.scroll(to: .zero)
        }
        superEnd()
        if preservesVisualFocus {
            return
        }
        didEndEditingCleanup()
        didUpdateAlignmentForCurrentText()
        onFocusChange?(false)
    }

    @discardableResult
    func performAccessibilityFocus(selectAllOnFocus: Bool) -> Bool {
        guard isEnabled && isEditable else {
            return false
        }
        let wasFocused = isCurrentlyFocused
        willInteractFromUserInput()
        markIntentionalFocus()
        if !wasFocused {
            _ = window?.makeFirstResponder(self)
        }
        if let editor = currentEditor() as? NSTextView {
            applyTextStyle(to: editor)
            let length = (editor.string as NSString).length
            if !wasFocused && selectAllOnFocus {
                let allRange = NSRange(location: 0, length: length)
                editor.setSelectedRange(allRange)
                editor.scrollRangeToVisible(allRange)
            } else {
                let endRange = NSRange(location: length, length: 0)
                editor.setSelectedRange(endRange)
                editor.scrollRangeToVisible(endRange)
            }
        }
        needsDisplay = true
        return !wasFocused
    }

    func performAccessibilityUnfocus() {
        guard isCurrentlyFocused else {
            return
        }
        _ = window?.makeFirstResponder(nil)
        needsDisplay = true
    }
}

@MainActor
enum WorkbenchSingleLineInputSupport {
    static func sizeThatFits(_ proposal: ProposedViewSize, for field: NSTextField) -> CGSize {
        let height = field.intrinsicContentSize.height
        let width = proposal
            .replacingUnspecifiedDimensions(by: CGSize(width: 120, height: height))
            .width
        return CGSize(width: max(0, width), height: height)
    }

    static func normalizedSelectionLocation(
        in rawText: String,
        rawSelectionLocation: Int,
        normalizedText: String,
        normalize: (String) -> String
    ) -> Int {
        let rawNSString = rawText as NSString
        let safeLocation = min(max(0, rawSelectionLocation), rawNSString.length)
        let prefix = rawNSString.substring(to: safeLocation)
        let normalizedPrefix = normalize(prefix)
        return min((normalizedPrefix as NSString).length, (normalizedText as NSString).length)
    }

    static func replaceEditorText(
        _ textView: NSTextView,
        affectedRange: NSRange,
        replacement: String,
        cursorLocation: Int,
        applyStyle: (NSTextView) -> Void
    ) {
        guard let storage = textView.textStorage else { return }
        storage.replaceCharacters(in: affectedRange, with: replacement)
        applyStyle(textView)
        let newSelection = NSRange(location: cursorLocation, length: 0)
        textView.setSelectedRange(newSelection)
        textView.scrollRangeToVisible(newSelection)
        textView.didChangeText()
    }

    static func discardMarkedText(in textView: NSTextView) {
        let markedRange = textView.markedRange()
        textView.inputContext?.discardMarkedText()
        if markedRange.location != NSNotFound,
           markedRange.location + markedRange.length <= (textView.string as NSString).length {
            textView.replaceCharacters(in: markedRange, with: "")
            textView.didChangeText()
        } else {
            textView.unmarkText()
        }
    }

    static func handleCommand(
        textView: NSTextView,
        doCommandBy commandSelector: Selector,
        onSubmit: (() -> Void)?,
        onNormalizeAfterSubmit: (() -> Void)? = nil,
        onMoveUp: (() -> Bool)? = nil,
        onMoveDown: (() -> Bool)? = nil,
        onCancel: (() -> Bool)? = nil
    ) -> Bool {
        let isDispatchingMarkedText = (textView.window as? CueSeekerWindow)?.isDispatchingMarkedTextKeyDown == true
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if !textView.hasMarkedText(), !isDispatchingMarkedText {
                onSubmit?()
                onNormalizeAfterSubmit?()
            }
            return true
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
             #selector(NSResponder.insertLineBreak(_:)),
             #selector(NSResponder.insertParagraphSeparator(_:)):
            return true
        case #selector(NSResponder.moveUp(_:)):
            if !textView.hasMarkedText(), !isDispatchingMarkedText, let onMoveUp {
                return onMoveUp()
            }
            return false
        case #selector(NSResponder.moveDown(_:)):
            if !textView.hasMarkedText(), !isDispatchingMarkedText, let onMoveDown {
                return onMoveDown()
            }
            return false
        case #selector(NSResponder.cancelOperation(_:)):
            if textView.hasMarkedText() {
                discardMarkedText(in: textView)
                return true
            }
            if isDispatchingMarkedText {
                return true
            }
            if let onCancel {
                return onCancel()
            }
            return true
        default:
            return false
        }
    }
}

@MainActor
final class WorkbenchSingleLineFieldCoordinator: NSObject, NSTextFieldDelegate {
    struct Handlers {
        var getText: () -> String
        var setText: (String) -> Void
        var getFocus: () -> Bool?
        var setFocus: (Bool) -> Void
        var onFocusChange: ((Bool) -> Void)?
        var onEditingEnded: (() -> Void)?
        var onSubmit: (() -> Void)?
        var onMoveUp: (() -> Bool)?
        var onMoveDown: (() -> Bool)?
        var onCancel: (() -> Bool)?
    }

    var handlers: Handlers
    weak var textField: (any WorkbenchManagedSingleLineTextField)?
    var lastObservedSwiftUIFocus = false

    init(handlers: Handlers) {
        self.handlers = handlers
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        (obj.object as? any WorkbenchManagedSingleLineTextField)?.applyTextStyleToCurrentEditor()
        setFocus(true)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? any WorkbenchManagedSingleLineTextField,
              !field.isApplyingProgrammaticText
        else {
            return
        }
        let editor = field.currentEditor() as? NSTextView
        if let editor, editor.hasMarkedText() {
            return
        }
        let raw = editor?.string ?? field.stringValue
        let normalized = field.normalizeFullString(raw)
        if let editor, editor.string != normalized {
            let targetLocation = WorkbenchSingleLineInputSupport.normalizedSelectionLocation(
                in: raw,
                rawSelectionLocation: editor.selectedRange().location,
                normalizedText: normalized,
                normalize: { field.normalizeFullString($0) }
            )
            field.isApplyingProgrammaticText = true
            editor.string = normalized
            field.applyTextStyle(to: editor)
            let targetRange = NSRange(location: targetLocation, length: 0)
            editor.setSelectedRange(targetRange)
            editor.scrollRangeToVisible(targetRange)
            field.isApplyingProgrammaticText = false
        }
        if handlers.getText() != normalized {
            handlers.setText(normalized)
            if !field.isApplyingClearAction {
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
            }
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if let field = obj.object as? any WorkbenchManagedSingleLineTextField,
           (field.window as? CueSeekerWindow)?.preservesVisualFocus(for: field) == true
        {
            return
        }
        setFocus(false)
        handlers.onEditingEnded?()
        if let field = obj.object as? any WorkbenchManagedSingleLineTextField {
            let normalized = field.normalizeFullString(handlers.getText())
            if field.stringValue != normalized {
                field.stringValue = normalized
                field.needsDisplay = true
            }
            field.didUpdateAlignmentForCurrentText()
        }
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        WorkbenchSingleLineInputSupport.handleCommand(
            textView: textView,
            doCommandBy: commandSelector,
            onSubmit: handlers.onSubmit,
            onNormalizeAfterSubmit: { [weak self] in
                guard let self,
                      let field = control as? any WorkbenchManagedSingleLineTextField
                else {
                    return
                }
                let normalized = field.normalizeFullString(self.handlers.getText())
                guard textView.string != normalized else { return }
                let selection = textView.selectedRange()
                field.isApplyingProgrammaticText = true
                textView.string = normalized
                field.applyTextStyle(to: textView)
                let length = (normalized as NSString).length
                let targetLocation = selection.location == 0 ? length : min(selection.location, length)
                textView.setSelectedRange(NSRange(location: targetLocation, length: 0))
                field.isApplyingProgrammaticText = false
            },
            onMoveUp: handlers.onMoveUp,
            onMoveDown: handlers.onMoveDown,
            onCancel: handlers.onCancel
        )
    }

    func clearBoundText() {
        if !handlers.getText().isEmpty {
            handlers.setText("")
        }
    }

    func setFocus(_ focused: Bool) {
        textField?.wantsFocusFromSwiftUI = focused
        lastObservedSwiftUIFocus = focused
        handlers.onFocusChange?(focused)
        if let currentFocus = handlers.getFocus(), currentFocus != focused {
            handlers.setFocus(focused)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, let field = self.textField else { return }
            let preservesVisualFocus = (field.window as? CueSeekerWindow)?.preservesVisualFocus(for: field) == true
            let actualFocus = field.isCurrentlyFocused || preservesVisualFocus
            guard actualFocus == focused else { return }
            self.lastObservedSwiftUIFocus = actualFocus
            self.handlers.onFocusChange?(actualFocus)
            if let currentFocus = self.handlers.getFocus(), currentFocus != actualFocus {
                self.handlers.setFocus(actualFocus)
            }
        }
    }

    func syncSwiftUIFocus(_ field: any WorkbenchManagedSingleLineTextField) {
        if let swiftUIFocus = handlers.getFocus() {
            if swiftUIFocus != lastObservedSwiftUIFocus {
                lastObservedSwiftUIFocus = swiftUIFocus
                field.wantsFocusFromSwiftUI = swiftUIFocus
            } else if !swiftUIFocus {
                field.wantsFocusFromSwiftUI = false
            }
        } else {
            field.wantsFocusFromSwiftUI = false
        }
        field.scheduleFocusSyncIfNeeded()
    }
}

enum WorkbenchSingleLineEditResult: Equatable {
    case allow
    case reject
    case replace(text: String, cursorLocation: Int)
}

@MainActor
final class WorkbenchNativeSingleLineTextField: NSTextField, WorkbenchManagedSingleLineTextField {
    private enum AutofocusState {
        case inactive
        case pending
        case appliedUninteracted
        case completed
    }

    override class var cellClass: AnyClass? {
        get { WorkbenchSingleLineTextFieldCell.self }
        set {}
    }

    weak var containerOverlay: WorkbenchSingleLineContainerOverlayView?
    var onFocusChange: ((Bool) -> Void)?
    var onClearBinding: (() -> Void)?
    var normalizeDraft: ((String) -> String)?
    var resolveTextEdit: ((_ current: String, _ affectedRange: NSRange, _ replacement: String) -> WorkbenchSingleLineEditResult)?
    var selectsAllOnAutofocus = true
    var allowsMenuModalInteraction = false
    var interfaceLayer: InterfaceLayer = .workbenchPage
    var wantsFocusFromSwiftUI = false
    var isApplyingProgrammaticText = false
    private(set) var isApplyingClearAction = false
    var appliedAppearanceSignature: WorkbenchSingleLineAppearanceSignature?

    private var autofocusState: AutofocusState = .inactive
    private var didAcceptIntentionalFocus = false
    private var isFocusSyncScheduled = false
    private var needsScrollSelectionVisibleOnLayout = false
    private var configuredAlignment: NSTextAlignment = .left
    private var isUpdatingEffectiveAlignment = false

    var preservesInitialAutofocusSelection: Bool {
        autofocusState == .appliedUninteracted
    }

    override var alignment: NSTextAlignment {
        get { super.alignment }
        set {
            if !isUpdatingEffectiveAlignment {
                configuredAlignment = newValue
            }
            super.alignment = newValue
        }
    }

    override var intrinsicContentSize: NSSize {
        defaultIntrinsicContentSize()
    }

    override var stringValue: String {
        get { super.stringValue }
        set {
            let normalized = normalizeFullString(newValue)
            super.stringValue = normalized
            updateEffectiveAlignment(for: normalized)
        }
    }

    override var focusRingMaskBounds: NSRect { .zero }

    override func drawFocusRingMask() {}

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Persistent backing layer prevents final-frame compositing flashes
        // when animated inside dialog transitions.
        wantsLayer = true
        configureSingleLineFieldDefaults(cell: WorkbenchSingleLineTextFieldCell(textCell: ""))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func willInteractFromUserInput() {
        if autofocusState == .appliedUninteracted || autofocusState == .pending {
            autofocusState = .completed
        }
    }

    func markIntentionalFocus() {
        didAcceptIntentionalFocus = true
    }

    func didUpdateAlignmentForCurrentText() {
        updateEffectiveAlignment(for: super.stringValue)
    }

    func resolveAndUpdateAlignment(for text: String) -> NSTextAlignment {
        updateEffectiveAlignment(for: text)
        return super.alignment
    }

    func didEndEditingCleanup() {
        if autofocusState == .appliedUninteracted {
            autofocusState = .completed
        }
        didAcceptIntentionalFocus = false
    }

    func resolvedAlignment(for text: String) -> NSTextAlignment {
        guard configuredAlignment == .right, bounds.width > 0 else {
            return configuredAlignment
        }
        let resolvedFont = font ?? .systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .regular
        )
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: resolvedFont]).width) + 4.0
        return textWidth > bounds.width ? .left : .right
    }

    func updateEffectiveAlignment(for text: String) {
        let effective = resolvedAlignment(for: text)
        if super.alignment != effective {
            isUpdatingEffectiveAlignment = true
            super.alignment = effective
            isUpdatingEffectiveAlignment = false
        }
    }

    func normalizeFullString(_ raw: String) -> String {
        if let normalizeDraft {
            return SearchInputNormalizer.singleLine(normalizeDraft(raw))
        }
        return SearchInputNormalizer.singleLine(raw)
    }

    func configure(with input: WorkbenchSingleLineTextInput, isEnabled: Bool) {
        self.configuredAlignment = input.alignment
        self.normalizeDraft = input.normalizeDraft
        self.resolveTextEdit = input.resolveTextEdit
        self.selectsAllOnAutofocus = input.selectsAllOnAutofocus
        self.allowsMenuModalInteraction = input.allowsMenuModalInteraction
        self.interfaceLayer = input.resolvedInterfaceLayer
        if input.autofocus {
            if autofocusState == .inactive {
                autofocusState = .pending
            }
        } else if autofocusState == .pending {
            autofocusState = .inactive
        }

        let resolvedFont: NSFont = input.usesMonospacedDigits
            ? .monospacedDigitSystemFont(ofSize: input.fontSize, weight: .regular)
            : .systemFont(ofSize: input.fontSize, weight: .regular)
        let activeText = (currentEditor() as? NSTextView)?.string ?? super.stringValue
        updateEffectiveAlignment(for: activeText)

        applySingleLineAppearance(
            placeholder: input.placeholder,
            placeholderColor: NSColor(input.placeholderColor),
            placeholderAlignment: input.alignment,
            textColor: NSColor(input.textColor),
            font: resolvedFont,
            accessibilityLabel: input.accessibilityLabel,
            isEnabled: isEnabled
        )
    }

    func selectAllInCurrentEditor() {
        guard let editor = currentEditor() as? NSTextView else {
            return
        }
        applyTextStyle(to: editor)
        let length = (editor.string as NSString).length
        editor.setSelectedRange(NSRange(location: 0, length: length))
    }

    func applyInitialFocusSelectionInCurrentEditor() {
        guard let editor = currentEditor() as? NSTextView else {
            return
        }
        if selectsAllOnAutofocus {
            selectAllInCurrentEditor()
            return
        }
        applyTextStyle(to: editor)
        let length = (editor.string as NSString).length
        let endRange = NSRange(location: length, length: 0)
        editor.setSelectedRange(endRange)
        editor.scrollRangeToVisible(endRange)
        needsScrollSelectionVisibleOnLayout = true
    }

    func focusFromAccessibility() {
        let didJustFocus = performAccessibilityFocus(
            selectAllOnFocus: autofocusState != .inactive && selectsAllOnAutofocus
        )
        if didJustFocus && !selectsAllOnAutofocus {
            needsScrollSelectionVisibleOnLayout = true
        }
    }

    func unfocusFromAccessibility() {
        performAccessibilityUnfocus()
    }

    func replaceTextAndClearMarkedText(_ raw: String) {
        let normalized = normalizeFullString(raw)
        isApplyingProgrammaticText = true
        defer { isApplyingProgrammaticText = false }
        if let editor = currentEditor() as? NSTextView {
            if editor.hasMarkedText() {
                editor.inputContext?.discardMarkedText()
                editor.unmarkText()
            }
            editor.string = normalized
            applyTextStyle(to: editor)
            let length = (normalized as NSString).length
            editor.setSelectedRange(NSRange(location: length, length: 0))
            (editor.superview as? NSClipView)?.scroll(to: .zero)
        }
        super.stringValue = normalized
        updateEffectiveAlignment(for: normalized)
        needsDisplay = true
    }

    func clearTextAndFocus() {
        guard isEnabled && isEditable else {
            return
        }
        willInteractFromUserInput()
        didAcceptIntentionalFocus = true
        if !isCurrentlyFocused {
            _ = window?.makeFirstResponder(self)
        }
        if let editor = currentEditor() as? NSTextView {
            if editor.hasMarkedText() {
                editor.inputContext?.discardMarkedText()
                if editor.hasMarkedText() {
                    editor.unmarkText()
                }
            }
            editor.string = ""
            applyTextStyle(to: editor)
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            (editor.superview as? NSClipView)?.scroll(to: .zero)
            isApplyingClearAction = true
            editor.didChangeText()
            isApplyingClearAction = false
        } else {
            isApplyingProgrammaticText = true
            stringValue = ""
            isApplyingProgrammaticText = false
        }
        onClearBinding?()
        needsDisplay = true
    }

    func scheduleFocusSyncIfNeeded() {
        let needsAutofocus = autofocusState == .pending
        let needsSwiftUIFocus = wantsFocusFromSwiftUI && !isCurrentlyFocused
        guard needsAutofocus || needsSwiftUIFocus, !isFocusSyncScheduled else {
            return
        }
        isFocusSyncScheduled = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isFocusSyncScheduled = false
                self.performPendingFocusIfNeeded()
            }
        }
    }

    private func performPendingFocusIfNeeded() {
        guard let window,
              window.isKeyWindow,
              bounds.width > 0,
              isEnabled,
              isEditable,
              !isHiddenOrHasHiddenAncestor
        else {
            return
        }
        if autofocusState == .pending {
            let customCell = cell as? WorkbenchSingleLineTextFieldCell
            customCell?.selectsAllOnEditSessionStart = selectsAllOnAutofocus
            let focused = isCurrentlyFocused || window.makeFirstResponder(self)
            customCell?.selectsAllOnEditSessionStart = false
            guard focused, isCurrentlyFocused else {
                return
            }
            autofocusState = .appliedUninteracted
            didAcceptIntentionalFocus = true
            applyInitialFocusSelectionInCurrentEditor()
            return
        }
        if wantsFocusFromSwiftUI, !isCurrentlyFocused {
            if window.makeFirstResponder(self) {
                didAcceptIntentionalFocus = true
            } else {
                wantsFocusFromSwiftUI = false
                onFocusChange?(false)
            }
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        isEnabled && isEditable
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = abs(frame.size.width - newSize.width) > 0.01
        if widthChanged, isCurrentlyFocused {
            needsScrollSelectionVisibleOnLayout = true
        }
        super.setFrameSize(newSize)
        if widthChanged,
           isCurrentlyFocused,
           let editor = currentEditor() as? NSTextView {
            applyTextStyle(to: editor)
            editor.scrollRangeToVisible(editor.selectedRange())
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let activeText = (currentEditor() as? NSTextView)?.string ?? super.stringValue
        updateEffectiveAlignment(for: activeText)
        if let editor = currentEditor() as? NSTextView {
            applyTextStyle(to: editor)
            if needsScrollSelectionVisibleOnLayout, isCurrentlyFocused {
                needsScrollSelectionVisibleOnLayout = false
                editor.scrollRangeToVisible(editor.selectedRange())
            }
        }
        if bounds.width > 0 {
            scheduleFocusSyncIfNeeded()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if autofocusState == .pending || (wantsFocusFromSwiftUI && !isCurrentlyFocused) {
            ensureFieldEditorUsesTextKit1()
            scheduleFocusSyncIfNeeded()
        }
    }

    override func mouseDown(with event: NSEvent) {
        handleMouseDown(with: event) { super.mouseDown(with: $0) }
    }

    override func rightMouseDown(with event: NSEvent) {}

    override func menu(for event: NSEvent) -> NSMenu? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appliedAppearanceSignature = nil
        applyTextStyleToCurrentEditor()
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        performBecomeFirstResponder { super.becomeFirstResponder() }
    }

    @objc(textViewDidChangeSelection:)
    func textViewDidChangeSelection(_ notification: Notification) {
        guard autofocusState == .appliedUninteracted,
              !isApplyingProgrammaticText,
              let editor = currentEditor() as? NSTextView,
              (notification.object as AnyObject?) === editor
        else {
            return
        }
        let length = (editor.string as NSString).length
        let initialTargetRange = selectsAllOnAutofocus
            ? NSRange(location: 0, length: length)
            : NSRange(location: length, length: 0)
        if editor.selectedRange() != initialTargetRange {
            autofocusState = .completed
        }
    }

    @objc(textView:shouldChangeTextInRange:replacementString:)
    func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        willInteractFromUserInput()
        if textView.hasMarkedText() {
            return true
        }
        guard let replacementString else {
            return true
        }
        if let resolveTextEdit {
            switch resolveTextEdit(textView.string, affectedCharRange, replacementString) {
            case .allow:
                return true
            case .reject:
                return false
            case .replace(let updated, let cursorLocation):
                WorkbenchSingleLineInputSupport.replaceEditorText(
                    textView,
                    affectedRange: NSRange(location: 0, length: (textView.string as NSString).length),
                    replacement: updated,
                    cursorLocation: cursorLocation,
                    applyStyle: { applyTextStyle(to: $0) }
                )
                return false
            }
        }
        let inserted = normalizeDraft != nil
            ? replacementString
            : SearchInputNormalizer.singleLine(replacementString)
        if !replacementString.isEmpty,
           let normalizeDraft,
           normalizeDraft(inserted).isEmpty {
            return false
        }
        let currentNSString = textView.string as NSString
        let candidate = currentNSString.replacingCharacters(
            in: affectedCharRange,
            with: inserted
        )
        let normalized = normalizeFullString(candidate)
        if inserted == replacementString && normalized == candidate {
            return true
        }

        let cursorLocation: Int
        if normalizeDraft != nil {
            let prefix = currentNSString.substring(to: affectedCharRange.location)
            cursorLocation = WorkbenchSingleLineInputSupport.normalizedSelectionLocation(
                in: prefix + inserted,
                rawSelectionLocation: (prefix + inserted as NSString).length,
                normalizedText: normalized,
                normalize: { normalizeFullString($0) }
            )
        } else {
            cursorLocation = affectedCharRange.location + (inserted as NSString).length
        }

        WorkbenchSingleLineInputSupport.replaceEditorText(
            textView,
            affectedRange: NSRange(location: 0, length: currentNSString.length),
            replacement: normalized,
            cursorLocation: cursorLocation,
            applyStyle: { applyTextStyle(to: $0) }
        )
        return false
    }

    override func textDidBeginEditing(_ notification: Notification) {
        performTextDidBeginEditing { super.textDidBeginEditing(notification) }
    }

    override func textDidChange(_ notification: Notification) {
        performTextDidChange { super.textDidChange(notification) }
    }

    override func textDidEndEditing(_ notification: Notification) {
        performTextDidEndEditing { super.textDidEndEditing(notification) }
    }
}

final class WorkbenchSingleLineTextFieldCell: NSTextFieldCell, WorkbenchSingleLineEditableCell {
    var selectsAllOnEditSessionStart = false

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        let range = resolvedSelectionRange(start: selStart, length: selLength)
        super.select(
            withFrame: rect,
            in: controlView,
            editor: textObj,
            delegate: delegate,
            start: range.start,
            length: range.length
        )
    }
}

struct WorkbenchSingleLineContainerOverlay: NSViewRepresentable {
    let fieldReference: WorkbenchSingleLineFieldReference
    let isEnabled: Bool
    var trailingExclusionSize: NSSize? = nil
    var trailingExclusionRightInset: CGFloat = 0
    var onPressRelease: (() -> Void)? = nil

    func makeNSView(context: Context) -> WorkbenchSingleLineContainerOverlayView {
        let view = WorkbenchSingleLineContainerOverlayView()
        view.wantsLayer = true
        update(view)
        return view
    }

    func updateNSView(_ nsView: WorkbenchSingleLineContainerOverlayView, context: Context) {
        update(nsView)
        nsView.window?.invalidateCursorRects(for: nsView)
    }

    private func update(_ view: WorkbenchSingleLineContainerOverlayView) {
        view.isEnabled = isEnabled
        view.trailingExclusionSize = trailingExclusionSize
        view.trailingExclusionRightInset = trailingExclusionRightInset
        view.onPressRelease = onPressRelease
        fieldReference.overlay = view
    }
}

@MainActor
final class WorkbenchSingleLineContainerOverlayView: NSView, PointerShapeProviding {
    weak var textField: (any WorkbenchManagedSingleLineTextField)?
    var isEnabled = true
    var trailingExclusionSize: NSSize?
    var trailingExclusionRightInset: CGFloat = 0
    var onPressRelease: (() -> Void)?
    private var isPressingInside = false

    func pointerShape(atWindowPoint point: CGPoint) -> PointerShape {
        isEnabled ? .iBeam : .arrow
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        isEnabled
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    func containsWindowPoint(_ windowPoint: NSPoint) -> Bool {
        guard !isHiddenOrHasHiddenAncestor, window != nil else {
            return false
        }
        let localPoint = convert(windowPoint, from: nil)
        return bounds.contains(localPoint)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = superview != nil ? convert(point, from: superview) : point
        guard bounds.contains(localPoint) else {
            return nil
        }
        if let exclusionSize = trailingExclusionSize {
            let exclusionRect = NSRect(
                x: bounds.width - trailingExclusionRightInset - exclusionSize.width,
                y: (bounds.height - exclusionSize.height) / 2.0,
                width: exclusionSize.width,
                height: exclusionSize.height
            )
            if exclusionRect.contains(localPoint) {
                return nil
            }
        }
        if let field = textField, !field.isHiddenOrHasHiddenAncestor {
            let pointInField = field.convert(localPoint, from: self)
            if field.bounds.contains(pointInField) {
                return nil
            }
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        if onPressRelease != nil {
            let localPoint = convert(event.locationInWindow, from: nil)
            isPressingInside = isEnabled && bounds.contains(localPoint)
            return
        }
        isPressingInside = false
        forwardMouseDownToEnclosedField(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard onPressRelease != nil else {
            super.mouseUp(with: event)
            return
        }
        let didStartInside = isPressingInside
        isPressingInside = false
        let localPoint = convert(event.locationInWindow, from: nil)
        guard didStartInside, isEnabled, bounds.contains(localPoint) else {
            return
        }
        focusEnclosedFieldOnRelease(atWindowPoint: event.locationInWindow)
        onPressRelease?()
    }

    override func rightMouseDown(with event: NSEvent) {}

    private func focusEnclosedFieldForMouseInteraction() -> (field: any WorkbenchManagedSingleLineTextField, editor: NSTextView)? {
        guard isEnabled,
              let field = textField,
              field.isEnabled,
              field.isEditable,
              let window
        else {
            return nil
        }
        field.willInteractFromUserInput()
        field.markIntentionalFocus()
        field.ensureFieldEditorUsesTextKit1()
        field.didUpdateAlignmentForCurrentText()
        if !field.isCurrentlyFocused {
            _ = window.makeFirstResponder(field)
        }
        guard let editor = field.currentEditor() as? NSTextView else {
            return nil
        }
        field.applyTextStyle(to: editor)
        return (field, editor)
    }

    private func forwardMouseDownToEnclosedField(with event: NSEvent) {
        guard let (field, editor) = focusEnclosedFieldForMouseInteraction() else {
            return
        }
        field.collapseSelectionBeforeSingleClick(event)
        let targetRect: NSRect = {
            let rectInEditor = editor.visibleRect.isEmpty ? editor.bounds : editor.visibleRect
            let converted = editor.convert(rectInEditor, to: nil)
            return converted.width > 0 ? converted : field.convert(field.bounds, to: nil)
        }()
        let horizontalInset = min(0.5, targetRect.width * 0.25)
        let clampedLocation = NSPoint(
            x: min(max(event.locationInWindow.x, targetRect.minX + horizontalInset), targetRect.maxX - horizontalInset),
            y: targetRect.midY
        )
        guard let forwardedEvent = NSEvent.mouseEvent(
            with: event.type,
            location: clampedLocation,
            modifierFlags: event.modifierFlags,
            timestamp: event.timestamp,
            windowNumber: event.windowNumber,
            context: nil,
            eventNumber: event.eventNumber,
            clickCount: event.clickCount,
            pressure: event.pressure
        ) else {
            return
        }
        editor.mouseDown(with: forwardedEvent)
        field.applyTextStyle(to: editor)
    }

    private func focusEnclosedFieldOnRelease(atWindowPoint windowPoint: NSPoint) {
        guard let (field, _) = focusEnclosedFieldForMouseInteraction() else {
            return
        }
        field.placeCaretInCurrentEditor(atWindowPoint: windowPoint)
    }
}

private struct EditableFocusPreservingSurface: NSViewRepresentable {
    let isActive: Bool

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext

    private var effectivelyActive: Bool {
        isActive
            && !layerContext.isCovered
            && interfaceLayers?.isCovered(layerContext.layer) != true
    }

    func makeNSView(context: Context) -> EditableFocusPreservingView {
        let view = EditableFocusPreservingView()
        view.wantsLayer = true
        applyState(to: view)
        return view
    }

    func updateNSView(_ nsView: EditableFocusPreservingView, context: Context) {
        applyState(to: nsView)
    }

    static func dismantleNSView(_ nsView: EditableFocusPreservingView, coordinator _: ()) {
        EditableFocusPreservingView.unregister(nsView)
    }

    private func applyState(to view: EditableFocusPreservingView) {
        view.isActive = effectivelyActive
        view.interfaceLayers = interfaceLayers
        view.layerContext = layerContext
    }
}

extension View {
    /// Marks a same-window control region (such as Search clear `×` or Command Panel
    /// in-page Copy) so left mouse down preserves active editable input focus/selection.
    func preservesEditableTextInputFocus(isActive: Bool = true) -> some View {
        background(
            EditableFocusPreservingSurface(isActive: isActive)
                .allowsHitTesting(false)
        )
    }
}

@MainActor
final class EditableFocusPreservingView: NSView {
    private static let registeredViews = NSHashTable<EditableFocusPreservingView>.weakObjects()

    var isActive = false
    weak var interfaceLayers: InterfaceLayerRegistry?
    var layerContext = InterfaceLayerContext()

    static func containsActiveRegion(atWindowPoint windowPoint: NSPoint, in window: NSWindow) -> Bool {
        registeredViews.allObjects.contains {
            $0.window === window && $0.containsWindowPoint(windowPoint)
        }
    }

    static func unregister(_ view: EditableFocusPreservingView) {
        registeredViews.remove(view)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            Self.registeredViews.add(self)
        } else {
            Self.registeredViews.remove(self)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func containsWindowPoint(_ windowPoint: NSPoint) -> Bool {
        let resolvedLayers = interfaceLayers ?? (window as? CueSeekerWindow)?.interfaceLayers
        guard isActive,
              window != nil,
              !layerContext.isCovered,
              resolvedLayers?.isCovered(layerContext.layer) != true,
              resolvedLayers?.isPointOccluded(
                  windowPoint,
                  on: layerContext.layer,
                  sublayer: layerContext.sublayer
              ) != true,
              !isHiddenOrHasHiddenAncestor,
              alphaValue > 0.001,
              bounds.width > 0,
              bounds.height > 0
        else {
            return false
        }
        let localPoint = convert(windowPoint, from: nil)
        guard bounds.intersection(visibleRect).contains(localPoint) else {
            return false
        }
        return true
    }
}

struct WorkbenchSecureSingleLineInput: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var isDialogField: Bool = false
    let focus: FocusState<Bool>.Binding
    let accessibilityLabel: String
    let onFocusChange: (Bool) -> Void
    var onBindSecureField: ((WorkbenchNativeSecureTextField) -> Void)? = nil
    var onSubmit: (() -> Void)?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.interfaceLayerContext) private var layerContext

    private var resolvedInterfaceLayer: InterfaceLayer {
        if layerContext.layer.isDialog {
            return layerContext.layer
        }
        return isDialogField ? .dialog : layerContext.layer
    }

    private func makeHandlers(for binding: WorkbenchSecureSingleLineInput) -> WorkbenchSingleLineFieldCoordinator.Handlers {
        WorkbenchSingleLineFieldCoordinator.Handlers(
            getText: { binding.text },
            setText: { binding.text = $0 },
            getFocus: { binding.focus.wrappedValue },
            setFocus: { binding.focus.wrappedValue = $0 },
            onFocusChange: binding.onFocusChange,
            onEditingEnded: nil,
            onSubmit: binding.onSubmit,
            onMoveUp: nil,
            onMoveDown: nil,
            onCancel: nil
        )
    }

    func makeCoordinator() -> WorkbenchSingleLineFieldCoordinator {
        WorkbenchSingleLineFieldCoordinator(handlers: makeHandlers(for: self))
    }

    func makeNSView(context: Context) -> WorkbenchNativeSecureTextField {
        let field = WorkbenchNativeSecureTextField()
        context.coordinator.textField = field
        context.coordinator.lastObservedSwiftUIFocus = focus.wrappedValue
        field.wantsLayer = true
        field.delegate = context.coordinator
        field.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.setFocus(focused)
        }
        field.configure(
            placeholder: placeholder,
            accessibilityLabel: accessibilityLabel,
            interfaceLayer: resolvedInterfaceLayer,
            isEnabled: isEnabled
        )
        field.stringValue = SearchInputNormalizer.singleLine(text)
        field.wantsFocusFromSwiftUI = focus.wrappedValue
        onBindSecureField?(field)
        return field
    }

    func updateNSView(_ nsView: WorkbenchNativeSecureTextField, context: Context) {
        context.coordinator.handlers = makeHandlers(for: self)
        nsView.configure(
            placeholder: placeholder,
            accessibilityLabel: accessibilityLabel,
            interfaceLayer: resolvedInterfaceLayer,
            isEnabled: isEnabled
        )
        onBindSecureField?(nsView)
        if (nsView.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            nsView.syncExternalText(SearchInputNormalizer.singleLine(text))
        }
        context.coordinator.syncSwiftUIFocus(nsView)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: WorkbenchNativeSecureTextField,
        context: Context
    ) -> CGSize? {
        WorkbenchSingleLineInputSupport.sizeThatFits(proposal, for: nsView)
    }
}

@MainActor
final class WorkbenchNativeSecureTextField: NSSecureTextField, WorkbenchManagedSingleLineTextField {
    override class var cellClass: AnyClass? {
        get { WorkbenchSecureTextFieldCell.self }
        set {}
    }

    weak var containerOverlay: WorkbenchSingleLineContainerOverlayView?
    var onFocusChange: ((Bool) -> Void)?
    var isApplyingProgrammaticText = false
    var interfaceLayer: InterfaceLayer = .workbenchPage
    var wantsFocusFromSwiftUI = false
    var appliedAppearanceSignature: WorkbenchSingleLineAppearanceSignature?
    private var isFocusSyncScheduled = false

    override var intrinsicContentSize: NSSize {
        defaultIntrinsicContentSize()
    }

    override var stringValue: String {
        get { super.stringValue }
        set { super.stringValue = SearchInputNormalizer.singleLine(newValue) }
    }

    override var focusRingMaskBounds: NSRect { .zero }

    override func drawFocusRingMask() {}

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureSingleLineFieldDefaults(cell: WorkbenchSecureTextFieldCell(textCell: ""))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func willInteractFromUserInput() {}
    func didUpdateAlignmentForCurrentText() {}
    func resolveAndUpdateAlignment(for text: String) -> NSTextAlignment { .left }
    func markIntentionalFocus() {}
    func didEndEditingCleanup() {}

    func scheduleFocusSyncIfNeeded() {
        let needsSwiftUIFocus = wantsFocusFromSwiftUI && !isCurrentlyFocused
        guard needsSwiftUIFocus, !isFocusSyncScheduled else {
            return
        }
        isFocusSyncScheduled = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isFocusSyncScheduled = false
                guard self.wantsFocusFromSwiftUI,
                      !self.isCurrentlyFocused,
                      let window = self.window,
                      window.isKeyWindow,
                      (window as? CueSeekerWindow)?.preservesVisualFocus(for: self) != true,
                      self.bounds.width > 0,
                      self.isEnabled,
                      self.isEditable,
                      !self.isHiddenOrHasHiddenAncestor
                else {
                    return
                }
                if !window.makeFirstResponder(self) {
                    self.wantsFocusFromSwiftUI = false
                    self.onFocusChange?(false)
                }
            }
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        isEnabled && isEditable
    }

    override func layout() {
        super.layout()
        applyTextStyleToCurrentEditor()
        if bounds.width > 0 {
            scheduleFocusSyncIfNeeded()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsFocusFromSwiftUI && !isCurrentlyFocused {
            ensureFieldEditorUsesTextKit1()
            scheduleFocusSyncIfNeeded()
        }
    }

    override func mouseDown(with event: NSEvent) {
        handleMouseDown(with: event) { super.mouseDown(with: $0) }
    }

    override func rightMouseDown(with event: NSEvent) {}

    override func menu(for event: NSEvent) -> NSMenu? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appliedAppearanceSignature = nil
        applyTextStyleToCurrentEditor()
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        performBecomeFirstResponder { super.becomeFirstResponder() }
    }

    @objc(textView:shouldChangeTextInRange:replacementString:)
    func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        if textView.hasMarkedText() {
            return true
        }
        if let replacementString,
           replacementString.rangeOfCharacter(from: .newlines) != nil {
            let normalized = SearchInputNormalizer.singleLine(replacementString)
            let newCursor = affectedCharRange.location + (normalized as NSString).length
            WorkbenchSingleLineInputSupport.replaceEditorText(
                textView,
                affectedRange: affectedCharRange,
                replacement: normalized,
                cursorLocation: newCursor,
                applyStyle: { _ in applyTextStyleToCurrentEditor() }
            )
            return false
        }
        return true
    }

    override func textDidBeginEditing(_ notification: Notification) {
        performTextDidBeginEditing { super.textDidBeginEditing(notification) }
    }

    override func textDidChange(_ notification: Notification) {
        performTextDidChange { super.textDidChange(notification) }
    }

    override func textDidEndEditing(_ notification: Notification) {
        performTextDidEndEditing { super.textDidEndEditing(notification) }
    }

    func focusFromAccessibility() {
        performAccessibilityFocus(selectAllOnFocus: false)
    }

    func unfocusFromAccessibility() {
        performAccessibilityUnfocus()
    }

    func configure(
        placeholder: String,
        accessibilityLabel: String,
        interfaceLayer: InterfaceLayer,
        isEnabled: Bool
    ) {
        self.interfaceLayer = interfaceLayer
        let resolvedFont = NSFont.systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .regular
        )
        let resolvedTextColor = isEnabled
            ? NSColor(WorkbenchRedesignColors.textPrimary)
            : NSColor(WorkbenchRedesignColors.textDisabled)
        applySingleLineAppearance(
            placeholder: placeholder,
            placeholderColor: NSColor(WorkbenchRedesignColors.textPlaceholder),
            placeholderAlignment: .left,
            textColor: resolvedTextColor,
            font: resolvedFont,
            accessibilityLabel: accessibilityLabel,
            isEnabled: isEnabled
        )
    }
}

final class WorkbenchSecureTextFieldCell: NSSecureTextFieldCell, WorkbenchSingleLineEditableCell {
    var selectsAllOnEditSessionStart = false

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        let range = resolvedSelectionRange(start: selStart, length: selLength)
        super.select(
            withFrame: rect,
            in: controlView,
            editor: textObj,
            delegate: delegate,
            start: range.start,
            length: range.length
        )
    }
}
