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

    @MainActor
    @Test
    func characterLimitedEditTruncatesInsertedTextToRemainingSlotsWithoutChoppingSuffix() {
        // Under limit: allowed directly without custom replacement.
        #expect(
            WorkbenchSingleLineInputSupport.resolveCharacterLimitedEdit(
                current: "abc",
                affectedRange: NSRange(location: 3, length: 0),
                replacement: "de",
                maxCharacterCount: 5
            ) == .allow
        )

        // At limit with zero selection: rejected cleanly without modifying existing tail.
        #expect(
            WorkbenchSingleLineInputSupport.resolveCharacterLimitedEdit(
                current: "abcde",
                affectedRange: NSRange(location: 2, length: 0),
                replacement: "XYZ",
                maxCharacterCount: 5
            ) == .reject
        )

        // Middle paste with partial slots keeps suffix intact and places cursor after inserted slice.
        #expect(
            WorkbenchSingleLineInputSupport.resolveCharacterLimitedEdit(
                current: "abc",
                affectedRange: NSRange(location: 1, length: 0),
                replacement: "12345",
                maxCharacterCount: 5
            ) == .replace(text: "a12bc", cursorLocation: 3)
        )

        // Selection replacement reuses freed slots and handles UTF-16 surrogate pairs.
        #expect(
            WorkbenchSingleLineInputSupport.resolveCharacterLimitedEdit(
                current: "😀ab",
                affectedRange: NSRange(location: 2, length: 1),
                replacement: "🎉🚀✨",
                maxCharacterCount: 4
            ) == .replace(text: "😀🎉🚀b", cursorLocation: 6)
        )

        // Multiline paste normalizes newlines before counting slots.
        #expect(
            WorkbenchSingleLineInputSupport.resolveCharacterLimitedEdit(
                current: "ab",
                affectedRange: NSRange(location: 2, length: 0),
                replacement: "c\nd\ne",
                maxCharacterCount: 5
            ) == .replace(text: "abc d", cursorLocation: 5)
        )

        // Percent-encoded URL decodes before length truncation when normalizeDraft is provided.
        #expect(
            WorkbenchSingleLineInputSupport.resolveCharacterLimitedEdit(
                current: "http://x/",
                affectedRange: NSRange(location: 9, length: 0),
                replacement: "%E4%B8%AD%E6%96%87",
                maxCharacterCount: 12,
                normalizeDraft: WebDAVAddress.decodedDisplayAddress
            ) == .replace(text: "http://x/中文", cursorLocation: 11)
        )
    }

    @MainActor
    @Test
    func searchQueryNormalizerAndExternalEntryPointsSilentlyTruncateAt512Characters() throws {
        let overlong = String(repeating: "あ", count: 600)
        let normalized = SearchInputNormalizer.searchQuery(overlong)
        #expect(normalized.count == SearchInputNormalizer.maxSearchQueryCharacterCount)
        #expect(normalized == String(repeating: "あ", count: 512))

        let withNewline = String(repeating: "a", count: 510) + "\r\nXYZ"
        let normalizedNewline = SearchInputNormalizer.searchQuery(withNewline)
        #expect(normalizedNewline.count == 512)
        #expect(normalizedNewline.hasSuffix(" X"))

        let suiteName = "SingleLineInputSupport-SearchLimit-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("singleline-input-search-limit-\(UUID().uuidString).sqlite")
        defer {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
            removeTemporaryDatabase(at: databaseURL)
        }

        let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
        app.handleURLSchemeCommand(.search(keyword: overlong))
        #expect(app.search.searchQuery == String(repeating: "あ", count: 512))

        app.search.selectResult(SubtitleSearchResult(
            entryID: 9_200,
            cueGroupID: 19_200,
            cueEventIndex: 9_200,
            cueDisplayOrder: 0,
            primaryGroupIndex: 0,
            subtitlePath: "/tmp/sub.srt",
            subtitleFormat: .srt,
            videoPath: "/tmp/video.mkv",
            videoName: "video.mkv",
            startMilliseconds: 1_000,
            endMilliseconds: 2_000,
            content: "Line",
            cueLines: ["Line"],
            cueGroupLines: ["Line"],
            searchRank: 0
        ))
        app.playback.isPlaybackSurfaceExpanded = true
        let selectedOverlong = String(repeating: "漢", count: 550)
        let expectedSelected = String(repeating: "漢", count: 512)
        app.searchPlaybackSelectedText(selectedOverlong)
        #expect(app.search.searchQuery == expectedSelected)
        #expect(app.playback.commandPanelPresentation?.query == expectedSelected)
    }

    @MainActor
    @Test
    func thinInsertionPointGeometryProducesOnePointAlignedRectAndExpandedInvalidation() {
        let bounds = NSRect(x: 0, y: 0, width: 100, height: 18)
        let aligned = WorkbenchSingleLineInputSupport.alignedInsertionPointRect(
            for: NSRect(x: 10.2, y: 1, width: 2.0, height: 16),
            in: bounds,
            backingScaleFactor: 2.0
        )
        #expect(aligned.width == 1.0)
        #expect(aligned.height == 16.0)
        #expect(aligned.origin.x == 10.0)

        let clampedRight = WorkbenchSingleLineInputSupport.alignedInsertionPointRect(
            for: NSRect(x: 100.0, y: 0, width: 2.0, height: 18),
            in: bounds,
            backingScaleFactor: 2.0
        )
        #expect(clampedRight.origin.x == 99.0)
        #expect(clampedRight.width == 1.0)

        let narrowInvalidation = WorkbenchSingleLineInputSupport.insertionPointInvalidationRect(
            for: NSRect(x: 10, y: 0, width: 1, height: 18)
        )
        #expect(narrowInvalidation == NSRect(x: 9, y: 0, width: 3, height: 18))

        let wideInvalidation = WorkbenchSingleLineInputSupport.insertionPointInvalidationRect(
            for: NSRect(x: 0, y: 0, width: 50, height: 18)
        )
        #expect(wideInvalidation == NSRect(x: 0, y: 0, width: 50, height: 18))
    }
}
