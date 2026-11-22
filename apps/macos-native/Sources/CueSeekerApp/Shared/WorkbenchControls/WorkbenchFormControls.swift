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
                preserveInitialSelection: nsView.preservesInitialAutofocusSelection && nsView.isCurrentlyFocused,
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
    func isTextInputAccessibilityFocused(
        _ key: AccessibilityTextInputKey?,
        dialogID: WorkbenchDialogAccessibilityID? = nil
    ) -> Bool {
        guard let key else { return false }
        switch key {
        case .dialog(let kind):
            return isDialogFocused(kind.dialogTarget, dialogID: dialogID)
        case .settings(let kind):
            return isSettingsFocused(kind.settingsTarget)
        }
    }

    func syncTextInputActive(_ key: AccessibilityTextInputKey?, isActive: Bool) {
        guard let key else { return }
        setTextInputActive(key, isActive: isActive)
    }

    func bindTextInput(
        _ key: AccessibilityTextInputKey?,
        host: any WorkbenchAccessibilityTextInputHost,
        isEnabled: Bool,
        onWindowlessFocusChange: @escaping (Bool) -> Void
    ) {
        guard let key else { return }
        registerTextInput(
            key,
            ownerToken: ObjectIdentifier(host),
            setFocused: { [weak host] focused in
                if focused {
                    host?.focusFromAccessibility()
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
}

struct WorkbenchFormTextField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let validationMessage: String?
    var dialogInputKind: WorkbenchDialogTextInputKind? = nil

    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.workbenchDialogID) private var workbenchDialogID

    var body: some View {
        let accessibilityKey = dialogInputKind.map(AccessibilityTextInputKey.dialog)
        WorkbenchAccessibilityReader { accessibility in
            let isAccessibilityFocused = accessibility?.isTextInputAccessibilityFocused(
                accessibilityKey,
                dialogID: workbenchDialogID
            ) == true
            WorkbenchFormFieldContainer(
                label: label,
                validationMessage: validationMessage
            ) {
                WorkbenchSingleLineTextInput(
                    placeholder: placeholder,
                    text: $text,
                    placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                    textColor: isEnabled
                        ? WorkbenchRedesignColors.textPrimary
                        : WorkbenchRedesignColors.textDisabled,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                    isDialogField: dialogInputKind != nil,
                    accessibilityLabel: label,
                    onFocusChange: {
                        isFocused = $0
                        workbenchAccessibility?.syncTextInputActive(accessibilityKey, isActive: $0)
                    },
                    onBindTextField: { field in
                        fieldRef.field = field
                        workbenchAccessibility?.bindTextInput(
                            accessibilityKey,
                            host: field,
                            isEnabled: isEnabled
                        ) { isFocused = $0 }
                    }
                )
                .workbenchSingleLineFieldContainer(
                    fieldReference: fieldRef,
                    hasError: validationMessage != nil,
                    isFocused: isFocused,
                    isEnabled: isEnabled,
                    isAccessibilityFocused: isAccessibilityFocused
                )
            }
        }
        .onDisappear {
            if let accessibilityKey {
                workbenchAccessibility?.unregisterTextInput(
                    accessibilityKey,
                    ownerToken: fieldRef.field.map(ObjectIdentifier.init)
                )
            }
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
    var dialogInputKind: WorkbenchDialogTextInputKind? = nil

    @State private var isFocused = false
    @State private var hostRef = WeakAccessibilityTextInputHostReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.workbenchDialogID) private var workbenchDialogID

    var body: some View {
        let accessibilityKey = dialogInputKind.map(AccessibilityTextInputKey.dialog)
        WorkbenchAccessibilityReader { accessibility in
            let isAccessibilityFocused = accessibility?.isTextInputAccessibilityFocused(
                accessibilityKey,
                dialogID: workbenchDialogID
            ) == true
            WorkbenchFormFieldContainer(
                label: label,
                validationMessage: validationMessage
            ) {
                WorkbenchTextAreaInput(
                    text: $text,
                    placeholder: placeholder,
                    isDialogField: dialogInputKind != nil,
                    onFocusChange: {
                        isFocused = $0
                        workbenchAccessibility?.syncTextInputActive(accessibilityKey, isActive: $0)
                    },
                    onBindContainerView: { container in
                        hostRef.host = container
                        workbenchAccessibility?.bindTextInput(
                            accessibilityKey,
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
                .workbenchAccessibilityFocusRing(
                    isFocused: isAccessibilityFocused,
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius
                )
            }
        }
        .onDisappear {
            if let accessibilityKey {
                workbenchAccessibility?.unregisterTextInput(
                    accessibilityKey,
                    ownerToken: hostRef.host.map(ObjectIdentifier.init)
                )
            }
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
    }

    @Binding var value: Int
    let minimum: Int
    let maximum: Int
    var placeholder: String = ""
    var unit: String? = nil
    var settingsInputKind: SettingsTextInputKind? = nil

    @State private var draftState: DraftState
    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    init(
        value: Binding<Int>,
        minimum: Int,
        maximum: Int,
        placeholder: String = "",
        unit: String? = nil,
        settingsInputKind: SettingsTextInputKind? = nil
    ) {
        _value = value
        self.minimum = minimum
        self.maximum = maximum
        self.placeholder = placeholder
        self.unit = unit
        self.settingsInputKind = settingsInputKind
        _draftState = State(initialValue: DraftState(value: value.wrappedValue))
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

    var body: some View {
        let accessibilityKey = settingsInputKind.map(AccessibilityTextInputKey.settings)
        WorkbenchAccessibilityReader { accessibility in
            let isAccessibilityFocused = accessibility?.isTextInputAccessibilityFocused(accessibilityKey) == true
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                WorkbenchSingleLineTextInput(
                    placeholder: placeholder,
                    text: Binding(
                        get: { draftState.effectiveDraft(currentValue: value, isFocused: isFocused) },
                        set: { newDraft in
                            if let updatedValue = draftState.applyEdit(
                                newDraft,
                                minimum: minimum,
                                maximum: maximum
                            ), updatedValue != value {
                                value = updatedValue
                            }
                        }
                    ),
                    placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                    textColor: isEnabled
                        ? WorkbenchRedesignColors.textPrimary
                        : WorkbenchRedesignColors.textDisabled,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                    alignment: .right,
                    usesMonospacedDigits: true,
                    accessibilityLabel: placeholder,
                    normalizeDraft: { raw in
                        Self.normalizeIntegerDraft(raw, maximum: maximum)
                    },
                    onFocusChange: {
                        isFocused = $0
                        workbenchAccessibility?.syncTextInputActive(accessibilityKey, isActive: $0)
                    },
                    onBindTextField: { field in
                        fieldRef.field = field
                        workbenchAccessibility?.bindTextInput(
                            accessibilityKey,
                            host: field,
                            isEnabled: isEnabled
                        ) { isFocused = $0 }
                    },
                    onEditingEnded: commitDraft,
                    onSubmit: nil
                )

                if let unit {
                    Text(unit)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeControl,
                            weight: .regular
                        ))
                        .foregroundStyle(
                            isEnabled
                                ? WorkbenchRedesignColors.textMuted
                                : WorkbenchRedesignColors.textDisabled
                        )
                        .fixedSize()
                }
            }
            .workbenchSingleLineFieldContainer(
                fieldReference: fieldRef,
                isFocused: isFocused,
                isEnabled: isEnabled,
                isAccessibilityFocused: isAccessibilityFocused
            )
        }
        .onAppear {
            draftState.syncExternalValue(value, isFocused: isFocused)
        }
        .onDisappear {
            commitDraft()
            if let accessibilityKey {
                workbenchAccessibility?.unregisterTextInput(
                    accessibilityKey,
                    ownerToken: fieldRef.field.map(ObjectIdentifier.init)
                )
            }
        }
        .onChange(of: value) { newValue in
            draftState.syncExternalValue(newValue, isFocused: isFocused)
        }
        .onChange(of: isFocused) { focused in
            if !focused {
                draftState.syncExternalValue(value, isFocused: false)
            }
        }
    }

    private func commitDraft() {
        if let updatedValue = draftState.commit(
            currentValue: value,
            minimum: minimum,
            maximum: maximum
        ), updatedValue != value {
            value = updatedValue
        }
    }
}

/// The label above a form field, and above the rename dialog's current name.
struct WorkbenchFormLabel: View {
    let text: String

    var body: some View {
        WorkbenchSelectableText(
            text,
            fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .medium,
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
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing2) {
            WorkbenchFormLabel(text: label)
                .padding(.leading, WorkbenchControlMetrics.redesignFieldPaddingX)

            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                content

                WorkbenchValidationMessage(text: validationMessage)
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

/// Text Field's Validation Message: one line below the field, kept when
/// `reservesLine` is true so the dialog never jumps when a message comes.
struct WorkbenchValidationMessage: View {
    let text: String?
    var reservesLine: Bool = true
    var expandsToMaxWidth: Bool = true
    var minWidth: CGFloat? = nil

    private var hasText: Bool {
        guard let text else { return false }
        return !text.isEmpty
    }

    @ViewBuilder
    var body: some View {
        if reservesLine || hasText {
            let label = WorkbenchSelectableText(
                hasText ? (text ?? "\u{00A0}") : "\u{00A0}",
                fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                weight: .regular,
                color: WorkbenchRedesignColors.dangerText,
                lineLimit: 1,
                truncationMode: .tail,
                isSelectable: hasText
            )
            .padding(.leading, WorkbenchControlMetrics.redesignFieldPaddingX)

            if expandsToMaxWidth {
                label
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(!hasText)
            } else {
                label
                    .fixedSize()
                    .frame(minWidth: minWidth, alignment: .leading)
                    .accessibilityHidden(!hasText)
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
                lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
            )
        )
    }

    func workbenchSingleLineFieldContainer(
        fieldReference: WorkbenchSingleLineFieldReference,
        hasError: Bool = false,
        isFocused: Bool,
        isEnabled: Bool = true,
        isAccessibilityFocused: Bool = false
    ) -> some View {
        padding(.horizontal, WorkbenchControlMetrics.redesignFieldPaddingX)
            .frame(height: WorkbenchControlMetrics.redesignFieldHeight)
            .workbenchFormFieldChrome(
                hasError: hasError,
                isFocused: isFocused,
                isEnabled: isEnabled
            )
            .workbenchAccessibilityFocusRing(
                isFocused: isAccessibilityFocused,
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
    var normalizeDraft: ((String) -> String)? = nil
    var dialogInputKind: WorkbenchDialogTextInputKind? = nil
    var onSubmit: (() -> Void)? = nil
    @ViewBuilder var trailingAccessory: () -> TrailingAccessory

    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.workbenchDialogID) private var workbenchDialogID

    var body: some View {
        let accessibilityKey = dialogInputKind.map(AccessibilityTextInputKey.dialog)
        WorkbenchAccessibilityReader { accessibility in
            let isAccessibilityFocused = accessibility?.isTextInputAccessibilityFocused(
                accessibilityKey,
                dialogID: workbenchDialogID
            ) == true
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
                        normalizeDraft: normalizeDraft,
                        onFocusChange: {
                            isFocused = $0
                            workbenchAccessibility?.syncTextInputActive(accessibilityKey, isActive: $0)
                        },
                        onBindTextField: { field in
                            fieldRef.field = field
                            workbenchAccessibility?.bindTextInput(
                                accessibilityKey,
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
                        isAccessibilityFocused: isAccessibilityFocused
                    )
                },
                trailingAccessory: trailingAccessory
            )
        }
        .onDisappear {
            if let accessibilityKey {
                workbenchAccessibility?.unregisterTextInput(
                    accessibilityKey,
                    ownerToken: fieldRef.field.map(ObjectIdentifier.init)
                )
            }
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
        normalizeDraft: ((String) -> String)? = nil,
        dialogInputKind: WorkbenchDialogTextInputKind? = nil,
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
            normalizeDraft: normalizeDraft,
            dialogInputKind: dialogInputKind,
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
    var dialogInputKind: WorkbenchDialogTextInputKind? = nil
    var onSubmit: (() -> Void)?

    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.workbenchDialogID) private var workbenchDialogID

    var body: some View {
        let accessibilityKey = dialogInputKind.map(AccessibilityTextInputKey.dialog)
        WorkbenchAccessibilityReader { accessibility in
            let isAccessibilityFocused = accessibility?.isTextInputAccessibilityFocused(
                accessibilityKey,
                dialogID: workbenchDialogID
            ) == true
            WorkbenchDialogFormRow(
                label: label,
                validationMessage: validationMessage,
                reservesValidationLine: reservesValidationLine,
                content: {
                    WorkbenchSecureSingleLineInput(
                        text: $text,
                        placeholder: placeholder,
                        isDialogField: dialogInputKind != nil,
                        accessibilityLabel: label,
                        onFocusChange: {
                            isFocused = $0
                            workbenchAccessibility?.syncTextInputActive(accessibilityKey, isActive: $0)
                        },
                        onBindSecureField: { field in
                            fieldRef.field = field
                            workbenchAccessibility?.bindTextInput(
                                accessibilityKey,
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
                        isAccessibilityFocused: isAccessibilityFocused
                    )
                },
                trailingAccessory: { EmptyView() }
            )
        }
        .onDisappear {
            if let accessibilityKey {
                workbenchAccessibility?.unregisterTextInput(
                    accessibilityKey,
                    ownerToken: fieldRef.field.map(ObjectIdentifier.init)
                )
            }
        }
    }
}
