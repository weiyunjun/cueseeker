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
    var focus: FocusState<Bool>.Binding? = nil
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

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WorkbenchNativeSingleLineTextField {
        let field = WorkbenchNativeSingleLineTextField()
        context.coordinator.textField = field
        let initialFocus = focus?.wrappedValue ?? false
        context.coordinator.lastObservedSwiftUIFocus = initialFocus
        field.delegate = context.coordinator
        field.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.setFocus(focused)
        }
        field.onClearBinding = { [weak coordinator = context.coordinator] in
            coordinator?.clearBoundText()
        }
        field.configure(with: self, isEnabled: isEnabled)
        field.stringValue = field.normalizeFullString(text)
        field.wantsFocusFromSwiftUI = initialFocus
        onBindTextField?(field)
        return field
    }

    func updateNSView(_ nsView: WorkbenchNativeSingleLineTextField, context: Context) {
        context.coordinator.parent = self
        nsView.configure(with: self, isEnabled: isEnabled)
        onBindTextField?(nsView)
        let normalizedText = nsView.normalizeFullString(text)
        nsView.syncExternalText(
            normalizedText,
            preserveInitialSelection: nsView.preservesInitialAutofocusSelection && nsView.isCurrentlyFocused,
            selectsAll: nsView.selectsAllOnAutofocus
        )

        if let focus {
            let swiftUIFocus = focus.wrappedValue
            if swiftUIFocus != context.coordinator.lastObservedSwiftUIFocus {
                context.coordinator.lastObservedSwiftUIFocus = swiftUIFocus
                nsView.wantsFocusFromSwiftUI = swiftUIFocus
            } else if !swiftUIFocus {
                nsView.wantsFocusFromSwiftUI = false
            }
        } else {
            nsView.wantsFocusFromSwiftUI = false
        }
        nsView.scheduleFocusSyncIfNeeded()
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: WorkbenchNativeSingleLineTextField,
        context: Context
    ) -> CGSize? {
        WorkbenchSingleLineInputSupport.sizeThatFits(proposal, for: nsView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: WorkbenchSingleLineTextInput
        weak var textField: WorkbenchNativeSingleLineTextField?
        var lastObservedSwiftUIFocus = false

        init(parent: WorkbenchSingleLineTextInput) {
            self.parent = parent
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            (obj.object as? WorkbenchNativeSingleLineTextField)?.applyTextStyleToCurrentEditor()
            setFocus(true)
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? WorkbenchNativeSingleLineTextField,
                  !field.isApplyingProgrammaticText
            else {
                return
            }
            let current = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
            let normalized = field.normalizeFullString(current)
            if let editor = field.currentEditor() as? NSTextView,
               !editor.hasMarkedText(),
               editor.string != normalized {
                let selection = editor.selectedRange()
                field.isApplyingProgrammaticText = true
                editor.string = normalized
                field.applyTextStyle(to: editor)
                let length = (normalized as NSString).length
                let clampedRange = NSRange(
                    location: min(selection.location, length),
                    length: 0
                )
                editor.setSelectedRange(clampedRange)
                editor.scrollRangeToVisible(clampedRange)
                field.isApplyingProgrammaticText = false
            }
            if parent.text != normalized {
                parent.text = normalized
                if !field.isApplyingClearAction {
                    PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
                }
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            setFocus(false)
            parent.onEditingEnded?()
            if let field = obj.object as? WorkbenchNativeSingleLineTextField {
                let normalized = field.normalizeFullString(parent.text)
                if field.stringValue != normalized {
                    field.stringValue = normalized
                    field.needsDisplay = true
                }
                field.updateEffectiveAlignment(for: field.stringValue)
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
                onSubmit: parent.onSubmit,
                onNormalizeAfterSubmit: { [weak self] in
                    guard let self,
                          let field = control as? WorkbenchNativeSingleLineTextField
                    else {
                        return
                    }
                    let normalized = field.normalizeFullString(self.parent.text)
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
                onMoveUp: parent.onMoveUp,
                onMoveDown: parent.onMoveDown,
                onCancel: parent.onCancel
            )
        }

        func clearBoundText() {
            if !parent.text.isEmpty {
                parent.text = ""
            }
        }

        func setFocus(_ focused: Bool) {
            textField?.wantsFocusFromSwiftUI = focused
            lastObservedSwiftUIFocus = focused
            parent.onFocusChange?(focused)
            if let focus = parent.focus, focus.wrappedValue != focused {
                focus.wrappedValue = focused
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, let field = self.textField else { return }
                let actualFocus = field.isCurrentlyFocused
                guard actualFocus == focused else { return }
                self.lastObservedSwiftUIFocus = actualFocus
                self.parent.onFocusChange?(actualFocus)
                if let focus = self.parent.focus, focus.wrappedValue != actualFocus {
                    focus.wrappedValue = actualFocus
                }
            }
        }
    }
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
        focus: FocusState<Bool>.Binding,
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
                    let effective = focused && isEnabled
                    onWindowlessFocusChange(effective)
                    focus.wrappedValue = effective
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
    let focus: FocusState<Bool>.Binding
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
                    focus: focus,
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
                            isEnabled: isEnabled,
                            focus: focus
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
    }
}

struct WorkbenchFormTextArea: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let validationMessage: String?
    let focus: FocusState<Bool>.Binding
    /// The box's height comes from the layout it sits in.
    let height: CGFloat
    var dialogInputKind: WorkbenchDialogTextInputKind? = nil

    @State private var isFocused = false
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
                    focus: focus,
                    onFocusChange: {
                        isFocused = $0
                        workbenchAccessibility?.syncTextInputActive(accessibilityKey, isActive: $0)
                    },
                    onBindContainerView: { container in
                        workbenchAccessibility?.bindTextInput(
                            accessibilityKey,
                            host: container,
                            isEnabled: isEnabled,
                            focus: focus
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
    }
}

struct WorkbenchNumberField: View {
    let placeholder: String
    @Binding var text: String
    let unit: String?
    let focus: FocusState<Bool>.Binding
    var normalizeDraft: ((String) -> String)? = nil
    var onEditingEnded: (() -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var settingsInputKind: SettingsTextInputKind? = nil

    @State private var isFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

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
                    text: $text,
                    placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                    textColor: isEnabled
                        ? WorkbenchRedesignColors.textPrimary
                        : WorkbenchRedesignColors.textDisabled,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                    alignment: .right,
                    usesMonospacedDigits: true,
                    focus: focus,
                    accessibilityLabel: placeholder,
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
                            isEnabled: isEnabled,
                            focus: focus
                        ) { isFocused = $0 }
                    },
                    onEditingEnded: onEditingEnded,
                    onSubmit: onSubmit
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

private struct WorkbenchDialogFormRow<Content: View>: View {
    let label: String
    let validationMessage: String?
    let reservesValidationLine: Bool
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing3) {
            WorkbenchFormLabel(text: label)
                .frame(
                    width: WorkbenchControlMetrics.redesignFormLabelWidth,
                    height: WorkbenchControlMetrics.redesignFieldHeight,
                    alignment: .leading
                )

            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                content

                if reservesValidationLine {
                    WorkbenchValidationMessage(text: validationMessage)
                }
            }
        }
    }
}

