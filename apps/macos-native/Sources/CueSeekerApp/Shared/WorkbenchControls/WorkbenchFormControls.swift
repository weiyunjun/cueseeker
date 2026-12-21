import AppKit
import SwiftUI

struct WorkbenchSingleLineTextInput: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let placeholderColor: Color
    let textColor: Color
    let fontSize: CGFloat
    var alignment: NSTextAlignment = .left
    var usesMonospacedDigits: Bool = false
    var autofocus: Bool = false
    var selectsAllOnAutofocus: Bool = true
    var isDialogField: Bool = false
    var allowsMenuModalInteraction: Bool = false
    let accessibilityLabel: String
    var maxCharacterCount: Int? = nil
    var normalizeDraft: ((String) -> String)? = nil
    var resolveTextEdit: ((_ current: String, _ affectedRange: NSRange, _ replacement: String) -> WorkbenchSingleLineEditResult)? = nil
    var onFocusChange: ((Bool) -> Void)? = nil
    var onBindTextField: ((WorkbenchNativeSingleLineTextField) -> Void)? = nil
    var onEditingEnded: (() -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var onMoveUp: (() -> Bool)? = nil
    var onMoveDown: (() -> Bool)? = nil
    var onCancel: (() -> Bool)? = nil

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.interfaceLayerContext) private var layerContext

    var resolvedInterfaceLayer: InterfaceLayer {
        if layerContext.layer.isDialog {
            return layerContext.layer
        }
        return isDialogField ? .dialog : layerContext.layer
    }

    private func makeHandlers(for binding: WorkbenchSingleLineTextInput) -> WorkbenchSingleLineFieldCoordinator.Handlers {
        WorkbenchSingleLineFieldCoordinator.Handlers(
            getText: { binding.text },
            setText: { binding.text = $0 },
            onFocusChange: binding.onFocusChange,
            onEditingEnded: binding.onEditingEnded,
            onSubmit: binding.onSubmit,
            onMoveUp: binding.onMoveUp,
            onMoveDown: binding.onMoveDown,
            onCancel: binding.onCancel
        )
    }

    func makeCoordinator() -> WorkbenchSingleLineFieldCoordinator {
        WorkbenchSingleLineFieldCoordinator(handlers: makeHandlers(for: self))
    }

    func makeNSView(context: Context) -> WorkbenchNativeSingleLineTextField {
        let field = WorkbenchNativeSingleLineTextField()
        context.coordinator.textField = field
        field.delegate = context.coordinator
        field.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.setFocus(focused)
        }
        field.onClearBinding = { [weak coordinator = context.coordinator] in
            coordinator?.clearBoundText()
        }
        field.configure(with: self, isEnabled: isEnabled)
        field.stringValue = field.normalizeFullString(text)
        onBindTextField?(field)
        return field
    }

    func updateNSView(_ nsView: WorkbenchNativeSingleLineTextField, context: Context) {
        context.coordinator.handlers = makeHandlers(for: self)
        nsView.configure(with: self, isEnabled: isEnabled)
        onBindTextField?(nsView)
        if (nsView.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            let normalizedText = nsView.normalizeFullString(text)
            nsView.syncExternalText(
                normalizedText,
                preserveInitialSelection: nsView.preservesInitialAutofocusSelection
                    && nsView.isCurrentlyFocused,
                selectsAll: nsView.selectsAllOnAutofocus
            )
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: WorkbenchNativeSingleLineTextField,
        context: Context
    ) -> CGSize? {
        WorkbenchSingleLineInputSupport.sizeThatFits(proposal, for: nsView)
    }
}

@MainActor
private final class WeakAccessibilityTextInputHostReference {
    weak var host: (any WorkbenchAccessibilityTextInputHost)?
}

extension WorkbenchTextAreaContainerView: WorkbenchAccessibilityTextInputHost {
    var isAccessibilityTextInputFocused: Bool {
        isTextViewFirstResponder
    }
}

extension WorkbenchAccessibilityCoordinator {
    func syncTextInputActive(
        _ nodeID: String?,
        in scope: AccessibilityScope?,
        isActive: Bool
    ) {
        guard let nodeID, let scope else { return }
        setTextInputActive(nodeID, in: scope, isActive: isActive)
    }

