import CoreGraphics
import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct SettingsSubtitleColorTests {
    @Test
    func fullSixDigitHexBlocksInsertionAndPasteWithoutSelection() {
        let current = "AABBCC"
        for location in [0, 3, 6] {
            let caret = NSRange(location: location, length: 0)
            #expect(
                SettingsSubtitleColorField.resolveHexEdit(
                    current: current,
                    affectedRange: caret,
                    replacement: "1"
                ) == .reject
            )
            #expect(
                SettingsSubtitleColorField.resolveHexEdit(
                    current: current,
                    affectedRange: caret,
                    replacement: "f"
                ) == .reject
            )
            #expect(
                SettingsSubtitleColorField.resolveHexEdit(
                    current: current,
                    affectedRange: caret,
                    replacement: "#FF0000"
                ) == .reject
            )
            #expect(
                SettingsSubtitleColorField.resolveHexEdit(
                    current: current,
                    affectedRange: caret,
                    replacement: ""
                ) == .allow
            )
        }
    }

    @Test
    func selectionReplacementRespectsRemainingCapacityAndPreservesTrailingCharacters() {
        // Middle selection of 2 chars in a 6-char hex value: paste caps to 2 chars and keeps "33".
        #expect(
            SettingsSubtitleColorField.resolveHexEdit(
                current: "112233",
                affectedRange: NSRange(location: 2, length: 2),
                replacement: "#aabbcc"
            ) == .replace(text: "11AA33", cursorLocation: 4)
        )

        // Purely invalid replacement over an active selection is rejected without deleting the selection.
        for invalid in ["#xyz", "你好", ".FF", "\nFF"] {
            #expect(
                SettingsSubtitleColorField.resolveHexEdit(
                    current: "112233",
                    affectedRange: NSRange(location: 2, length: 2),
                    replacement: invalid
                ) == .reject
            )
        }

        // Inserting into a 4-char draft only fills the 2 remaining slots and preserves trailing "11".
        #expect(
            SettingsSubtitleColorField.resolveHexEdit(
                current: "AA11",
                affectedRange: NSRange(location: 2, length: 0),
                replacement: "#bcdef"
            ) == .replace(text: "AABC11", cursorLocation: 4)
        )

        // Full replacement strips '#' and truncates at the first newline or '.'.
        #expect(
            SettingsSubtitleColorField.resolveHexEdit(
                current: "112233",
                affectedRange: NSRange(location: 0, length: 6),
                replacement: "#ff3b30\nignored"
            ) == .replace(text: "FF3B30", cursorLocation: 6)
        )
        #expect(
            SettingsSubtitleColorField.resolveHexEdit(
                current: "112233",
                affectedRange: NSRange(location: 0, length: 6),
                replacement: "#abc.def"
            ) == .replace(text: "ABC", cursorLocation: 3)
        )

        // Single uppercase hex digit with free room passes natively; lowercase normalizes to uppercase.
        #expect(
            SettingsSubtitleColorField.resolveHexEdit(
                current: "123",
                affectedRange: NSRange(location: 1, length: 0),
                replacement: "F"
            ) == .allow
        )
        #expect(
            SettingsSubtitleColorField.resolveHexEdit(
                current: "123",
                affectedRange: NSRange(location: 1, length: 0),
                replacement: "f"
            ) == .replace(text: "1F23", cursorLocation: 2)
        )
    }

    @Test
    func threeDigitShorthandMatchesEquivalentPresetAndPanelGeometryMatchesTokens() throws {
        let blackRGB = try #require(SettingsSubtitleColorField.parseRGB(fromHex: "000"))
        let black = SRTSubtitleStyle.Color(
            red: blackRGB.red,
            green: blackRGB.green,
            blue: blackRGB.blue,
            alpha: 1
        )
        #expect(SettingsSubtitleColorField.hexMatchesColor("000000", color: black))
        #expect(SettingsSubtitleColorField.hexMatchesColor("000", color: black))
        #expect(!SettingsSubtitleColorField.hexMatchesColor("FFFFFF", color: black))

        let orangeRGB = try #require(SettingsSubtitleColorField.parseRGB(fromHex: "f90"))
        let orange = SRTSubtitleStyle.Color(
            red: orangeRGB.red,
            green: orangeRGB.green,
            blue: orangeRGB.blue,
            alpha: 1
        )
        #expect(SettingsSubtitleColorField.hexMatchesColor("FF9900", color: orange))

        #expect(WorkbenchControlMetrics.redesignSettingsColorPresetSlotSize == 34)
        #expect(SettingsSubtitleColorPresetsPopover.panelSize == CGSize(width: 248, height: 138))
    }

    @Test
    func settingsSubtitleAccessibilityScopeIsolatesOpenColorPopoverAndOrdersPresetsBeforeHexField() throws {
        let suiteName = "CueSeekerSettingsSubtitleColorTests-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        let fixtureRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerSettingsSubtitleColorTests-\(UUID().uuidString)", isDirectory: true)
        let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
        defer {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
            try? FileManager.default.removeItem(at: fixtureRoot)
        }
        try FileManager.default.createDirectory(at: fixtureRoot, withIntermediateDirectories: true)

        let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
        app.settings.selectedSettingsCategory = .subtitle
        app.settings.srtSubtitleStyle.borderType = .outline

        #expect(app.settings.activeAccessibilityScope == .settingsPage)
        app.workbenchAccessibility.setScopedFocus("settings.subtitle.italic", in: .settingsPage)
        #expect(app.settings.activeSubtitleColorPopover == nil)

        // Opening a color popover switches the active accessibility scope and exits stale page focus on reconcile.
        app.settings.activeSubtitleColorPopover = .textColor
        #expect(app.settings.activeAccessibilityScope == .settingsColorPopover(.textColor))
        app.settings.reconcileAccessibilityFocus()
        #expect(app.workbenchAccessibility.settingsFocus == nil)

        // Pure-logic snapshot inside the open color popover: 4x3 preset swatches followed by bottom hex input.
        var popoverItems: [AccessibilityGeometryItem] = []
        for index in 0..<12 {
            let row = index / 4
            let col = index % 4
            popoverItems.append(AccessibilityGeometryItem(
                payload: .node("settings.subtitle.preset.textColor.\(index)"),
                section: 1,
                containerID: nil,
                containerFrame: nil,
                group: 0,
                frame: CGRect(x: 12 + col * 40, y: 12 + row * 40, width: 36, height: 36),
                subOrder: 0
            ))
        }
        popoverItems.append(AccessibilityGeometryItem(
            payload: .node("settings.subtitle.hex.textColor"),
            section: 1,
            containerID: nil,
            containerFrame: nil,
            group: 0,
            frame: CGRect(x: 12, y: 140, width: 220, height: 32),
            subOrder: 0
        ))

        let orderedPopoverIDs = WorkbenchAccessibilityCoordinator.resolveOrderedNodeIDs(from: popoverItems)
        let expectedOpenIDs = (0..<12).map { "settings.subtitle.preset.textColor.\($0)" }
            + ["settings.subtitle.hex.textColor"]
        #expect(orderedPopoverIDs == expectedOpenIDs)
        #expect(
            WorkbenchAccessibilityCoordinator.nextCyclicTarget(
                in: orderedPopoverIDs,
                current: nil,
                forward: true
            ) == "settings.subtitle.preset.textColor.0"
        )
        #expect(
            WorkbenchAccessibilityCoordinator.nextCyclicTarget(
                in: orderedPopoverIDs,
                current: "settings.subtitle.preset.textColor.0",
                forward: false
            ) == "settings.subtitle.hex.textColor"
        )
        #expect(
            WorkbenchAccessibilityCoordinator.nextCyclicTarget(
                in: orderedPopoverIDs,
                current: "settings.subtitle.hex.textColor",
                forward: true
            ) == "settings.subtitle.preset.textColor.0"
        )

        // Switching to a confirmation dialog takes scope precedence and closes the open popover on reconcile.
        app.settings.confirmation.session = WorkbenchConfirmationSession(
            title: "Confirm",
            message: "Message",
            destructiveTitle: "Confirm",
            cancelTitle: "Cancel",
            onDestructive: {},
            onCancel: {}
        )
        #expect(app.settings.activeAccessibilityScope == .dialog(.settingsConfirmation))
        app.settings.reconcileAccessibilityFocus()
        #expect(app.settings.activeSubtitleColorPopover == nil)
    }
}
