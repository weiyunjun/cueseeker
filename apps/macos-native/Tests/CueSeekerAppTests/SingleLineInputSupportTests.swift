@testable import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct SingleLineInputSupportTests {
    @MainActor
    @Test
    func normalizedSelectionLocationTracksPrefixWhenCharactersBeforeCaretAreStripped() {
        let raw = "AA你好BBCC"
        let normalized = SettingsSubtitleColorField.normalizeDraft(raw)
        #expect(normalized == "AABBCC")

        // Raw location 4 sits immediately after "你好", so the caret must land after "AA" (2), not jump to end (6).
        let caretAfterStrippedChars = WorkbenchSingleLineInputSupport.normalizedSelectionLocation(
            in: raw,
            rawSelectionLocation: 4,
            normalizedText: normalized,
            normalize: SettingsSubtitleColorField.normalizeDraft
        )
        #expect(caretAfterStrippedChars == 2)

        let numberRaw = "12ab34"
        let numberNormalized = WorkbenchNumberField.normalizeIntegerDraft(numberRaw, maximum: 9_999)
        #expect(numberNormalized == "1234")
        let numberCaret = WorkbenchSingleLineInputSupport.normalizedSelectionLocation(
            in: numberRaw,
            rawSelectionLocation: 4,
            normalizedText: numberNormalized,
            normalize: { WorkbenchNumberField.normalizeIntegerDraft($0, maximum: 9_999) }
        )
        #expect(numberCaret == 2)
    }

    @MainActor
    @Test
    func normalizedSelectionLocationClampsToNormalizedLengthAndBounds() {
        let cappedRaw = "FF00112233"
        let cappedNormalized = SettingsSubtitleColorField.normalizeDraft(cappedRaw)
        #expect(cappedNormalized == "FF0011")

        #expect(
            WorkbenchSingleLineInputSupport.normalizedSelectionLocation(
                in: cappedRaw,
                rawSelectionLocation: 10,
                normalizedText: cappedNormalized,
                normalize: SettingsSubtitleColorField.normalizeDraft
            ) == 6
        )
        #expect(
            WorkbenchSingleLineInputSupport.normalizedSelectionLocation(
                in: cappedRaw,
                rawSelectionLocation: -5,
                normalizedText: cappedNormalized,
                normalize: SettingsSubtitleColorField.normalizeDraft
            ) == 0
        )
    }

    @MainActor
    @Test
    func normalizedSelectionLocationHandlesNewlinesAndUTF16SurrogatePairs() {
        let raw = "😀\nabc"
        let normalized = SearchInputNormalizer.singleLine(raw)
        #expect(normalized == "😀 abc")

        // "😀" is 2 UTF-16 units + 1 space after newline normalization = 3.
        let caret = WorkbenchSingleLineInputSupport.normalizedSelectionLocation(
            in: raw,
            rawSelectionLocation: 3,
            normalizedText: normalized,
            normalize: SearchInputNormalizer.singleLine
        )
        #expect(caret == 3)
    }

    @MainActor
    @Test
    func commandPanelRootRespectsHasMarkedTextForNavigationAndSubmit() throws {
        let suiteName = "SingleLineInputSupport-CommandPanel-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("singleline-input-support-\(UUID().uuidString).sqlite")
        defer {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
            removeTemporaryDatabase(at: databaseURL)
        }

        let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
        app.search.selectResult(SubtitleSearchResult(
            entryID: 9_100,
            cueGroupID: 19_100,
            cueEventIndex: 9_100,
            cueDisplayOrder: 0,
            primaryGroupIndex: 0,
            subtitlePath: "/tmp/sub.srt",
            subtitleFormat: .srt,
            videoPath: "/tmp/video.mkv",
            videoName: "video.mkv",
            startMilliseconds: 1_000,
            endMilliseconds: 2_000,
            content: "Current line",
            cueLines: ["Current line"],
            cueGroupLines: ["Current line"],
            searchRank: 0
        ))
        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.commandPanelPresentation?.page == .root)
        let initialOrdinal = app.playback.commandPanelPresentation?.selectedOrdinal

        let composingState = PlaybackKeyboardTextInputState(
            isEditableFocused: true,
            hasMarkedText: true
        )
        #expect(!app.handlePlaybackKeyDown(keyCode: 125, modifierFlagsRawValue: 0, textInputState: composingState))
        #expect(!app.handlePlaybackKeyDown(keyCode: 126, modifierFlagsRawValue: 0, textInputState: composingState))
        #expect(!app.handlePlaybackKeyDown(keyCode: 36, modifierFlagsRawValue: 0, textInputState: composingState))
        #expect(!app.handlePlaybackKeyDown(keyCode: 53, modifierFlagsRawValue: 0, textInputState: composingState))
        #expect(app.playback.commandPanelPresentation?.page == .root)
        #expect(app.playback.commandPanelPresentation?.selectedOrdinal == initialOrdinal)
    }
}
