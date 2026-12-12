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
                hasError: validationMessage != nil,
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
        private(set) var lastSyncedValue: Int

        init(value: Int) {
            self.draft = String(value)
            self.lastSyncedValue = value
        }

        func effectiveDraft(currentValue: Int, isFocused: Bool) -> String {
            if currentValue != lastSyncedValue || (!isFocused && draft != String(currentValue)) {
                return String(currentValue)
            }
            return draft
        }

        mutating func applyEdit(
            _ rawDraft: String,
            minimum: Int,
            maximum: Int
        ) -> Int? {
            let normalized = WorkbenchNumberField.normalizeIntegerDraft(rawDraft, maximum: maximum)
            draft = normalized
            guard !normalized.isEmpty,
                  let parsed = Int(normalized),
                  parsed >= minimum
            else {
                return nil
            }
            let clamped = min(parsed, maximum)
            lastSyncedValue = clamped
            return clamped
        }

        @discardableResult
        mutating func commit(
            currentValue: Int,
            minimum: Int,
            maximum: Int
        ) -> Int? {
            if currentValue != lastSyncedValue {
                draft = String(currentValue)
                lastSyncedValue = currentValue
                return nil
            }
            let normalized = WorkbenchNumberField.normalizeIntegerDraft(draft, maximum: maximum)
            guard !normalized.isEmpty, let parsed = Int(normalized) else {
                let resolved = min(max(currentValue, minimum), maximum)
                draft = String(resolved)
                lastSyncedValue = resolved
                return resolved != currentValue ? resolved : nil
            }
            let clamped = min(max(parsed, minimum), maximum)
            draft = String(clamped)
            lastSyncedValue = clamped
            return clamped != currentValue ? clamped : nil
        }

        mutating func syncExternalValue(_ newValue: Int, isFocused: Bool) {
            if newValue != lastSyncedValue || (!isFocused && draft != String(newValue)) {
                draft = String(newValue)
                lastSyncedValue = newValue
            }
        }

        @discardableResult
        mutating func commitAndStep(
            currentValue: Int,
            delta: Int,
            minimum: Int,
            maximum: Int
        ) -> Int {
            let lower = min(minimum, maximum)
            let upper = max(minimum, maximum)
            let baseValue = commit(
                currentValue: currentValue,
                minimum: lower,
                maximum: upper
            ) ?? min(max(currentValue, lower), upper)
            let nextValue = WorkbenchNumberField.steppedValue(
                from: baseValue,
                delta: delta,
                minimum: lower,
                maximum: upper
            )
            draft = String(nextValue)
            lastSyncedValue = nextValue
            return nextValue
        }
    }

    struct DecimalDraftState: Equatable {
        private(set) var draft: String
        private(set) var lastSyncedValue: Double
        let maxFractionDigits: Int

        private func round(_ value: Double) -> Double {
            WorkbenchNumberField.roundedDecimal(value, maxFractionDigits: maxFractionDigits)
        }

        private func format(_ value: Double) -> String {
            WorkbenchNumberField.formatDecimal(value, maxFractionDigits: maxFractionDigits)
        }

        init(value: Double, maxFractionDigits: Int = 2) {
            let digits = max(0, maxFractionDigits)
            let rounded = WorkbenchNumberField.roundedDecimal(value, maxFractionDigits: digits)
            self.maxFractionDigits = digits
            self.draft = WorkbenchNumberField.formatDecimal(rounded, maxFractionDigits: digits)
            self.lastSyncedValue = rounded
        }

        func effectiveDraft(currentValue: Double, isFocused: Bool) -> String {
            let rounded = round(currentValue)
            let formatted = format(rounded)
            if rounded != lastSyncedValue || (!isFocused && draft != formatted) {
                return formatted
            }
            return draft
        }

        mutating func applyEdit(
            _ rawDraft: String,
            minimum: Double,
            maximum: Double
        ) -> Double? {
            let normalized = WorkbenchNumberField.normalizeDecimalDraft(
                rawDraft,
                maximum: maximum,
                maxFractionDigits: maxFractionDigits
            )
            draft = normalized
            guard !normalized.isEmpty,
                  normalized != ".",
                  let parsed = Double(normalized),
                  parsed.isFinite
            else {
                return nil
            }
            let rounded = round(parsed)
            let lower = round(minimum)
            let upper = round(maximum)
            guard rounded >= lower else {
                return nil
            }
            let clamped = min(rounded, upper)
            lastSyncedValue = clamped
            return clamped
        }

        @discardableResult
        mutating func commit(
            currentValue: Double,
            minimum: Double,
            maximum: Double
        ) -> Double? {
            let currentRounded = round(currentValue)
            if currentRounded != lastSyncedValue {
                draft = format(currentRounded)
                lastSyncedValue = currentRounded
                return nil
            }
            let lower = round(minimum)
            let upper = round(maximum)
            let normalized = WorkbenchNumberField.normalizeDecimalDraft(
                draft,
                maximum: upper,
                maxFractionDigits: maxFractionDigits
            )
            guard !normalized.isEmpty,
                  normalized != ".",
                  let parsed = Double(normalized),
                  parsed.isFinite
            else {
                let resolved = min(max(currentRounded, lower), upper)
                draft = format(resolved)
                lastSyncedValue = resolved
                return resolved != currentRounded ? resolved : nil
            }
            let clamped = min(max(round(parsed), lower), upper)
            draft = format(clamped)
            lastSyncedValue = clamped
            return clamped != currentRounded ? clamped : nil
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
            let currentRounded = round(currentValue)
            let baseValue = commit(
                currentValue: currentRounded,
                minimum: lower,
                maximum: upper
            ) ?? min(max(currentRounded, lower), upper)
            let nextValue = WorkbenchNumberField.steppedDecimalValue(
                from: baseValue,
                delta: delta,
                minimum: lower,
                maximum: upper,
                maxFractionDigits: maxFractionDigits
            )
            draft = format(nextValue)
            lastSyncedValue = nextValue
            return nextValue
        }
    }

    @Binding var value: Double
    let minimum: Double
    let maximum: Double
    let step: Double
    let maxFractionDigits: Int
    var unit: String? = nil
    var accessibilityLabel: String = ""
    var accessibilityNodeID: String? = nil

    @State private var draftState: DecimalDraftState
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
            maxFractionDigits: 0,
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
        maxFractionDigits: Int = 2,
        unit: String? = nil,
        accessibilityLabel: String = "",
        accessibilityNodeID: String? = nil
    ) {
        let digits = max(0, maxFractionDigits)
        _value = value
        self.minimum = minimum
        self.maximum = maximum
        self.step = max(step, pow(10.0, Double(-digits)))
        self.maxFractionDigits = digits
        self.unit = unit
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityNodeID = accessibilityNodeID
        _draftState = State(
            initialValue: DecimalDraftState(value: value.wrappedValue, maxFractionDigits: digits)
        )
    }

    static func filterIntegerDraft(_ raw: String) -> String {
        let prefix = raw.prefix { scalar in
            scalar != "." && !scalar.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) })
        }
        return String(prefix.filter { $0.isASCII && ("0"..."9").contains($0) })
    }

    static func normalizeIntegerDraft(_ raw: String, maximum: Int) -> String {
        let digitsOnly = filterIntegerDraft(raw)
        guard !digitsOnly.isEmpty else {
            return ""
        }
        if let parsed = Int(digitsOnly), parsed > maximum {
            return String(maximum)
        }
        if Int(digitsOnly) == nil {
            return String(maximum)
        }
        return digitsOnly
    }

    static func steppedValue(
        from currentValue: Int,
        delta: Int,
        minimum: Int,
        maximum: Int
    ) -> Int {
        let lower = min(minimum, maximum)
        let upper = max(minimum, maximum)
        let clampedCurrent = min(max(currentValue, lower), upper)
        let target: Int
        if delta > 0 {
            target = clampedCurrent > upper - delta ? upper : clampedCurrent + delta
        } else if delta < 0 {
            target = clampedCurrent < lower - delta ? lower : clampedCurrent + delta
        } else {
            target = clampedCurrent
        }
        return min(max(target, lower), upper)
    }

    static func roundedDecimal(_ value: Double, maxFractionDigits: Int = 2) -> Double {
        guard value.isFinite else { return 0 }
        let digits = max(0, maxFractionDigits)
        let scale = pow(10.0, Double(digits))
        return (value * scale).rounded() / scale
    }

    static func formatDecimal(_ value: Double, maxFractionDigits: Int = 2) -> String {
        guard value.isFinite else { return "0" }
        let digits = max(0, maxFractionDigits)
        if digits == 0 {
            return String(Int64(value.rounded()))
        }
        let scale = Int64(pow(10.0, Double(digits)).rounded())
        let scaled = Int64((value * Double(scale)).rounded())
        let sign = scaled < 0 ? "-" : ""
        let absScaled = scaled == Int64.min ? UInt64(Int64.max) + 1 : UInt64(abs(scaled))
        let uScale = UInt64(scale)
        let whole = absScaled / uScale
        let frac = absScaled % uScale
        if frac == 0 {
            return "\(sign)\(whole)"
        }
        var fracString = String(frac)
        if fracString.count < digits {
            fracString = String(repeating: "0", count: digits - fracString.count) + fracString
        }
        while fracString.last == "0" {
            fracString.removeLast()
        }
        return "\(sign)\(whole).\(fracString)"
    }

    static func filterDecimalDraft(_ raw: String, maxFractionDigits: Int = 2) -> String {
        let maxFrac = max(0, maxFractionDigits)
        var result = ""
        var seenDot = false
        var fractionCount = 0
        for ch in raw {
            if ch.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) }) {
                break
            }
            if ch == "." {
                if seenDot || maxFrac == 0 {
                    break
                }
                seenDot = true
                result.append(ch)
                continue
            }
            if ch.isASCII, ("0"..."9").contains(ch) {
                if seenDot {
                    guard fractionCount < maxFrac else {
                        continue
                    }
                    fractionCount += 1
                }
                result.append(ch)
            }
        }
        return result
    }

    static func normalizeDecimalDraft(
        _ raw: String,
        maximum: Double,
        maxFractionDigits: Int = 2
    ) -> String {
        let filtered = filterDecimalDraft(raw, maxFractionDigits: maxFractionDigits)
        guard !filtered.isEmpty, filtered != "." else {
            return filtered
        }
        if let parsed = Double(filtered), parsed.isFinite {
            if parsed > maximum {
                return formatDecimal(maximum, maxFractionDigits: maxFractionDigits)
            }
            return filtered
        }
        return formatDecimal(maximum, maxFractionDigits: maxFractionDigits)
    }

    static func steppedDecimalValue(
        from currentValue: Double,
        delta: Double,
        minimum: Double,
        maximum: Double,
        maxFractionDigits: Int = 2
    ) -> Double {
        let lower = roundedDecimal(min(minimum, maximum), maxFractionDigits: maxFractionDigits)
        let upper = roundedDecimal(max(minimum, maximum), maxFractionDigits: maxFractionDigits)
        let clampedCurrent = min(
            max(roundedDecimal(currentValue, maxFractionDigits: maxFractionDigits), lower),
            upper
        )
        let target = roundedDecimal(clampedCurrent + delta, maxFractionDigits: maxFractionDigits)
        return min(max(target, lower), upper)
    }

    static func maxDecimalCharacterCount(
        minimum: Double,
        maximum: Double,
        maxFractionDigits: Int = 2
    ) -> Int {
        let lower = min(minimum, maximum)
        let upper = max(minimum, maximum)
        let wholeDigits = max(
            String(Int64(floor(abs(lower)))).count,
            String(Int64(floor(abs(upper)))).count,
            1
        )
        let fractionDigits = max(0, maxFractionDigits)
        return fractionDigits > 0 ? wholeDigits + 1 + fractionDigits : wholeDigits
    }

    static func maxDigitCount(minimum: Int, maximum: Int) -> Int {
        max(String(abs(minimum)).count, String(abs(maximum)).count, 1)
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
        minimum: Int,
        maximum: Int,
        unit: String?
    ) -> CGFloat {
        stepperTotalWidth(
            digitCount: maxDigitCount(minimum: minimum, maximum: maximum),
            unit: unit
        )
    }

    static func stepperTotalWidth(
        minimum: Double,
        maximum: Double,
        maxFractionDigits: Int = 2,
        unit: String?
    ) -> CGFloat {
        stepperTotalWidth(
            digitCount: maxDecimalCharacterCount(
                minimum: minimum,
                maximum: maximum,
                maxFractionDigits: maxFractionDigits
            ),
            unit: unit
        )
    }

    private static func stepperTotalWidth(
        digitCount: Int,
        unit: String?
    ) -> CGFloat {
        let digitsWidth = measuredDigitsWidth(digitCount: digitCount)
        let unitWidth = measuredUnitWidth(unit)
        let unitSectionWidth = unitWidth > 0
            ? WorkbenchControlMetrics.redesignSpacing1 + unitWidth
            : 0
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
        Self.roundedDecimal(value, maxFractionDigits: maxFractionDigits)
    }

    var body: some View {
        let currentValue = roundedValue
        let totalWidth = Self.stepperTotalWidth(
            minimum: minimum,
            maximum: maximum,
            maxFractionDigits: maxFractionDigits,
            unit: normalizedUnit
        )
        let decreaseEnabled = isEnabled
            && currentValue > Self.roundedDecimal(minimum, maxFractionDigits: maxFractionDigits)
        let increaseEnabled = isEnabled
            && currentValue < Self.roundedDecimal(maximum, maxFractionDigits: maxFractionDigits)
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
                        Self.normalizeDecimalDraft(
                            raw,
                            maximum: maximum,
                            maxFractionDigits: maxFractionDigits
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

    var body: some View {
        WorkbenchSelectableText(
            text,
            fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: weight,
            color: WorkbenchRedesignColors.textPrimary,
            lineLimit: nil,
            alignment: .leading
        )
        .fixedSize(horizontal: false, vertical: true)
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
    @ViewBuilder let content: Content
    @ViewBuilder let trailingAccessory: TrailingAccessory

    var body: some View {
        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing3) {
            WorkbenchFormLabel(text: label)
                .frame(
                    width: WorkbenchControlMetrics.redesignFormLabelWidth,
                    height: WorkbenchControlMetrics.redesignFieldHeight,
                    alignment: .leading
                )

            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                if TrailingAccessory.self == EmptyView.self {
                    content
                } else {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                        content
                        trailingAccessory
                    }
                }

                WorkbenchValidationMessage(
                    text: validationMessage,
                    reservesLine: reservesValidationLine
                )
            }
        }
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
            },
            trailingAccessory: trailingAccessory
        )
        .onDisappear {
            workbenchAccessibility?.unregisterTextInput(
                accessibilityNodeID,
                in: accessibilityScope,
                ownerToken: fieldRef.field.map(ObjectIdentifier.init)
            )
        }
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
            },
            trailingAccessory: { EmptyView() }
        )
        .onDisappear {
            workbenchAccessibility?.unregisterTextInput(
                accessibilityNodeID,
                in: accessibilityScope,
                ownerToken: fieldRef.field.map(ObjectIdentifier.init)
            )
        }
    }
}