    func bindTextInput(
        _ nodeID: String?,
        in scope: AccessibilityScope?,
        host: any WorkbenchAccessibilityTextInputHost,
        isEnabled: Bool,
        onWindowlessFocusChange: @escaping (Bool) -> Void
    ) {
        guard let nodeID, let scope else { return }
        registerTextInput(
            nodeID,
            in: scope,
            ownerToken: ObjectIdentifier(host),
            host: host,
            isEnabled: { isEnabled },
            setFocused: { [weak host] focused, selectsAll in
                if focused {
                    host?.focusFromAccessibility(selectsAll: selectsAll)
                } else {
                    host?.unfocusFromAccessibility()
                }
                if host?.window == nil {
                    onWindowlessFocusChange(focused && isEnabled)
                }
            },
            isCurrentlyFocused: { [weak host] in
                host?.isAccessibilityTextInputFocused == true
            }
        )
    }

    func unregisterTextInput(
        _ nodeID: String?,
        in scope: AccessibilityScope?,
        ownerToken: ObjectIdentifier? = nil
    ) {
        guard let nodeID, let scope else { return }
        unregisterTextInput(nodeID, in: scope, ownerToken: ownerToken)
    }
}

struct WorkbenchFormTextField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let validationMessage: String?
    var hintText: String? = nil
    var labelWeight: Font.Weight = .medium
    var labelLeadingPadding: CGFloat = WorkbenchControlMetrics.redesignFieldPaddingX
    var autofocus: Bool = false
    var maxCharacterCount: Int? = nil
    var accessibilityNodeID: String? = nil

    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope

    var body: some View {
        WorkbenchFormFieldContainer(
            label: label,
            validationMessage: validationMessage,
            hintText: hintText,
            labelWeight: labelWeight,
            labelLeadingPadding: labelLeadingPadding
        ) {
            WorkbenchSingleLineTextInput(
                placeholder: placeholder,
                text: $text,
                placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                textColor: isEnabled
                    ? WorkbenchRedesignColors.textPrimary
                    : WorkbenchRedesignColors.textDisabled,
                fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                autofocus: autofocus,
                isDialogField: accessibilityScope?.windowDomain == .mainDialog,
                accessibilityLabel: label,
                maxCharacterCount: maxCharacterCount,
                onFocusChange: {
                    isFocused = $0
                    workbenchAccessibility?.syncTextInputActive(
                        accessibilityNodeID,
                        in: accessibilityScope,
                        isActive: $0
                    )
                },
                onBindTextField: { field in
                    fieldRef.field = field
                    workbenchAccessibility?.bindTextInput(
                        accessibilityNodeID,
                        in: accessibilityScope,
                        host: field,
                        isEnabled: isEnabled
                    ) { isFocused = $0 }
                }
            )
            .workbenchSingleLineFieldContainer(
                fieldReference: fieldRef,
                hasError: validationMessage?.isEmpty == false,
                isFocused: isFocused,
                isEnabled: isEnabled,
                accessibilityNodeID: accessibilityNodeID
            )
        }
        .onDisappear {
            workbenchAccessibility?.unregisterTextInput(
                accessibilityNodeID,
                in: accessibilityScope,
                ownerToken: fieldRef.field.map(ObjectIdentifier.init)
            )
        }
    }
}

struct WorkbenchFormTextArea: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let validationMessage: String?
    /// The box's height comes from the layout it sits in.
    let height: CGFloat
    var autofocus: Bool = false
    var accessibilityNodeID: String? = nil

    @State private var isFocused = false
    @State private var hostRef = WeakAccessibilityTextInputHostReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope

    var body: some View {
        WorkbenchFormFieldContainer(
            label: label,
            validationMessage: validationMessage
        ) {
            WorkbenchTextAreaInput(
                text: $text,
                placeholder: placeholder,
                autofocus: autofocus,
                isDialogField: accessibilityScope?.windowDomain == .mainDialog,
                onFocusChange: {
                    isFocused = $0
                    workbenchAccessibility?.syncTextInputActive(
                        accessibilityNodeID,
                        in: accessibilityScope,
                        isActive: $0
                    )
                },
                onBindContainerView: { container in
                    hostRef.host = container
                    workbenchAccessibility?.bindTextInput(
                        accessibilityNodeID,
                        in: accessibilityScope,
                        host: container,
                        isEnabled: isEnabled
                    ) { isFocused = $0 }
                }
            )
            .frame(height: height)
            .workbenchFormFieldChrome(
                hasError: validationMessage?.isEmpty == false,
                isFocused: isFocused,
                isEnabled: isEnabled
            )
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                isEnabled: isEnabled,
                isTextInput: true,
                cornerRadius: WorkbenchControlMetrics.redesignFieldRadius
            )
        }
        .onChange(of: isEnabled) { enabled in
            if !enabled, isFocused {
                isFocused = false
                workbenchAccessibility?.syncTextInputActive(
                    accessibilityNodeID,
                    in: accessibilityScope,
                    isActive: false
                )
            }
        }
        .onDisappear {
            workbenchAccessibility?.unregisterTextInput(
                accessibilityNodeID,
                in: accessibilityScope,
                ownerToken: hostRef.host.map(ObjectIdentifier.init)
            )
        }
    }
}

