@testable import CueSeekerApp
import Foundation
import Testing

@Suite
@MainActor
struct WorkbenchNumberFieldTests {
    @Test
    func filterAndNormalizeIntegerDraftRejectNonDigitsStopAtDotOrNewlineAndClampOverflow() {
        #expect(WorkbenchNumberField.filterIntegerDraft("12a34b") == "1234")
        #expect(WorkbenchNumberField.filterIntegerDraft("12.34") == "12")
        #expect(WorkbenchNumberField.filterIntegerDraft("12\n34") == "12")
        #expect(WorkbenchNumberField.filterIntegerDraft("你好56") == "56")

        #expect(WorkbenchNumberField.normalizeIntegerDraft("", maximum: 5000) == "")
        #expect(WorkbenchNumberField.normalizeIntegerDraft("5001", maximum: 5000) == "5000")
        #expect(WorkbenchNumberField.normalizeIntegerDraft("999999999999999999999999", maximum: 200) == "200")
        #expect(WorkbenchNumberField.normalizeIntegerDraft("007", maximum: 200) == "007")
    }

    @Test
    func draftStateKeepsLeadingZerosWhileTypingAndNormalizesOnCommit() {
        var state = WorkbenchNumberField.DraftState(value: 0)
        var boundValue = 0

        if let updated = state.applyEdit("05", minimum: 0, maximum: 5000) {
            boundValue = updated
        }
        #expect(boundValue == 5)
        #expect(state.effectiveDraft(currentValue: boundValue, isFocused: true) == "05")

        if let committed = state.commit(currentValue: boundValue, minimum: 0, maximum: 5000) {
            boundValue = committed
        }
        #expect(boundValue == 5)
        #expect(state.effectiveDraft(currentValue: boundValue, isFocused: false) == "5")

        var zeroState = WorkbenchNumberField.DraftState(value: 5)
        var zeroBound = 5
        if let updated = zeroState.applyEdit("000", minimum: 0, maximum: 5000) {
            zeroBound = updated
        }
        #expect(zeroBound == 0)
        #expect(zeroState.effectiveDraft(currentValue: zeroBound, isFocused: true) == "000")
        if let committed = zeroState.commit(currentValue: zeroBound, minimum: 0, maximum: 5000) {
            zeroBound = committed
        }
        #expect(zeroBound == 0)
        #expect(zeroState.effectiveDraft(currentValue: zeroBound, isFocused: false) == "0")
    }

    @Test
    func draftStateHoldsBelowMinimumOrEmptyDraftDuringEditAndResolvesOnCommit() {
        var state = WorkbenchNumberField.DraftState(value: 28)
        var boundValue = 28

        #expect(state.applyEdit("", minimum: 1, maximum: 200) == nil)
        #expect(boundValue == 28)
        #expect(state.effectiveDraft(currentValue: boundValue, isFocused: true) == "")
        if let committedEmpty = state.commit(currentValue: boundValue, minimum: 1, maximum: 200) {
            boundValue = committedEmpty
        }
        #expect(boundValue == 28)
        #expect(state.effectiveDraft(currentValue: boundValue, isFocused: false) == "28")

        #expect(state.applyEdit("0", minimum: 1, maximum: 200) == nil)
        #expect(boundValue == 28)
        #expect(state.effectiveDraft(currentValue: boundValue, isFocused: true) == "0")
        if let committedBelowMin = state.commit(currentValue: boundValue, minimum: 1, maximum: 200) {
            boundValue = committedBelowMin
        }
        #expect(boundValue == 1)
        #expect(state.effectiveDraft(currentValue: boundValue, isFocused: false) == "1")
    }