/// Text Field's Validation Message: one line below the field, kept even while
/// there is nothing to say so the field never moves when a message comes.
struct WorkbenchValidationMessage: View {
    let text: String?

    private var hasText: Bool {
        guard let text else { return false }
        return !text.isEmpty
    }

    var body: some View {
        WorkbenchSelectableText(
            text ?? "\u{00A0}",
            fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
            weight: .regular,
            color: WorkbenchRedesignColors.dangerText,
            lineLimit: 1,
            truncationMode: .tail,
            isSelectable: hasText
        )
        .padding(.leading, WorkbenchControlMetrics.redesignFieldPaddingX)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(!hasText)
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

struct WorkbenchDialogFormTextField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var validationMessage: String? = nil
    var reservesValidationLine: Bool = false
    var showsErrorBorder: Bool = true
    var autofocus: Bool = false
    let focus: FocusState<Bool>.Binding
    var normalizeDraft: ((String) -> String)? = nil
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
                reservesValidationLine: reservesValidationLine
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
                    isDialogField: true,
                    focus: focus,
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
                            isEnabled: isEnabled,
                            focus: focus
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
            }
        }
    }
}

struct WorkbenchDialogFormPasswordField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var validationMessage: String? = nil
    var reservesValidationLine: Bool = false
    var showsErrorBorder: Bool = false
    let focus: FocusState<Bool>.Binding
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
                reservesValidationLine: reservesValidationLine
            ) {
                WorkbenchSecureSingleLineInput(
                    text: $text,
                    placeholder: placeholder,
                    focus: focus,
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
                            isEnabled: isEnabled,
                            focus: focus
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
            }
        }
    }
}