struct WorkbenchNumberField: View {
    struct DraftState: Equatable {
        private(set) var draft: String
        private(set) var lastSyncedValue: Double
        let allowsHundredths: Bool

        private func round(_ value: Double) -> Double {
            WorkbenchNumberField.roundedValue(value, allowsHundredths: allowsHundredths)
        }

        private func format(_ value: Double) -> String {
            WorkbenchNumberField.formatValue(value, allowsHundredths: allowsHundredths)
        }

        init(value: Double, allowsHundredths: Bool = false) {
            self.allowsHundredths = allowsHundredths
            let rounded = WorkbenchNumberField.roundedValue(value, allowsHundredths: allowsHundredths)
            self.draft = WorkbenchNumberField.formatValue(rounded, allowsHundredths: allowsHundredths)
            self.lastSyncedValue = rounded
        }

        func effectiveDraft(currentValue: Double, isFocused: Bool) -> String {
            let rounded = round(currentValue)
            let formatted = format(rounded)
            return (rounded != lastSyncedValue || (!isFocused && draft != formatted)) ? formatted : draft
        }

        mutating func applyEdit(_ rawDraft: String, minimum: Double, maximum: Double) -> Double? {
            let normalized = WorkbenchNumberField.normalizeDraft(
                rawDraft, maximum: maximum, allowsHundredths: allowsHundredths
            )
            draft = normalized
            guard !normalized.isEmpty, normalized != ".",
                  let parsed = Double(normalized), parsed.isFinite
            else { return nil }
            let rounded = round(parsed)
            guard rounded >= round(minimum) else { return nil }
            let clamped = min(rounded, round(maximum))
            lastSyncedValue = clamped
            return clamped
        }

        @discardableResult
        mutating func commit(currentValue: Double, minimum: Double, maximum: Double) -> Double? {
            let current = round(currentValue)
            if current != lastSyncedValue {
                draft = format(current)
                lastSyncedValue = current
                return nil
            }
            let lower = round(minimum)
            let upper = round(maximum)
            let normalized = WorkbenchNumberField.normalizeDraft(
                draft, maximum: upper, allowsHundredths: allowsHundredths
            )
            let resolved: Double
            if !normalized.isEmpty, normalized != ".",
               let parsed = Double(normalized), parsed.isFinite {
                resolved = min(max(round(parsed), lower), upper)
            } else {
                resolved = min(max(current, lower), upper)
            }
            draft = format(resolved)
            lastSyncedValue = resolved
            return resolved != current ? resolved : nil
        }

        mutating func syncExternalValue(_ newValue: Double, isFocused: Bool) {
            let rounded = round(newValue)
            let formatted = format(rounded)
            if rounded != lastSyncedValue || (!isFocused && draft != formatted) {
                draft = formatted
                lastSyncedValue = rounded
            }
        }

        @discardableResult
        mutating func commitAndStep(
            currentValue: Double,
            delta: Double,
            minimum: Double,
            maximum: Double
        ) -> Double {
            let lower = round(min(minimum, maximum))
            let upper = round(max(minimum, maximum))
            let current = round(currentValue)
            let base = commit(currentValue: current, minimum: lower, maximum: upper)
                ?? min(max(current, lower), upper)
            let next = WorkbenchNumberField.steppedValue(
                from: base, delta: delta, minimum: lower, maximum: upper, allowsHundredths: allowsHundredths
            )
            draft = format(next)
            lastSyncedValue = next
            return next
        }
    }

    @Binding var value: Double
    let minimum: Double
    let maximum: Double
    let step: Double
    let allowsHundredths: Bool
    var unit: String? = nil
    var accessibilityLabel: String = ""
    var accessibilityNodeID: String? = nil

    @State private var draftState: DraftState
    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope

    init(
        value: Binding<Int>,
        minimum: Int,
        maximum: Int,
        step: Int = 1,
        unit: String? = nil,
        accessibilityLabel: String = "",
        accessibilityNodeID: String? = nil
    ) {
        self.init(
            value: Binding<Double>(
                get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = Int($0.rounded()) }
            ),
            minimum: Double(minimum),
            maximum: Double(maximum),
            step: Double(max(1, step)),
            allowsHundredths: false,
            unit: unit,
            accessibilityLabel: accessibilityLabel,
            accessibilityNodeID: accessibilityNodeID
        )
    }

    init(
        value: Binding<Double>,
        minimum: Double,
        maximum: Double,
        step: Double,
        allowsHundredths: Bool = true,
        unit: String? = nil,
        accessibilityLabel: String = "",
        accessibilityNodeID: String? = nil
    ) {
        _value = value
        self.minimum = minimum
        self.maximum = maximum
        self.step = max(step, allowsHundredths ? 0.01 : 1)
        self.allowsHundredths = allowsHundredths
        self.unit = unit
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityNodeID = accessibilityNodeID
        _draftState = State(
            initialValue: DraftState(value: value.wrappedValue, allowsHundredths: allowsHundredths)
        )
    }

    static func roundedValue(_ value: Double, allowsHundredths: Bool) -> Double {
        guard value.isFinite else { return 0 }
        return allowsHundredths ? (value * 100).rounded() / 100 : value.rounded()
    }

    static func formatValue(_ value: Double, allowsHundredths: Bool = false) -> String {
        guard value.isFinite else { return "0" }
        guard allowsHundredths else { return String(Int(value.rounded())) }
        let hundredths = Int((value * 100).rounded())
        let whole = hundredths / 100
        let frac = abs(hundredths % 100)
        if frac == 0 { return "\(whole)" }
        if frac % 10 == 0 { return "\(whole).\(frac / 10)" }
        return frac < 10 ? "\(whole).0\(frac)" : "\(whole).\(frac)"
    }

    static func filterDraft(_ raw: String, allowsHundredths: Bool = false) -> String {
        var result = ""
        var seenDot = false
        var fractionCount = 0
        for ch in raw {
            if ch.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) }) { break }
            if ch == "." {
                if !allowsHundredths || seenDot { break }
                seenDot = true
                result.append(ch)
            } else if ch.isASCII, ("0"..."9").contains(ch) {
                if seenDot {
                    guard fractionCount < 2 else { continue }
                    fractionCount += 1
                }
                result.append(ch)
            }
        }
        return result
    }

    static func normalizeDraft(
        _ raw: String,
        maximum: Double,
        allowsHundredths: Bool = false
    ) -> String {
        let filtered = filterDraft(raw, allowsHundredths: allowsHundredths)
        guard !filtered.isEmpty, filtered != "." else { return filtered }
        guard let parsed = Double(filtered), parsed.isFinite, parsed <= maximum else {
            return formatValue(maximum, allowsHundredths: allowsHundredths)
        }
        return filtered
    }

    static func steppedValue(
        from currentValue: Double,
        delta: Double,
        minimum: Double,
        maximum: Double,
        allowsHundredths: Bool = false
    ) -> Double {
        let lower = roundedValue(min(minimum, maximum), allowsHundredths: allowsHundredths)
        let upper = roundedValue(max(minimum, maximum), allowsHundredths: allowsHundredths)
        let base = min(max(roundedValue(currentValue, allowsHundredths: allowsHundredths), lower), upper)
        return min(max(roundedValue(base + delta, allowsHundredths: allowsHundredths), lower), upper)
    }

    static func maxCharacterCount(
        minimum: Double,
        maximum: Double,
        allowsHundredths: Bool = false
    ) -> Int {
        let wholeDigits = max(
            String(Int(floor(abs(minimum)))).count,
            String(Int(floor(abs(maximum)))).count,
            1
        )
        return allowsHundredths ? wholeDigits + 3 : wholeDigits
    }

    static func measuredDigitsWidth(
        digitCount: Int,
        fontSize: CGFloat = WorkbenchControlMetrics.redesignFontSizeControl
    ) -> CGFloat {
        let count = max(0, digitCount)
        guard count > 0 else { return 0 }
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        let sample = String(repeating: "8", count: count)
        return ceil((sample as NSString).size(withAttributes: [.font: font]).width)
    }

    static func measuredUnitWidth(
        _ unit: String?,
        fontSize: CGFloat = WorkbenchControlMetrics.redesignFontSizeControl
    ) -> CGFloat {
        guard let unit, !unit.isEmpty else { return 0 }
        let font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        return ceil((unit as NSString).size(withAttributes: [.font: font]).width)
    }

    static func stepperTotalWidth(
        minimum: Double,
        maximum: Double,
        allowsHundredths: Bool = false,
        unit: String?
    ) -> CGFloat {
        let digitsWidth = measuredDigitsWidth(
            digitCount: maxCharacterCount(
                minimum: minimum,
                maximum: maximum,
                allowsHundredths: allowsHundredths
            )
        )
        let unitWidth = measuredUnitWidth(unit)
        let unitSectionWidth = unitWidth > 0 ? WorkbenchControlMetrics.redesignSpacing1 + unitWidth : 0
        return 2 * WorkbenchControlMetrics.redesignNumberStepperPadding
            + 2 * WorkbenchControlMetrics.redesignNumberStepperButtonSize
            + 2 * WorkbenchControlMetrics.redesignSpacing2
            + digitsWidth
            + unitSectionWidth
    }

    private var normalizedUnit: String? {
        unit.flatMap { $0.isEmpty ? nil : $0 }
    }

    private var roundedValue: Double {
        Self.roundedValue(value, allowsHundredths: allowsHundredths)
    }

    var body: some View {
        let currentValue = roundedValue
        let totalWidth = Self.stepperTotalWidth(
            minimum: minimum,
            maximum: maximum,
            allowsHundredths: allowsHundredths,
            unit: normalizedUnit
        )
        let decreaseEnabled = isEnabled
            && currentValue > Self.roundedValue(minimum, allowsHundredths: allowsHundredths)
        let increaseEnabled = isEnabled
            && currentValue < Self.roundedValue(maximum, allowsHundredths: allowsHundredths)
        let decreaseNodeID = accessibilityNodeID.map { "\($0).decrease" }
        let increaseNodeID = accessibilityNodeID.map { "\($0).increase" }

        HStack(spacing: 0) {
            WorkbenchNumberStepperButton(
                icon: .minus,
                isEnabled: decreaseEnabled,
                subOrder: 1,
                accessibilityNodeID: decreaseNodeID
            ) {
                performStep(delta: -step)
            }

            HStack(spacing: 0) {
                WorkbenchSingleLineTextInput(
                    placeholder: "",
                    text: Binding(
                        get: { draftState.effectiveDraft(currentValue: currentValue, isFocused: isFocused) },
                        set: { newDraft in
                            if let updatedValue = draftState.applyEdit(
                                newDraft,
                                minimum: minimum,
                                maximum: maximum
                            ), updatedValue != currentValue {
                                value = updatedValue
                            }
                        }
                    ),
                    placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                    textColor: isEnabled
                        ? WorkbenchRedesignColors.textPrimary
                        : WorkbenchRedesignColors.textDisabled,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                    alignment: .center,
                    usesMonospacedDigits: true,
                    accessibilityLabel: accessibilityLabel,
                    normalizeDraft: { raw in
                        Self.normalizeDraft(
                            raw,
                            maximum: maximum,
                            allowsHundredths: allowsHundredths
                        )
                    },
                    onFocusChange: {
                        isFocused = $0
                        workbenchAccessibility?.syncTextInputActive(
                            accessibilityNodeID,
                            in: accessibilityScope,
                            isActive: $0
                        )
                    },
                    onBindTextField: { field in
                        fieldRef.field = field
                        workbenchAccessibility?.bindTextInput(
                            accessibilityNodeID,
                            in: accessibilityScope,
                            host: field,
                            isEnabled: isEnabled
                        ) { isFocused = $0 }
                    },
                    onEditingEnded: commitDraft,
                    onSubmit: nil
                )
                .frame(maxWidth: .infinity)

                if let normalizedUnit {
                    Text(normalizedUnit)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeControl,
                            weight: .regular
                        ))
                        .foregroundStyle(
                            isEnabled
                                ? WorkbenchRedesignColors.textMuted
                                : WorkbenchRedesignColors.textDisabled
                        )
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.trailing, WorkbenchControlMetrics.redesignSpacing2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .overlay(
                WorkbenchSingleLineContainerOverlay(
                    fieldReference: fieldRef,
                    isEnabled: isEnabled
                )
            )

            WorkbenchNumberStepperButton(
                icon: .plus,
                isEnabled: increaseEnabled,
                subOrder: 2,
                accessibilityNodeID: increaseNodeID
            ) {
                performStep(delta: step)
            }
        }
        .padding(.horizontal, WorkbenchControlMetrics.redesignNumberStepperPadding)
        .frame(
            width: totalWidth,
            height: WorkbenchControlMetrics.redesignFieldHeight
        )
        .background(
            Color.clear
                .workbenchFormFieldChrome(
                    isFocused: isFocused,
                    isEnabled: isEnabled
                )
        )
        .workbenchControlAccessibility(
            nodeID: accessibilityNodeID,
            subOrder: 0,
            isEnabled: isEnabled,
            isTextInput: true,
            cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
            onActivate: {
                fieldRef.field?.focusFromAccessibility(selectsAll: true)
                return true
            }
        )
        .onAppear {
            draftState.syncExternalValue(currentValue, isFocused: isFocused)
        }
        .onDisappear {
            commitDraft()
            workbenchAccessibility?.unregisterTextInput(
                accessibilityNodeID,
                in: accessibilityScope,
                ownerToken: fieldRef.field.map(ObjectIdentifier.init)
            )
        }
        .onChange(of: currentValue) { newValue in
            draftState.syncExternalValue(newValue, isFocused: isFocused)
        }
        .onChange(of: isFocused) { focused in
            if !focused {
                draftState.syncExternalValue(currentValue, isFocused: false)
            }
        }
        .onChange(of: isEnabled) { enabled in
            if !enabled {
                commitDraft()
                unfocusTextFieldIfNeeded()
            }
        }
    }

    private func commitDraft() {
        let currentValue = roundedValue
        if let updatedValue = draftState.commit(
            currentValue: currentValue,
            minimum: minimum,
            maximum: maximum
        ), updatedValue != currentValue {
            value = updatedValue
        }
    }

    private func performStep(delta: Double) {
        guard isEnabled else {
            return
        }
        unfocusTextFieldIfNeeded()
        let currentValue = roundedValue
        let nextValue = draftState.commitAndStep(
            currentValue: currentValue,
            delta: delta,
            minimum: minimum,
            maximum: maximum
        )
        if nextValue != currentValue {
            value = nextValue
        }
    }

    private func unfocusTextFieldIfNeeded() {
        let wasFocused = isFocused || fieldRef.field?.isCurrentlyFocused == true
        if let field = fieldRef.field, field.isCurrentlyFocused {
            _ = field.window?.makeFirstResponder(nil)
        }
        if isFocused {
            isFocused = false
        }
        if wasFocused {
            workbenchAccessibility?.syncTextInputActive(
                accessibilityNodeID,
                in: accessibilityScope,
                isActive: false
            )
        }
    }
}