    @Test
    func draftStateSyncsExternalValueChangesWhileFocusedAndThroughRestoreDefaultsBounce() {
        var gapState = WorkbenchNumberField.DraftState(value: 500)
        var gapValue = 500
        if let typed = gapState.applyEdit("0600", minimum: 0, maximum: 5000) {
            gapValue = typed
        }
        #expect(gapValue == 600)
        #expect(gapState.effectiveDraft(currentValue: gapValue, isFocused: true) == "0600")

        // External stepper change from the main window overrides focused draft immediately.
        gapValue = 700
        #expect(gapState.effectiveDraft(currentValue: gapValue, isFocused: true) == "700")
        gapState.syncExternalValue(gapValue, isFocused: true)
        #expect(gapState.draft == "700")

        // Restore Defaults bounce: default 28 -> illegal "0" -> unfocus commit writes 1 -> restore writes 28.
        var sizeState = WorkbenchNumberField.DraftState(value: 28)
        var sizeValue = 28
        #expect(sizeState.applyEdit("0", minimum: 1, maximum: 200) == nil)
        if let committed = sizeState.commit(currentValue: sizeValue, minimum: 1, maximum: 200) {
            sizeValue = committed
        }
        #expect(sizeValue == 1)
        sizeValue = 28
        #expect(sizeState.effectiveDraft(currentValue: sizeValue, isFocused: false) == "28")
        sizeState.syncExternalValue(sizeValue, isFocused: false)
        #expect(sizeState.draft == "28")
    }

    @Test
    func remoteDialogValidationKeyRoutesFocusToMatchingTextInputThroughCoordinator() {
        #expect(LibraryDialogCenter.remoteDialogValidationTextInputNodeID(forValidationMessageKey: "webdav.error.invalid_address") == AccessibilityNodeID.remoteAddress)
        #expect(LibraryDialogCenter.remoteDialogValidationTextInputNodeID(forValidationMessageKey: "smb.error.invalid_address") == AccessibilityNodeID.remoteAddress)
        #expect(LibraryDialogCenter.remoteDialogValidationTextInputNodeID(forValidationMessageKey: "ftp.error.invalid_port") == AccessibilityNodeID.remotePort)
        #expect(LibraryDialogCenter.remoteDialogValidationTextInputNodeID(forValidationMessageKey: "nfs.error.invalid_address") == AccessibilityNodeID.remoteAddress)
        #expect(LibraryDialogCenter.remoteDialogValidationTextInputNodeID(forValidationMessageKey: "smb.error.connect_failed") == nil)
        #expect(LibraryDialogCenter.remoteDialogValidationTextInputNodeID(forValidationMessageKey: nil) == nil)

        let scope = AccessibilityScope.dialog(.webdav)
        let coordinator = WorkbenchAccessibilityCoordinator()
        var addressFocused = false
        var portFocused = false
        var passwordFocused = true

        coordinator.registerTextInput(
            AccessibilityNodeID.remoteAddress,
            in: scope,
            setFocused: { addressFocused = $0 },
            isCurrentlyFocused: { addressFocused }
        )
        coordinator.registerTextInput(
            AccessibilityNodeID.remotePort,
            in: scope,
            setFocused: { portFocused = $0 },
            isCurrentlyFocused: { portFocused }
        )
        coordinator.registerTextInput(
            AccessibilityNodeID.remotePassword,
            in: scope,
            setFocused: { passwordFocused = $0 },
            isCurrentlyFocused: { passwordFocused }
        )

        if let invalidAddressNodeID = LibraryDialogCenter.remoteDialogValidationTextInputNodeID(
            forValidationMessageKey: "webdav.error.invalid_address"
        ) {
            coordinator.focusTextInput(nodeID: invalidAddressNodeID, in: scope)
        }
        #expect(addressFocused)
        #expect(!portFocused)
        #expect(!passwordFocused)

        if let invalidPortNodeID = LibraryDialogCenter.remoteDialogValidationTextInputNodeID(
            forValidationMessageKey: "smb.error.invalid_port"
        ) {
            coordinator.focusTextInput(nodeID: invalidPortNodeID, in: .dialog(.smb))
        }
        #expect(!addressFocused)
    }
}
