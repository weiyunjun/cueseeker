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

        #expect(WorkbenchControlMetrics.redesignSettingsColorPresetSlotSize == 36)
        #expect(SettingsSubtitleColorPresetsPopover.panelSize == CGSize(width: 260, height: 142))
    }

    @Test
    func settingsSubtitleAccessibilityTargetsIsolateOpenColorPopoverAndSkipAutoOpen() throws {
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

        // Closed state: only trigger buttons appear (no preset swatches or hex fields), and stepping does not auto-open.
        let closedTargets = app.currentSettingsAccessibilityTargets()
        #expect(closedTargets.contains(.subtitleColorTrigger(.textColor)))
        #expect(closedTargets.contains(.subtitleColorTrigger(.outlineColor)))
        #expect(closedTargets.contains(.subtitleColorTrigger(.shadowColor)))
        #expect(!closedTargets.contains(.subtitleColorTrigger(.backgroundColor)))
        #expect(!closedTargets.contains(.subtitleColorField(.textColor)))
        #expect(!closedTargets.contains(.subtitleColorPreset(.textColor, 0)))

        app.workbenchAccessibility.setSettingsFocus(.page(.subtitleItalic))
        #expect(app.moveSettingsAccessibilityFocus(forward: true))
        #expect(app.workbenchAccessibility.isSettingsFocused(.subtitleColorTrigger(.textColor)))
        #expect(app.settings.activeSubtitleColorPopover == nil)

        // Activating the trigger opens the popover with no initial focus ring.
        #expect(app.activateSettingsAccessibilityTarget(.subtitleColorTrigger(.textColor)))
        #expect(app.settings.activeSubtitleColorPopover == .textColor)
        #expect(app.workbenchAccessibility.settingsFocus == nil)

        // Open state: target sequence contains ONLY the 12 presets followed by the bottom hex field, wrapping cyclically.
        let openTargets = app.currentSettingsAccessibilityTargets()
        let expectedOpenTargets: [SettingsAccessibilityTarget] =
            (0..<12).map { .subtitleColorPreset(.textColor, $0) }
            + [.subtitleColorField(.textColor)]
        #expect(openTargets == expectedOpenTargets)

        #expect(app.moveSettingsAccessibilityFocus(forward: true))
        #expect(app.workbenchAccessibility.isSettingsFocused(.subtitleColorPreset(.textColor, 0)))
        #expect(app.moveSettingsAccessibilityFocus(forward: false))
        #expect(app.workbenchAccessibility.isSettingsFocused(.subtitleColorField(.textColor)))
        #expect(app.moveSettingsAccessibilityFocus(forward: true))
        #expect(app.workbenchAccessibility.isSettingsFocused(.subtitleColorPreset(.textColor, 0)))
    }
}