private struct WorkbenchNumberStepperButton: View {
    let icon: AppIcon
    let isEnabled: Bool
    let subOrder: Int
    let accessibilityNodeID: String?
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            AppIconImage(
                icon,
                size: WorkbenchControlMetrics.redesignNumberStepperIconSize
            )
            .foregroundStyle(
                isEnabled
                    ? WorkbenchRedesignColors.textSecondary
                    : WorkbenchRedesignColors.textDisabled
            )
            .frame(
                width: WorkbenchControlMetrics.redesignNumberStepperButtonSize,
                height: WorkbenchControlMetrics.redesignNumberStepperButtonSize
            )
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignNumberStepperButtonRadius,
                    style: .continuous
                )
                .fill(backgroundColor)
            )
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                subOrder: subOrder,
                isEnabled: isEnabled,
                cornerRadius: WorkbenchControlMetrics.redesignNumberStepperButtonRadius,
                onActivate: {
                    guard isEnabled else { return false }
                    action()
                    return true
                }
            )
            .contentShape(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignNumberStepperButtonRadius,
                    style: .continuous
                )
            )
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .disabled(!isEnabled)
        .focusable(false)
        .onPointerHover { isHovered = $0 }
        .onChange(of: isEnabled) { enabled in
            if !enabled {
                isPressed = false
            }
        }
    }

    private var backgroundColor: Color {
        guard isEnabled else {
            return Color.clear
        }
        if isPressed {
            return WorkbenchRedesignColors.bgPressed
        }
        if isHovered {
            return WorkbenchRedesignColors.bgHover
        }
        return Color.clear
    }
}

