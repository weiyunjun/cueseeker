import CueSeekerCore
import Testing
@testable import CueSeekerApp

@Suite
struct PlaybackSubtitleFocusLayoutTests {
    @Test
    func playbackCueFooterFormatsCompleteAndPreviewLimitedCounts() {
        #expect(PlaybackCueFooterStatus.cues(totalCount: 6) == "6 cues")
        #expect(PlaybackCueFooterStatus.cues(totalCount: -1) == "0 cues")
        #expect(PlaybackCueFooterStatus.videos(totalCount: 4) == "4 videos")
        #expect(PlaybackCueFooterStatus.videos(totalCount: -1) == "0 videos")
        #expect(PlaybackCueFooterStatus.cues(totalCount: 1) == "1 cue")
        #expect(PlaybackCueFooterStatus.videos(totalCount: 1) == "1 video")
        #expect(PlaybackCueFooterStatus.excerptLists(totalCount: 1) == "1 excerpt list")
        #expect(PlaybackCueFooterStatus.excerptLists(totalCount: 0) == "0 excerpt lists")
        #expect(PlaybackCueFooterStatus.searchResults(
            totalCount: 1,
            previewLimit: 50,
            hasMoreResults: false
        ) == "1 result")
        #expect(PlaybackCueFooterStatus.searchResults(
            totalCount: 6,
            previewLimit: 50,
            hasMoreResults: false
        ) == "6 results")
        #expect(PlaybackCueFooterStatus.searchResults(
            totalCount: 51,
            previewLimit: 50,
            hasMoreResults: false
        ) == "51 results (Showing first 50 results)")
        #expect(PlaybackCueFooterStatus.searchResults(
            totalCount: 12,
            previewLimit: 50,
            hasMoreResults: true
        ) == "12 results (Showing first 50 results)")
        #expect(PlaybackCueFooterStatus.collageCues(
            selectedCount: 1,
            totalCount: 245
        ) == "1 / 245 cues selected")
        #expect(PlaybackCueFooterStatus.collageCues(
            selectedCount: 0,
            totalCount: 10
        ) == "0 / 10 cues selected")
        #expect(PlaybackCueFooterStatus.collageCues(
            selectedCount: -1,
            totalCount: -3
        ) == "0 / 0 cues selected")

        var copied = 0
        var exported = 0
        var selected = 0
        let collageActions = PlaybackCueFooterAction.collageActions(
            onCopy: { copied += 1 },
            onExport: { exported += 1 },
            onSelect: { selected += 1 }
        )
        #expect(collageActions.map(\.id) == ["copy-collage", "export-collage", "select"])
        #expect(collageActions.map(\.title) == ["Copy Collage", "Export Collage", "Select"])
        #expect(collageActions.map(\.keys) == [
            .shortcut(.copyCollage),
            .shortcut(.exportCollage),
            .returnKey,
        ])
        collageActions[0].perform()
        collageActions[1].perform()
        collageActions[2].perform()
        #expect(copied == 1)
        #expect(exported == 1)
        #expect(selected == 1)

        var closed = 0
        let closeAction = PlaybackCueFooterAction.close { closed += 1 }
        #expect(closeAction.id == "close")
        #expect(closeAction.title == L("common.close"))
        #expect(closeAction.keys == .escapeKey)
        #expect(PlaybackCueFooterKeycap.escapeKey == .text("Esc"))
        closeAction.perform()
        #expect(closed == 1)
    }

    @MainActor
    @Test
    func playbackCurrentUsesDedicatedCuePathWithSharedPlainMetadata() throws {
        let cue = SubtitleFocusCue(
            id: 42,
            cueGroupID: 142,
            ordinal: 0,
            eventIndex: 0,
            displayOrder: 0,
            startMilliseconds: 1_293_000,
            endMilliseconds: 1_300_000,
            content: "Primary Cue"
        )
        let adapter = PlaybackSubtitleFocusCueReelAdapter()
        adapter.update(
            cues: [cue],
            totalCount: 1,
            displayTitle: "Ave Mujica - 01",
            generation: 1
        )

        #expect(adapter.metadata(at: 0) == PlaybackCueMetadata(
            displayTitle: "Ave Mujica - 01",
            timeRange: "21:33 - 21:40"
        ))
    }
}
