@testable import CueSeekerApp
import AppKit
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
    func stepperCommitsPendingDraftAndClampsAtBoundaries() {
        #expect(WorkbenchNumberField.steppedValue(from: 500, delta: -100, minimum: 0, maximum: 10_000) == 400)
        #expect(WorkbenchNumberField.steppedValue(from: 50, delta: -100, minimum: 0, maximum: 10_000) == 0)
        #expect(WorkbenchNumberField.steppedValue(from: 0, delta: -100, minimum: 0, maximum: 10_000) == 0)
        #expect(WorkbenchNumberField.steppedValue(from: 9_950, delta: 100, minimum: 0, maximum: 10_000) == 10_000)
        #expect(WorkbenchNumberField.steppedValue(from: 10_000, delta: 100, minimum: 0, maximum: 10_000) == 10_000)
        #expect(WorkbenchNumberField.steppedValue(from: 1, delta: -1, minimum: 1, maximum: 200) == 1)
        #expect(WorkbenchNumberField.steppedValue(from: 200, delta: 1, minimum: 1, maximum: 200) == 200)

        // Empty draft restores current value before stepping.
        var emptyState = WorkbenchNumberField.DraftState(value: 28)
        #expect(emptyState.applyEdit("", minimum: 1, maximum: 200) == nil)
        #expect(emptyState.commitAndStep(currentValue: 28, delta: -1, minimum: 1, maximum: 200) == 27)
        #expect(emptyState.draft == "27")

        // Below-minimum draft clamps to minimum before stepping.
        var belowMinIncrease = WorkbenchNumberField.DraftState(value: 28)
        #expect(belowMinIncrease.applyEdit("0", minimum: 1, maximum: 200) == nil)
        #expect(belowMinIncrease.commitAndStep(currentValue: 28, delta: 1, minimum: 1, maximum: 200) == 2)
        #expect(belowMinIncrease.draft == "2")

        var belowMinDecrease = WorkbenchNumberField.DraftState(value: 28)
        #expect(belowMinDecrease.applyEdit("0", minimum: 1, maximum: 200) == nil)
        #expect(belowMinDecrease.commitAndStep(currentValue: 28, delta: -1, minimum: 1, maximum: 200) == 1)
        #expect(belowMinDecrease.draft == "1")

        // Leading-zero draft normalizes and clamps when stepping across lower bound.
        var leadingZeroState = WorkbenchNumberField.DraftState(value: 500)
        let applied = leadingZeroState.applyEdit("050", minimum: 0, maximum: 10_000)
        #expect(applied == 50)
        #expect(leadingZeroState.commitAndStep(currentValue: 50, delta: -100, minimum: 0, maximum: 10_000) == 0)
        #expect(leadingZeroState.draft == "0")
    }

    @Test
    func settingsStepperDynamicWidthFollowsMaxDigitsAndUnitWithoutClipping() {
        #expect(WorkbenchNumberField.maxDigitCount(minimum: 0, maximum: 50) == 2)
        #expect(WorkbenchNumberField.maxDigitCount(minimum: 1, maximum: 200) == 3)
        #expect(WorkbenchNumberField.maxDigitCount(minimum: 0, maximum: 10_000) == 5)

        let blurWidth = WorkbenchNumberField.stepperTotalWidth(minimum: 0, maximum: 50, unit: nil)
        let emptyUnitWidth = WorkbenchNumberField.stepperTotalWidth(minimum: 0, maximum: 50, unit: "")
        let twoDigitPxWidth = WorkbenchNumberField.stepperTotalWidth(minimum: 0, maximum: 50, unit: "px")
        let threeDigitPxWidth = WorkbenchNumberField.stepperTotalWidth(minimum: 1, maximum: 200, unit: "px")
        let threeDigitPercentWidth = WorkbenchNumberField.stepperTotalWidth(minimum: 0, maximum: 100, unit: "%")
        let fiveDigitMsWidth = WorkbenchNumberField.stepperTotalWidth(minimum: 0, maximum: 10_000, unit: "ms")

        #expect(blurWidth == emptyUnitWidth)
        #expect(blurWidth < twoDigitPxWidth)
        #expect(twoDigitPxWidth < threeDigitPxWidth)
        #expect(threeDigitPercentWidth < fiveDigitMsWidth)
        #expect(threeDigitPxWidth < fiveDigitMsWidth)

        let expectedFiveDigitMsWidth =
            2 * WorkbenchControlMetrics.redesignNumberStepperPadding
                + 2 * WorkbenchControlMetrics.redesignNumberStepperButtonSize
                + 2 * WorkbenchControlMetrics.redesignSpacing2
                + WorkbenchNumberField.measuredDigitsWidth(digitCount: 5)
                + WorkbenchControlMetrics.redesignSpacing1
                + WorkbenchNumberField.measuredUnitWidth("ms")
        #expect(fiveDigitMsWidth == expectedFiveDigitMsWidth)

        let emptyInputWidth = WorkbenchNumberField.numericInputWidth(
            for: "",
            minimum: 0,
            maximum: 10_000
        )
        let oneDigitInputWidth = WorkbenchNumberField.numericInputWidth(
            for: "5",
            minimum: 0,
            maximum: 10_000
        )
        let threeDigitInputWidth = WorkbenchNumberField.numericInputWidth(
            for: "500",
            minimum: 0,
            maximum: 10_000
        )
        let fiveDigitInputWidth = WorkbenchNumberField.numericInputWidth(
            for: "10000",
            minimum: 0,
            maximum: 10_000
        )
        let overflowLeadingZeroWidth = WorkbenchNumberField.numericInputWidth(
            for: "0000000005",
            minimum: 0,
            maximum: 10_000
        )

        #expect(emptyInputWidth == WorkbenchNumberField.emptyCaretInputWidth)
        #expect(emptyInputWidth < oneDigitInputWidth)
        #expect(oneDigitInputWidth < threeDigitInputWidth)
        #expect(threeDigitInputWidth < fiveDigitInputWidth)
        #expect(fiveDigitInputWidth >= WorkbenchNumberField.measuredDigitsWidth(digitCount: 5) + 4)
        #expect(overflowLeadingZeroWidth == fiveDigitInputWidth)
    }

    @Test
    func playbackGapStepperDynamicWidthMeasuresMonospacedDigitsAndUnitWithHorizontalPadding() {
        let widthTwoDigits = PlaybackChromeMetrics.cueQueueGapValueWidth(maximumMilliseconds: 50)
        let widthThreeDigits = PlaybackChromeMetrics.cueQueueGapValueWidth(maximumMilliseconds: 500)
        let widthFiveDigits = PlaybackChromeMetrics.cueQueueGapValueWidth(
            maximumMilliseconds: SettingsStore.autoSwitchCueSequenceGapMaximumMilliseconds
        )

        #expect(widthTwoDigits < widthThreeDigits)
        #expect(widthThreeDigits < widthFiveDigits)

        let font = NSFont.monospacedSystemFont(
            ofSize: PlaybackChromeMetrics.timeFontSize,
            weight: .semibold
        )
        let expectedTextWidth = ceil(("10000 ms" as NSString).size(withAttributes: [.font: font]).width)
        #expect(widthFiveDigits == expectedTextWidth + WorkbenchControlMetrics.redesignSpacing1 * 2)
    }

    @Test
    func borderFocusTokenResolvesToNeutralZincInLightAndDarkAppearances() throws {
        func hexString(for color: NSColor, appearanceName: NSAppearance.Name) throws -> String {
            let appearance = try #require(NSAppearance(named: appearanceName))
            var resolved = NSColor.clear
            appearance.performAsCurrentDrawingAppearance {
                resolved = color.usingColorSpace(.sRGB) ?? color
            }
            let r = Int((resolved.redComponent * 255).rounded())
            let g = Int((resolved.greenComponent * 255).rounded())
            let b = Int((resolved.blueComponent * 255).rounded())
            return String(format: "#%02X%02X%02X", r, g, b)
        }

        #expect(try hexString(for: WorkbenchRedesignColors.NS.borderFocus, appearanceName: .aqua) == "#71717A")
        #expect(try hexString(for: WorkbenchRedesignColors.NS.borderFocus, appearanceName: .darkAqua) == "#A1A1AA")
    }
}