/// The label above or beside a form field.
struct WorkbenchFormLabel: View {
    let text: String
    var weight: Font.Weight = .medium
    var lineLimit: Int? = nil

    var body: some View {
        WorkbenchSelectableText(
            text,
            fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: weight,
            color: WorkbenchRedesignColors.textPrimary,
            lineLimit: lineLimit,
            alignment: .leading
        )
        .fixedSize(horizontal: lineLimit == 1, vertical: true)
    }
}

private struct WorkbenchFormFieldContainer<Content: View>: View {
    let label: String
    let validationMessage: String?
    var hintText: String? = nil
    var labelWeight: Font.Weight = .medium
    var labelLeadingPadding: CGFloat = WorkbenchControlMetrics.redesignFieldPaddingX
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing2) {
            WorkbenchFormLabel(text: label, weight: labelWeight)
                .padding(.leading, labelLeadingPadding)

            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                content

                WorkbenchValidationMessage(
                    text: validationMessage,
                    hintText: hintText
                )
            }
        }
    }
}

private struct WorkbenchDialogFormRow<Content: View, TrailingAccessory: View>: View {
    let label: String
    let validationMessage: String?
    let reservesValidationLine: Bool
    var accessibilityIdentifier: String? = nil
    @ViewBuilder let content: Content
    @ViewBuilder let trailingAccessory: TrailingAccessory

