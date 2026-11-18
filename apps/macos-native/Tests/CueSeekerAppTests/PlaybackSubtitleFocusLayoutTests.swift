import CoreGraphics
import CueSeekerCore
import Foundation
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
        #expect(collageActions.map(\.id) == [.copyCollage, .exportCollage, .select])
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
        #expect(closeAction.id == .close)
        #expect(closeAction.title == L("common.close"))
        #expect(closeAction.keys == .escapeKey)
        #expect(PlaybackCueFooterKeycap.escapeKey == .text("Esc"))
        closeAction.perform()
        #expect(closed == 1)
    }

    @MainActor
    @Test
    func playbackCurrentUsesUnifiedCueResultAdapterWithPlainMetadata() throws {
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
        let adapter = PlaybackCueResultReelAdapter()
        adapter.update(
            cues: [cue],
            totalCount: 1,
            displayTitle: "Ave Mujica - 01",
            generation: 1
        )

        #expect(adapter.itemID(at: 0) == AnyHashable(Int64(42)))
        #expect(adapter.cueResult(at: 0)?.additionalCueTexts.isEmpty == true)
        let metadata = try #require(adapter.metadata(at: 0))
        #expect(metadata == PlaybackCueMetadata(
            displayTitle: "Ave Mujica - 01",
            timeRange: "21:33 - 21:40"
        ))
        #expect(metadata.ordinal == nil)
        #expect(metadata.ordinalText.isEmpty)

        let extentWithTitle = try #require(adapter.extent(
            at: 0,
            isSelected: false,
            contentWidth: 480,
            viewportHeight: 600
        ))
        #expect(
            extentWithTitle.naturalHeight
                >= PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
                + PlaybackSubtitleFocusMetrics.metadataHeight
        )
        #expect(extentWithTitle.resolvedHeight == extentWithTitle.naturalHeight)
        #expect(!extentWithTitle.isOversized)

        adapter.update(
            cues: [cue],
            totalCount: 1,
            displayTitle: "",
            generation: 1
        )
        #expect(adapter.metadata(at: 0) == nil)
        let extentWithoutTitle = try #require(adapter.extent(
            at: 0,
            isSelected: false,
            contentWidth: 480,
            viewportHeight: 600
        ))
        #expect(
            extentWithoutTitle.naturalHeight
                >= PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
        )
        #expect(
            extentWithTitle.naturalHeight - extentWithoutTitle.naturalHeight
                == PlaybackSubtitleFocusMetrics.metadataHeight
        )
        #expect(!adapter.setShowsCueGroup(true))
        adapter.invalidate()
        #expect(adapter.cueResult(at: 0) == nil)
        #expect(adapter.itemID(at: 0) == nil)
        adapter.update(
            cues: [cue],
            totalCount: 1,
            displayTitle: "Ave Mujica - 01",
            generation: 2
        )
        #expect(adapter.itemID(at: 0) == AnyHashable(Int64(42)))
    }

    @MainActor
    @Test
    func playbackCueResultMeasurementAndStatelessMetadataLayoutPreserveMetrics() throws {
        let emptyCue = PlaybackCueResult(
            itemID: AnyHashable(Int64(1)),
            primaryCueIdentity: AnyHashable(Int64(1)),
            primaryCueText: "",
            additionalCueTexts: [],
            metadata: nil
        )
        let cache = PlaybackCueResultMeasurementCache(capacity: 8)
        let fullViewportExtent = cache.extent(
            for: emptyCue,
            showsCueGroup: false,
            width: 320,
            viewportHeight: 400
        )
        #expect(
            fullViewportExtent.naturalHeight
                == PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
        )
        #expect(
            fullViewportExtent.resolvedHeight
                == PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
        )
        #expect(!fullViewportExtent.isOversized)

        let tightViewportExtent = cache.extent(
            for: emptyCue,
            showsCueGroup: false,
            width: 320,
            viewportHeight: 30
        )
        #expect(
            tightViewportExtent.naturalHeight
                == PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
        )
        #expect(tightViewportExtent.resolvedHeight == 30)
        #expect(tightViewportExtent.isOversized)

        let multiSegmentCue = PlaybackCueResult(
            itemID: AnyHashable(Int64(9)),
            primaryCueIdentity: AnyHashable(Int64(9)),
            primaryCueText: "Hello CueSeeker",
            additionalCueTexts: ["Second Line"],
            metadata: PlaybackCueMetadata(
                ordinal: 0,
                displayTitle: "Episode 01",
                timeRange: "00:01 - 00:03"
            )
        )
        let layout = PlaybackCueResultLayout()
        let plan = layout.prepare(
            result: multiSegmentCue,
            showsCueGroup: true,
            isSelected: true,
            width: 480,
            viewportHeight: 400
        )
        let resultRect = CGRect(
            x: 0,
            y: 0,
            width: 480,
            height: plan.extent.resolvedHeight
        )
        let lineRects = plan.visibleTypographicRects(in: resultRect)
        #expect(lineRects.count >= 2)
        let firstLineHit = try #require(layout.textSelectionHit(
            at: CGPoint(x: lineRects[0].minX + 1, y: lineRects[0].midY),
            in: resultRect
        ))
        #expect(
            firstLineHit.lineUTF16Range
                == NSRange(location: 0, length: "Hello CueSeeker".utf16.count)
        )
        #expect(
            layout.selectedText(forUTF16Range: firstLineHit.lineUTF16Range)
                == "Hello CueSeeker"
        )

        let withoutOrdinal = try #require(PlaybackCueMetadataLayout.makePlan(
            metadata: PlaybackCueMetadata(
                displayTitle: "A Very Long Episode Display Title For Truncation",
                timeRange: "01:23 - 01:45"
            ),
            width: 180
        ))
        #expect(withoutOrdinal.ordinalText.isEmpty)
        #expect(withoutOrdinal.ordinalFrame.width == 0)
        #expect(withoutOrdinal.displayTitleFrame.minX == 0)
        #expect(withoutOrdinal.timeRangeFrame.maxX <= 180)
        #expect(
            withoutOrdinal.displayTitleFrame.maxX
                + PlaybackSubtitleFocusMetrics.metadataItemGap
                <= withoutOrdinal.timeRangeFrame.minX
        )

        let withOrdinal = try #require(PlaybackCueMetadataLayout.makePlan(
            metadata: PlaybackCueMetadata(
                ordinal: 237,
                displayTitle: "A Very Long Episode Display Title For Truncation",
                timeRange: "01:23 - 01:45"
            ),
            width: 240
        ))
        #expect(withOrdinal.ordinalText == "#238")
        #expect(withOrdinal.ordinalFrame.width > 0)
        #expect(
            withOrdinal.ordinalFrame.maxX
                + PlaybackSubtitleFocusMetrics.metadataItemGap
                <= withOrdinal.displayTitleFrame.minX
        )
        #expect(withOrdinal.timeRangeFrame.maxX <= 240)
    }
}