    var body: some View {
        GridRow(alignment: .top) {
            WorkbenchFormLabel(text: label, lineLimit: 1)
                .frame(
                    height: WorkbenchControlMetrics.redesignFieldHeight,
                    alignment: .leading
                )

            if let accessibilityIdentifier {
                fieldColumn.accessibilityIdentifier(accessibilityIdentifier)
            } else {
                fieldColumn
            }
        }
    }

    private var fieldColumn: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
            if TrailingAccessory.self == EmptyView.self {
                content
            } else {
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                    content
                    trailingAccessory
                }
            }

            WorkbenchValidationMessage(
                text: validationMessage,
                reservesLine: reservesValidationLine
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Text Field's Validation Message / optional inline hint below the field.
/// Keeps at least one line when `reservesLine` is true so single-line messages
/// never jump the layout, and wraps naturally across lines without truncation.
struct WorkbenchValidationMessage: View {
    let text: String?
    var hintText: String? = nil
    var reservesLine: Bool = true
    var expandsToMaxWidth: Bool = true
    var minWidth: CGFloat? = nil

    @ViewBuilder
    var body: some View {
        let validationText = text?.isEmpty == false ? text : nil
        let displayedText = validationText ?? (hintText?.isEmpty == false ? hintText : nil)
        let hasDisplayedText = displayedText != nil
        if reservesLine || hasDisplayedText {
            let label = WorkbenchSelectableText(
                displayedText ?? "\u{00A0}",
                fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                weight: .regular,
                color: validationText != nil
                    ? WorkbenchRedesignColors.dangerText
                    : WorkbenchRedesignColors.textMuted,
                lineLimit: nil,
                alignment: .leading,
                isSelectable: hasDisplayedText
            )
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, WorkbenchControlMetrics.redesignFieldPaddingX)

            if expandsToMaxWidth {
                label
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(!hasDisplayedText)
            } else {
                label
                    .frame(minWidth: minWidth, alignment: .leading)
                    .accessibilityHidden(!hasDisplayedText)
            }
        }
    }
}

extension View {
    /// Text Field's container: surface fill and the border for its Default,
    /// Focused, Error, and Disabled states.
    func workbenchFormFieldChrome(
        hasError: Bool = false,
        isFocused: Bool,
        isEnabled: Bool = true
    ) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
            style: .continuous
        )
        return background(
            shape.fill(
                isEnabled
                    ? WorkbenchRedesignColors.bgControl
                    : WorkbenchRedesignColors.bgDisabled
            )
        )
        .overlay(
            shape.strokeBorder(
                isEnabled
                    ? (hasError
                        ? WorkbenchRedesignColors.dangerText
                        : (isFocused
                            ? WorkbenchRedesignColors.borderFocus
                            : WorkbenchRedesignColors.borderControl))
                    : WorkbenchRedesignColors.borderDisabled,
                lineWidth: (isEnabled && isFocused && !hasError)
                    ? WorkbenchControlMetrics.redesignFocusBorderWidth
                    : WorkbenchControlMetrics.redesignControlBorderWidth
            )
        )
    }

    func workbenchSingleLineFieldContainer(
        fieldReference: WorkbenchSingleLineFieldReference,
        hasError: Bool = false,
        isFocused: Bool,
        isEnabled: Bool = true,
        accessibilityNodeID: String? = nil
    ) -> some View {
        padding(.horizontal, WorkbenchControlMetrics.redesignFieldPaddingX)
            .frame(height: WorkbenchControlMetrics.redesignFieldHeight)
            .workbenchFormFieldChrome(
                hasError: hasError,
                isFocused: isFocused,
                isEnabled: isEnabled
            )
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                isEnabled: isEnabled,
                isTextInput: true,
                cornerRadius: WorkbenchControlMetrics.redesignFieldRadius
            )
            .overlay(
                WorkbenchSingleLineContainerOverlay(
                    fieldReference: fieldReference,
                    isEnabled: isEnabled
                )
            )
    }
}

struct WorkbenchDialogFormTextField<TrailingAccessory: View>: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var validationMessage: String? = nil
    var reservesValidationLine: Bool = false
    var showsErrorBorder: Bool = true
    var autofocus: Bool = false
    var maxCharacterCount: Int? = nil
    var normalizeDraft: ((String) -> String)? = nil
    var accessibilityNodeID: String? = nil
    var accessibilityIdentifier: String? = nil
    var onSubmit: (() -> Void)? = nil
    @ViewBuilder var trailingAccessory: () -> TrailingAccessory

    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope

    var body: some View {
        WorkbenchDialogFormRow(
            label: label,
            validationMessage: validationMessage,
            reservesValidationLine: reservesValidationLine,
            accessibilityIdentifier: accessibilityIdentifier,
            content: {
                WorkbenchSingleLineTextInput(
                    placeholder: placeholder,
                    text: $text,
                    placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                    textColor: isEnabled
                        ? WorkbenchRedesignColors.textPrimary
                        : WorkbenchRedesignColors.textDisabled,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                    autofocus: autofocus,
                    isDialogField: true,
                    accessibilityLabel: label,
                    maxCharacterCount: maxCharacterCount,
                    normalizeDraft: normalizeDraft,
                    onFocusChange: {
                        isFocused = $0
                        workbenchAccessibility?.syncTextInputActive(
                            accessibilityNodeID,
                            in: accessibilityScope,
                            isActive: $0
                        )
                    },
                    onBindTextField: { field in
                        fieldRef.field = field
                        workbenchAccessibility?.bindTextInput(
                            accessibilityNodeID,
                            in: accessibilityScope,
                            host: field,
                            isEnabled: isEnabled
                        ) { isFocused = $0 }
                    },
                    onSubmit: onSubmit
                )
                .workbenchSingleLineFieldContainer(
                    fieldReference: fieldRef,
                    hasError: showsErrorBorder && validationMessage != nil,
                    isFocused: isFocused,
                    isEnabled: isEnabled,
                    accessibilityNodeID: accessibilityNodeID
                )
                .onDisappear {
                    workbenchAccessibility?.unregisterTextInput(
                        accessibilityNodeID,
                        in: accessibilityScope,
                        ownerToken: fieldRef.field.map(ObjectIdentifier.init)
                    )
                }
            },
            trailingAccessory: trailingAccessory
        )
    }
}

extension WorkbenchDialogFormTextField where TrailingAccessory == EmptyView {
    init(
        label: String,
        placeholder: String,
        text: Binding<String>,
        validationMessage: String? = nil,
        reservesValidationLine: Bool = false,
        showsErrorBorder: Bool = true,
        autofocus: Bool = false,
        maxCharacterCount: Int? = nil,
        normalizeDraft: ((String) -> String)? = nil,
        accessibilityNodeID: String? = nil,
        accessibilityIdentifier: String? = nil,
        onSubmit: (() -> Void)? = nil
    ) {
        self.init(
            label: label,
            placeholder: placeholder,
            text: text,
            validationMessage: validationMessage,
            reservesValidationLine: reservesValidationLine,
            showsErrorBorder: showsErrorBorder,
            autofocus: autofocus,
            maxCharacterCount: maxCharacterCount,
            normalizeDraft: normalizeDraft,
            accessibilityNodeID: accessibilityNodeID,
            accessibilityIdentifier: accessibilityIdentifier,
            onSubmit: onSubmit,
            trailingAccessory: { EmptyView() }
        )
    }
}

struct WorkbenchDialogFormPasswordField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var validationMessage: String? = nil
    var reservesValidationLine: Bool = false
    var showsErrorBorder: Bool = false
    var maxCharacterCount: Int? = nil
    var accessibilityNodeID: String? = nil
    var accessibilityIdentifier: String? = nil
    var onSubmit: (() -> Void)?

    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope

    var body: some View {
        WorkbenchDialogFormRow(
            label: label,
            validationMessage: validationMessage,
            reservesValidationLine: reservesValidationLine,
            accessibilityIdentifier: accessibilityIdentifier,
            content: {
                WorkbenchSecureSingleLineInput(
                    text: $text,
                    placeholder: placeholder,
                    isDialogField: true,
                    maxCharacterCount: maxCharacterCount,
                    accessibilityLabel: label,
                    onFocusChange: {
                        isFocused = $0
                        workbenchAccessibility?.syncTextInputActive(
                            accessibilityNodeID,
                            in: accessibilityScope,
                            isActive: $0
                        )
                    },
                    onBindSecureField: { field in
                        fieldRef.field = field
                        workbenchAccessibility?.bindTextInput(
                            accessibilityNodeID,
                            in: accessibilityScope,
                            host: field,
                            isEnabled: isEnabled
                        ) { isFocused = $0 }
                    },
                    onSubmit: onSubmit
                )
                .workbenchSingleLineFieldContainer(
                    fieldReference: fieldRef,
                    hasError: showsErrorBorder && validationMessage != nil,
                    isFocused: isFocused,
                    isEnabled: isEnabled,
                    accessibilityNodeID: accessibilityNodeID
                )
                .onDisappear {
                    workbenchAccessibility?.unregisterTextInput(
                        accessibilityNodeID,
                        in: accessibilityScope,
                        ownerToken: fieldRef.field.map(ObjectIdentifier.init)
                    )
                }
            },
            trailingAccessory: { EmptyView() }
        )
    }
}
