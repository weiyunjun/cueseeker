import CoreGraphics
import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct PlaybackSubtitleFocusLayoutTests {
    @MainActor
    @Test
    func playbackCueFooterFormatsCompleteAndPreviewLimitedCounts() {
        #expect(PlaybackCueFooterStatus.cues(totalCount: 6) == L("playback.cue_count.other", 6))
        #expect(PlaybackCueFooterStatus.cues(totalCount: -1) == L("playback.cue_count.other", 0))
        #expect(PlaybackCueFooterStatus.videos(totalCount: 4) == L("playback.video_count.other", 4))
        #expect(PlaybackCueFooterStatus.videos(totalCount: -1) == L("playback.video_count.other", 0))
        #expect(PlaybackCueFooterStatus.cues(totalCount: 1) == L("playback.cue_count.one"))
        #expect(PlaybackCueFooterStatus.videos(totalCount: 1) == L("playback.video_count.one"))
        #expect(PlaybackCueFooterStatus.excerptLists(totalCount: 1) == L("playback.excerpt_list_count.one"))
        #expect(PlaybackCueFooterStatus.excerptLists(totalCount: 0) == L("playback.excerpt_list_count.other", 0))
        #expect(PlaybackCueFooterStatus.searchResults(totalCount: 1) == L("playback.result_count.one"))
        #expect(PlaybackCueFooterStatus.searchResults(totalCount: 6) == L("playback.result_count.other", 6))
        #expect(PlaybackCueFooterStatus.searchResults(totalCount: 250) == L("playback.result_count.other", 250))
        #expect(PlaybackCueFooterStatus.searchResults(totalCount: -1) == L("playback.result_count.other", 0))
        #expect(PlaybackCueFooterStatus.collageCues(
            selectedCount: 1
        ) == L("playback.collage.selected_cue_count", 1, 100))
        #expect(PlaybackCueFooterStatus.collageCues(
            selectedCount: 0
        ) == L("playback.collage.selected_cue_count", 0, 100))
        #expect(PlaybackCueFooterStatus.collageCues(
            selectedCount: 100
        ) == L("playback.collage.selected_cue_count", 100, 100))
        #expect(PlaybackCueFooterStatus.collageCues(
            selectedCount: -1
        ) == L("playback.collage.selected_cue_count", 0, 100))

        var requestedCueActions: [PlaybackSubtitleFocusAction] = []
        let cueActions = PlaybackCueFooterAction.cueActions(playTitle: "Play") {
            requestedCueActions.append($0)
        }
        #expect(cueActions.map(\.id) == [.play, .excerpt, .more])
        #expect(cueActions.map(\.keys) == [
            .returnKey,
            .shortcut(.saveToExcerpt),
            .shortcut(.openMoreMenu),
        ])
        #expect(cueActions.map(\.menuKind) == [nil, .excerptDestination, .more])
        cueActions.forEach { $0.perform() }
        #expect(requestedCueActions == [.playFromThisCue, .excerpt, .openMoreMenu])

        var mediaPlayed = 0
        var mediaMore = 0
        let mediaActions = PlaybackCueFooterAction.mediaActions(
            playTitle: "Resume",
            onPlay: { mediaPlayed += 1 },
            onMore: { mediaMore += 1 }
        )
        #expect(mediaActions.map(\.id) == [.play, .more])
        #expect(mediaActions.map(\.title) == ["Resume", L("playback.more")])
        #expect(mediaActions.map(\.keys) == [.returnKey, .shortcut(.openMoreMenu)])
        #expect(mediaActions.map(\.menuKind) == [nil, .more])
        mediaActions[0].perform()
        mediaActions[1].perform()
        #expect(mediaPlayed == 1)
        #expect(mediaMore == 1)

        var copied = 0
        var exported = 0
        var selected = 0
        let collageActions = PlaybackCueFooterAction.collageActions(
            onCopy: { copied += 1 },
            onExport: { exported += 1 },
            onSelect: { selected += 1 }
        )
        #expect(collageActions.map(\.id) == [.select, .copyCollage, .exportCollage])
        #expect(collageActions.map(\.title) == [
            L("playback.select"),
            L("playback.collage.copy"),
            L("playback.collage.export"),
        ])
        #expect(collageActions.map(\.keys) == [
            .returnKey,
            .shortcut(.copyCollage),
            .shortcut(.exportCollage),
        ])
        collageActions[0].perform()
        collageActions[1].perform()
        collageActions[2].perform()
        #expect(selected == 1)
        #expect(copied == 1)
        #expect(exported == 1)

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
            timeRange: "21:33.000 - 21:40.000"
        ))
        #expect(metadata.ordinal == nil)
        #expect(metadata.ordinalText.isEmpty)

        adapter.update(
            cues: [cue],
            totalCount: 1,
            displayTitle: "Ave Mujica - 01",
            videoDuration: 5_400.0,
            generation: 1
        )
        #expect(adapter.metadata(at: 0) == PlaybackCueMetadata(
            displayTitle: "Ave Mujica - 01",
            timeRange: "00:21:33.000 - 00:21:40.000"
        ))

        let extentWithTitle = try #require(adapter.extent(
            at: 0,
            isSelected: false,
            contentWidth: 480,
            viewportHeight: 600
        ))
        #expect(
            extentWithTitle.resolvedHeight
                >= PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
                + PlaybackSubtitleFocusMetrics.metadataHeight
        )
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
            extentWithoutTitle.resolvedHeight
                >= PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
        )
        #expect(
            extentWithTitle.resolvedHeight - extentWithoutTitle.resolvedHeight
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
            tightViewportExtent.resolvedHeight
                == PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight
        )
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

    @Test
    func virtualReelShortListAnchorsAtTopEdgeWithoutScrolling() throws {
        let edgeInset = PlaybackVirtualReelLayout.edgeInset
        #expect(edgeInset == 20)
        let gap = PlaybackSubtitleFocusMetrics.cueGap
        let itemHeight: CGFloat = 64
        let viewport = CGSize(width: 800, height: 600)

        for fractionalOrdinal in [CGFloat(0), 0.5, 1.0, 2.0] {
            let layout = PlaybackVirtualReelLayout(
                viewportSize: viewport,
                totalCount: 3,
                loadedOrdinalRange: 0..<3,
                fractionalOrdinal: fractionalOrdinal
            )
            let placements = layout.resolvePlacements(
                itemID: { AnyHashable($0) },
                extent: { _ in Self.makeExtent(height: itemHeight) }
            )
            #expect(placements.map(\.ordinal) == [0, 1, 2])
            #expect(placements[0].rect.minY == edgeInset)
            #expect(placements[1].rect.minY == edgeInset + itemHeight + gap)
            #expect(placements[2].rect.minY == edgeInset + (itemHeight + gap) * 2)

            let capacity = layout.visibleCueCapacity(for: placements)
            let scrollbar = PlaybackSubtitleFocusNativeScrollbarMetrics(
                totalCount: 3,
                fractionalOrdinal: fractionalOrdinal,
                visibleCueCapacity: capacity
            )
            #expect(capacity == 3)
            #expect(scrollbar.presentation.vertical == nil)
        }
    }

    @Test
    func virtualReelLongListClampsBothEndsWithFullViewportAndOverscan() throws {
        let edgeInset = PlaybackVirtualReelLayout.edgeInset
        let gap = PlaybackSubtitleFocusMetrics.cueGap
        let itemHeight: CGFloat = 60
        let stride = itemHeight + gap
        let viewport = CGSize(width: 900, height: 600)
        let totalCount = 30

        func resolve(at fractionalOrdinal: CGFloat) -> (
            layout: PlaybackVirtualReelLayout,
            placements: [PlaybackVirtualReelItemPlacement]
        ) {
            let layout = PlaybackVirtualReelLayout(
                viewportSize: viewport,
                totalCount: totalCount,
                loadedOrdinalRange: 0..<totalCount,
                fractionalOrdinal: fractionalOrdinal
            )
            let placements = layout.resolvePlacements(
                itemID: { AnyHashable($0) },
                extent: { _ in Self.makeExtent(height: itemHeight) }
            )
            return (layout, placements)
        }

        // Top-clamped zone: ordinal 0..3 stay parked with item 0 at y == edgeInset and
        // downward placements cover the full viewport plus overscan.
        for ordinal in 0...3 {
            let (layout, placements) = resolve(at: CGFloat(ordinal))
            let first = try #require(placements.first)
            let last = try #require(placements.last)
            #expect(first.ordinal == 0)
            #expect(first.rect.minY == edgeInset)
            #expect(last.rect.minY > viewport.height)
            let belowViewportCount = placements.filter { $0.rect.minY > viewport.height }.count
            #expect(belowViewportCount >= PlaybackVirtualReelLayout.overscanItemCount)

            let scrollbar = PlaybackSubtitleFocusNativeScrollbarMetrics(
                totalCount: totalCount,
                fractionalOrdinal: CGFloat(ordinal),
                visibleCueCapacity: layout.visibleCueCapacity(for: placements)
            )
            #expect(scrollbar.presentation.vertical != nil)
        }

        // Midline zone: once target center crosses viewportHeight / 2, it centers normally.
        let (_, midPlacements) = resolve(at: 10)
        let focusedMid = try #require(midPlacements.first { $0.ordinal == 10 })
        #expect(abs(focusedMid.rect.midY - viewport.height / 2) < 0.001)

        // Bottom-clamped zone: near-end ordinals stay parked with last item bottom at
        // viewport.height - edgeInset and upward placements cover the full viewport plus overscan.
        for ordinal in (totalCount - 4)..<totalCount {
            let (_, placements) = resolve(at: CGFloat(ordinal))
            let first = try #require(placements.first)
            let last = try #require(placements.last)
            #expect(last.ordinal == totalCount - 1)
            #expect(abs(last.rect.maxY - (viewport.height - edgeInset)) < 0.001)
            #expect(first.rect.maxY < 0)
            let aboveViewportCount = placements.filter { $0.rect.maxY < 0 }.count
            #expect(aboveViewportCount >= PlaybackVirtualReelLayout.overscanItemCount)
        }

        // Continuity check at exact top-clamp release boundary.
        // Item 0 top reaches edgeInset when focusCenter = 300 - itemHeight/2 - edgeInset = 250.
        let releaseOrdinal = (viewport.height / 2 - itemHeight / 2 - edgeInset) / stride
        let (_, atRelease) = resolve(at: releaseOrdinal)
        let firstAtRelease = try #require(atRelease.first { $0.ordinal == 0 })
        #expect(abs(firstAtRelease.rect.minY - edgeInset) < 0.001)
    }

    @Test
    func virtualReelEdgeClampBoundariesPartialWindowResizeAndOversizedCue() throws {
        let edgeInset = PlaybackVirtualReelLayout.edgeInset
        // Exact fit (5 * 104 + 4 * 8 + edgeInset * 2 == viewportHeight).
        let exactFitHeight: CGFloat = 552 + edgeInset * 2
        let exactItemHeight: CGFloat = 104
        let exactViewport = CGSize(width: 800, height: exactFitHeight)
        let exactLayout = PlaybackVirtualReelLayout(
            viewportSize: exactViewport,
            totalCount: 5,
            loadedOrdinalRange: 0..<5,
            fractionalOrdinal: 4
        )
        let exactPlacements = exactLayout.resolvePlacements(
            itemID: { AnyHashable($0) },
            extent: { _ in Self.makeExtent(height: exactItemHeight) }
        )
        #expect(exactPlacements[0].rect.minY == edgeInset)
        #expect(exactPlacements[4].rect.maxY == exactViewport.height - edgeInset)
        #expect(exactLayout.visibleCueCapacity(for: exactPlacements) == 5)

        // Shrink viewport by 10px -> overflows, bottom item clamps at viewport.height - edgeInset.
        let smallerViewport = CGSize(width: 800, height: exactViewport.height - 10)
        let overflowLayout = PlaybackVirtualReelLayout(
            viewportSize: smallerViewport,
            totalCount: 5,
            loadedOrdinalRange: 0..<5,
            fractionalOrdinal: 4
        )
        let overflowPlacements = overflowLayout.resolvePlacements(
            itemID: { AnyHashable($0) },
            extent: { _ in Self.makeExtent(height: exactItemHeight) }
        )
        #expect(abs(overflowPlacements[4].rect.maxY - (smallerViewport.height - edgeInset)) < 0.001)
        #expect(abs(overflowPlacements[0].rect.minY - (edgeInset - 10)) < 0.001)
        #expect(overflowLayout.visibleCueCapacity(for: overflowPlacements) < 5)

        // Partial loaded window away from both dataset ends must not falsely clamp.
        let partialLayout = PlaybackVirtualReelLayout(
            viewportSize: CGSize(width: 800, height: 600),
            totalCount: 100,
            loadedOrdinalRange: 20..<40,
            fractionalOrdinal: 20
        )
        let partialPlacements = partialLayout.resolvePlacements(
            itemID: { AnyHashable($0) },
            extent: { _ in Self.makeExtent(height: 60) }
        )
        let item20 = try #require(partialPlacements.first { $0.ordinal == 20 })
        #expect(abs(item20.rect.midY - 300) < 0.001)

        // Single oversized cue keeps full natural height and spans edge-inset top to edge-inset bottom.
        let oversizedTop = PlaybackVirtualReelLayout(
            viewportSize: CGSize(width: 800, height: 600),
            totalCount: 1,
            loadedOrdinalRange: 0..<1,
            fractionalOrdinal: 0
        )
        let topPlacements = oversizedTop.resolvePlacements(
            itemID: { AnyHashable($0) },
            extent: { _ in Self.makeExtent(height: 900, isOversized: true) }
        )
        #expect(topPlacements.count == 1)
        #expect(topPlacements[0].rect.minY == edgeInset)
        #expect(topPlacements[0].rect.maxY == edgeInset + 900)

        let oversizedBottom = PlaybackVirtualReelLayout(
            viewportSize: CGSize(width: 800, height: 600),
            totalCount: 1,
            loadedOrdinalRange: 0..<1,
            fractionalOrdinal: 1
        )
        let bottomPlacements = oversizedBottom.resolvePlacements(
            itemID: { AnyHashable($0) },
            extent: { _ in Self.makeExtent(height: 900, isOversized: true) }
        )
        #expect(abs(bottomPlacements[0].rect.minY - (600 - edgeInset - 900)) < 0.001)
        #expect(abs(bottomPlacements[0].rect.maxY - (600 - edgeInset)) < 0.001)

        // Boundary oversized cue (usableViewportHeight < height <= viewportHeight) overflows edge insets cleanly.
        let boundaryExtent = Self.makeExtent(height: 580, isOversized: true)
        #expect(oversizedTop.tailTravelDistance(forResolvedHeight: 580) == 20)
        let boundaryTopPlacements = oversizedTop.resolvePlacements(
            itemID: { AnyHashable($0) },
            extent: { _ in boundaryExtent }
        )
        #expect(boundaryTopPlacements[0].rect.minY == 20)
        #expect(boundaryTopPlacements[0].rect.maxY == 600)
        #expect(oversizedTop.scrollbarMetrics(for: boundaryTopPlacements).overflowsViewport)
        let boundaryStepDown = try #require(oversizedTop.nextDiscreteStep(
            fromOrdinal: 0, direction: .forward, itemID: { AnyHashable($0) }, extent: { _ in boundaryExtent }, lineBands: { _ in [] }
        ))
        #expect(boundaryStepDown.ordinal == 0 && !boundaryStepDown.changesFocus)
        let boundaryBottomLayout = PlaybackVirtualReelLayout(
            viewportSize: CGSize(width: 800, height: 600),
            totalCount: 1,
            loadedOrdinalRange: 0..<1,
            fractionalOrdinal: boundaryStepDown.scrollPosition
        )
        let boundaryBottomPlacements = boundaryBottomLayout.resolvePlacements(
            itemID: { AnyHashable($0) },
            extent: { _ in boundaryExtent }
        )
        #expect(abs(boundaryBottomPlacements[0].rect.minY) < 0.5)
        #expect(abs(boundaryBottomPlacements[0].rect.maxY - 580) < 0.5)
        #expect(boundaryBottomLayout.nextDiscreteStep(
            fromOrdinal: 0, direction: .forward, itemID: { AnyHashable($0) }, extent: { _ in boundaryExtent }, lineBands: { _ in [] }
        ) == nil)
        let boundaryStepUp = try #require(boundaryBottomLayout.nextDiscreteStep(
            fromOrdinal: 0, direction: .backward, itemID: { AnyHashable($0) }, extent: { _ in boundaryExtent }, lineBands: { _ in [] }
        ))
        #expect(boundaryStepUp.ordinal == 0 && !boundaryStepUp.changesFocus && abs(boundaryStepUp.scrollPosition) < 0.001)
    }

    @MainActor
    @Test
    func oversizedCueForwardAndBackwardDiscreteSteppingAreSymmetric() throws {
        let edgeInset = PlaybackVirtualReelLayout.edgeInset
        let viewport = CGSize(width: 800, height: 600)
        let usableHeight = viewport.height - edgeInset * 2
        func bands(for height: CGFloat) -> [PlaybackVirtualReelLineBand] {
            stride(from: CGFloat(10), to: height - 10, by: 30).enumerated().map { idx, y in
                PlaybackVirtualReelLineBand(
                    target: .textCharacter(utf16Location: idx * 10),
                    minY: y,
                    maxY: min(height, y + 28),
                    characterRange: NSRange(location: idx * 10, length: 10)
                )
            }
        }

        // Forward: short(0) -> oversized(1, 780pt) -> short(2...9)
        let forwardHeights: [CGFloat] = [60, 780, 60, 60, 60, 60, 60, 60, 60, 60]
        func forwardLayout(_ pos: CGFloat) -> PlaybackVirtualReelLayout {
            PlaybackVirtualReelLayout(viewportSize: viewport, totalCount: forwardHeights.count, loadedOrdinalRange: 0..<forwardHeights.count, fractionalOrdinal: pos)
        }
        let fwdExtents = forwardHeights.map { Self.makeExtent(height: $0, isOversized: $0 > usableHeight) }

        let enterFwd = try #require(forwardLayout(0).nextDiscreteStep(
            fromOrdinal: 0, direction: .forward, itemID: { AnyHashable($0) }, extent: { fwdExtents[$0] }, lineBands: { bands(for: forwardHeights[$0]) }
        ))
        #expect(enterFwd.ordinal == 1)
        #expect(enterFwd.changesFocus)
        let enteredItem1 = try #require(forwardLayout(enterFwd.scrollPosition).resolvePlacements(itemID: { AnyHashable($0) }, extent: { fwdExtents[$0] }).first { $0.ordinal == 1 })
        #expect(abs(enteredItem1.rect.minY - edgeInset) < 0.001)

        // Page full screen inside oversized cue 1: band at y=580 starts at y=600, so full 600pt step places item 1 at minY=-580.
        let pageFwd = try #require(forwardLayout(enterFwd.scrollPosition).nextDiscreteStep(
            fromOrdinal: 1, direction: .forward, itemID: { AnyHashable($0) }, extent: { fwdExtents[$0] }, lineBands: { bands(for: forwardHeights[$0]) }
        ))
        #expect(pageFwd.ordinal == 1)
        #expect(!pageFwd.changesFocus)
        let afterPageFwd = forwardLayout(pageFwd.scrollPosition).resolvePlacements(itemID: { AnyHashable($0) }, extent: { fwdExtents[$0] })
        let pagedItem1 = try #require(afterPageFwd.first { $0.ordinal == 1 })
        let revealedItem2 = try #require(afterPageFwd.first { $0.ordinal == 2 })
        #expect(abs(pagedItem1.rect.minY + 580) < 0.5)
        #expect(pagedItem1.rect.maxY < viewport.height / 2)
        #expect(revealedItem2.rect.midY <= viewport.height / 2)

        // Next forward step moves focus to item 2 without bouncing the reel backward.
        let focusItem2 = try #require(forwardLayout(pageFwd.scrollPosition).nextDiscreteStep(
            fromOrdinal: 1, direction: .forward, itemID: { AnyHashable($0) }, extent: { fwdExtents[$0] }, lineBands: { bands(for: forwardHeights[$0]) }
        ))
        #expect(focusItem2.ordinal == 2)
        #expect(focusItem2.changesFocus)
        #expect(abs(focusItem2.scrollPosition - pageFwd.scrollPosition) < 0.001)

        // Next forward step crosses midline onto item 3 and resumes centered scrolling.
        let centerItem3 = try #require(forwardLayout(focusItem2.scrollPosition).nextDiscreteStep(
            fromOrdinal: 2, direction: .forward, itemID: { AnyHashable($0) }, extent: { fwdExtents[$0] }, lineBands: { bands(for: forwardHeights[$0]) }
        ))
        #expect(centerItem3.ordinal == 3)
        #expect(centerItem3.changesFocus)
        let centeredItem3 = try #require(forwardLayout(centerItem3.scrollPosition).resolvePlacements(itemID: { AnyHashable($0) }, extent: { fwdExtents[$0] }).first { $0.ordinal == 3 })
        #expect(abs(centeredItem3.rect.midY - viewport.height / 2) < 0.5)

        // Symmetric backward: short(0...7) <- oversized(8, 780pt) <- short(9...11)
        let backwardHeights: [CGFloat] = [60, 60, 60, 60, 60, 60, 60, 60, 780, 60, 60, 60]
        func backwardLayout(_ pos: CGFloat) -> PlaybackVirtualReelLayout {
            PlaybackVirtualReelLayout(viewportSize: viewport, totalCount: backwardHeights.count, loadedOrdinalRange: 0..<backwardHeights.count, fractionalOrdinal: pos)
        }
        let bwdExtents = backwardHeights.map { Self.makeExtent(height: $0, isOversized: $0 > usableHeight) }

        let enterBwd = try #require(backwardLayout(9).nextDiscreteStep(
            fromOrdinal: 9, direction: .backward, itemID: { AnyHashable($0) }, extent: { bwdExtents[$0] }, lineBands: { bands(for: backwardHeights[$0]) }
        ))
        #expect(enterBwd.ordinal == 8)
        #expect(enterBwd.changesFocus)
        let enteredItem8 = try #require(backwardLayout(enterBwd.scrollPosition).resolvePlacements(itemID: { AnyHashable($0) }, extent: { bwdExtents[$0] }).first { $0.ordinal == 8 })
        #expect(abs(enteredItem8.rect.maxY - (viewport.height - edgeInset)) < 0.5)

        // Page full screen backward inside item 8: line straddling y=0 ([-10, +18]) aligns its bottom to y=600 (step=582).
        let pageBwd = try #require(backwardLayout(enterBwd.scrollPosition).nextDiscreteStep(
            fromOrdinal: 8, direction: .backward, itemID: { AnyHashable($0) }, extent: { bwdExtents[$0] }, lineBands: { bands(for: backwardHeights[$0]) }
        ))
        #expect(pageBwd.ordinal == 8)
        #expect(!pageBwd.changesFocus)
        let afterPageBwd = backwardLayout(pageBwd.scrollPosition).resolvePlacements(itemID: { AnyHashable($0) }, extent: { bwdExtents[$0] })
        let pagedItem8 = try #require(afterPageBwd.first { $0.ordinal == 8 })
        let revealedItem7 = try #require(afterPageBwd.first { $0.ordinal == 7 })
        #expect(abs(pagedItem8.rect.minY - 382) < 0.5)
        #expect(revealedItem7.rect.midY >= viewport.height / 2)

        // Next backward step moves focus to lower-half cue 7 without bouncing forward.
        let focusItem7 = try #require(backwardLayout(pageBwd.scrollPosition).nextDiscreteStep(
            fromOrdinal: 8, direction: .backward, itemID: { AnyHashable($0) }, extent: { bwdExtents[$0] }, lineBands: { bands(for: backwardHeights[$0]) }
        ))
        #expect(focusItem7.ordinal == 7)
        #expect(focusItem7.changesFocus)
        #expect(abs(focusItem7.scrollPosition - pageBwd.scrollPosition) < 0.001)

        // Next backward step crosses above midline onto item 6 and resumes centered scrolling.
        let centerItem6 = try #require(backwardLayout(focusItem7.scrollPosition).nextDiscreteStep(
            fromOrdinal: 7, direction: .backward, itemID: { AnyHashable($0) }, extent: { bwdExtents[$0] }, lineBands: { bands(for: backwardHeights[$0]) }
        ))
        #expect(centerItem6.ordinal == 6)
        #expect(centerItem6.changesFocus)
        let centeredItem6 = try #require(backwardLayout(centerItem6.scrollPosition).resolvePlacements(itemID: { AnyHashable($0) }, extent: { bwdExtents[$0] }).first { $0.ordinal == 6 })
        #expect(abs(centeredItem6.rect.midY - viewport.height / 2) < 0.5)
    }

    @MainActor
    @Test
    func singleOversizedCueShowsFullRangeScrollbarAndStaysInPlaceOnSettle() throws {
        let edgeInset = PlaybackVirtualReelLayout.edgeInset
        let viewport = CGSize(width: 800, height: 600)
        let extent = Self.makeExtent(height: 1500, isOversized: true)
        func makeLayout(_ pos: CGFloat) -> PlaybackVirtualReelLayout {
            PlaybackVirtualReelLayout(viewportSize: viewport, totalCount: 1, loadedOrdinalRange: 0..<1, fractionalOrdinal: pos)
        }

        let topLayout = makeLayout(0)
        let topResolved = topLayout.resolveLayout(itemID: { AnyHashable($0) }, extent: { _ in extent })
        let topMetrics = topLayout.scrollbarMetrics(for: topResolved.placements)
        let topVertical = try #require(topMetrics.presentation.vertical)
        #expect(abs(topVertical.visibleFraction - (viewport.height / (1500 + edgeInset * 2))) < 0.001)
        #expect(abs(topVertical.positionFraction) < 0.001)
        #expect(topLayout.nextDiscreteStep(fromOrdinal: 0, direction: .backward, itemID: { AnyHashable($0) }, extent: { _ in extent }, lineBands: { _ in [] }) == nil)
        let midStep = try #require(topLayout.nextDiscreteStep(fromOrdinal: 0, direction: .forward, itemID: { AnyHashable($0) }, extent: { _ in extent }, lineBands: { _ in [] }))
        #expect(midStep.ordinal == 0)
        #expect(!midStep.changesFocus)

        let midPos = topMetrics.fractionalOrdinal(for: 0.5)
        let midLayout = makeLayout(midPos)
        let midResolved = midLayout.resolveLayout(itemID: { AnyHashable($0) }, extent: { _ in extent })
        #expect(abs(midResolved.placements[0].rect.minY - (-450)) < 0.5)
        #expect(midLayout.shouldStayInPlaceOnSettle(placements: midResolved.placements, edgeClampShift: midResolved.edgeClampShift))

        let endPos = topMetrics.fractionalOrdinal(for: 1.0)
        let endLayout = makeLayout(endPos)
        let endResolved = endLayout.resolveLayout(itemID: { AnyHashable($0) }, extent: { _ in extent })
        #expect(abs(endResolved.placements[0].rect.maxY - (viewport.height - edgeInset)) < 0.5)
        #expect(endLayout.nextDiscreteStep(fromOrdinal: 0, direction: .forward, itemID: { AnyHashable($0) }, extent: { _ in extent }, lineBands: { _ in [] }) == nil)
        let backStep = try #require(endLayout.nextDiscreteStep(fromOrdinal: 0, direction: .backward, itemID: { AnyHashable($0) }, extent: { _ in extent }, lineBands: { _ in [] }))
        #expect(backStep.ordinal == 0)
        #expect(!backStep.changesFocus)
    }

    @MainActor
    @Test
    func resizeCharacterAnchorRoundTripPreservesTopLeftLineAndCenteredMode() throws {
        let longText = (1...24).map { "Segment \($0) wraps across narrow and wide viewports cleanly." }.joined(separator: " ")
        let cues = [
            PlaybackCueResult(itemID: AnyHashable(Int64(1)), primaryCueIdentity: AnyHashable(Int64(1)), primaryCueText: "Opening short cue.", additionalCueTexts: [], metadata: nil),
            PlaybackCueResult(itemID: AnyHashable(Int64(2)), primaryCueIdentity: AnyHashable(Int64(2)), primaryCueText: longText, additionalCueTexts: [], metadata: PlaybackCueMetadata(ordinal: 1, displayTitle: "Episode 01", timeRange: "00:10 - 00:50")),
            PlaybackCueResult(itemID: AnyHashable(Int64(3)), primaryCueIdentity: AnyHashable(Int64(3)), primaryCueText: "Closing short cue.", additionalCueTexts: [], metadata: nil),
        ]
        let cache = PlaybackCueResultMeasurementCache(capacity: 32)
        func layoutAt(width: CGFloat, height: CGFloat, pos: CGFloat) -> PlaybackVirtualReelLayout {
            PlaybackVirtualReelLayout(viewportSize: CGSize(width: width, height: height), totalCount: cues.count, loadedOrdinalRange: 0..<cues.count, fractionalOrdinal: pos, usesFullWidth: true)
        }
        func extentAt(_ layout: PlaybackVirtualReelLayout, _ ordinal: Int) -> PlaybackVirtualReelItemExtent {
            cache.extent(for: cues[ordinal], showsCueGroup: false, width: layout.contentWidth, viewportHeight: layout.usableViewportHeight)
        }
        func bandsAt(_ layout: PlaybackVirtualReelLayout, _ ordinal: Int) -> [PlaybackVirtualReelLineBand] {
            _ = extentAt(layout, ordinal)
            return cache.cachedLayout(for: cues[ordinal], showsCueGroup: false, width: layout.contentWidth).plan?.lineBands() ?? []
        }

        // 1. Mid-scroll inside oversized cue: read-only character anchor round-trips identically (480 -> 260 -> 800 -> 480).
        let baseStart = layoutAt(width: 480, height: 300, pos: 1)
        let scrolledPos = baseStart.fractionalOrdinal(afterMovingBy: 260, from: 1, extent: { extentAt(baseStart, $0) })
        let baseScrolled = layoutAt(width: 480, height: 300, pos: scrolledPos)
        let baseResolved = baseScrolled.resolveLayout(itemID: { cues[$0].itemID }, extent: { extentAt(baseScrolled, $0) })
        let anchor = try #require(baseScrolled.captureResizeAnchor(
            selectedOrdinal: 1, placements: baseResolved.placements, edgeClampShift: baseResolved.edgeClampShift, lineBands: { bandsAt(baseScrolled, $0) }
        ))
        guard case .visualLine(let anchorOrdinal, _, .textCharacter(let loc), let expectedTopOffset) = anchor else {
            Issue.record("Expected visualLine textCharacter anchor, got \(anchor)")
            return
        }
        #expect(anchorOrdinal == 1)
        #expect(loc > 0)

        for probeWidth in [CGFloat(260), CGFloat(800)] {
            let resized = layoutAt(width: probeWidth, height: 300, pos: scrolledPos)
            let restoredPos = try #require(resized.restoredFractionalOrdinal(
                for: anchor, itemID: { cues[$0].itemID }, extent: { extentAt(resized, $0) }, lineBands: { bandsAt(resized, $0) }
            ))
            let settled = layoutAt(width: probeWidth, height: 300, pos: restoredPos)
            let item = try #require(settled.resolvePlacements(itemID: { cues[$0].itemID }, extent: { extentAt(settled, $0) }).first { $0.ordinal == 1 })
            let anchoredBand = try #require(bandsAt(settled, 1).first { $0.characterRange.map { loc >= $0.location && loc < NSMaxRange($0) } == true })
            #expect(abs((item.rect.minY + anchoredBand.minY) - expectedTopOffset) < 1.0)
        }

        let roundTripTarget = layoutAt(width: 480, height: 300, pos: 0)
        let roundTripPos = try #require(roundTripTarget.restoredFractionalOrdinal(
            for: anchor, itemID: { cues[$0].itemID }, extent: { extentAt(roundTripTarget, $0) }, lineBands: { bandsAt(roundTripTarget, $0) }
        ))
        #expect(abs(roundTripPos - scrolledPos) < 0.001)

        // 2. Top origin & centered normal cue transitions (centered -> top-aligned when shrunk -> centered when restored).
        let topOriginLayout = layoutAt(width: 480, height: 300, pos: 0)
        let topOriginResolved = topOriginLayout.resolveLayout(itemID: { cues[$0].itemID }, extent: { extentAt(topOriginLayout, $0) })
        #expect(topOriginLayout.captureResizeAnchor(
            selectedOrdinal: 0, placements: topOriginResolved.placements, edgeClampShift: topOriginResolved.edgeClampShift, lineBands: { bandsAt(topOriginLayout, $0) }
        ) == .topOrigin)

        let centeredShort = PlaybackVirtualReelLayout(viewportSize: CGSize(width: 600, height: 600), totalCount: 10, loadedOrdinalRange: 0..<10, fractionalOrdinal: 5)
        let centeredResolved = centeredShort.resolveLayout(itemID: { AnyHashable($0) }, extent: { _ in Self.makeExtent(height: 120) })
        let centeredAnchor = try #require(centeredShort.captureResizeAnchor(
            selectedOrdinal: 5, placements: centeredResolved.placements, edgeClampShift: centeredResolved.edgeClampShift, lineBands: { _ in [] }
        ))
        #expect(centeredAnchor == .centeredCue(ordinal: 5))
        let shrunk = PlaybackVirtualReelLayout(viewportSize: CGSize(width: 600, height: 100), totalCount: 10, loadedOrdinalRange: 0..<10, fractionalOrdinal: 5)
        let shrunkPos = try #require(shrunk.restoredFractionalOrdinal(for: centeredAnchor, itemID: { AnyHashable($0) }, extent: { _ in Self.makeExtent(height: 120, isOversized: true) }, lineBands: { _ in [] }))
        let shrunkItem5 = try #require(PlaybackVirtualReelLayout(viewportSize: CGSize(width: 600, height: 100), totalCount: 10, loadedOrdinalRange: 0..<10, fractionalOrdinal: shrunkPos)
            .resolvePlacements(itemID: { AnyHashable($0) }, extent: { _ in Self.makeExtent(height: 120, isOversized: true) }).first { $0.ordinal == 5 })
        #expect(abs(shrunkItem5.rect.minY - shrunk.resolvedEdgeInset) < 0.001)
    }

    @MainActor
    @Test
    func clippedNonOversizedCueAfterTallResizeRestoresFullCueBeforeSteppingAway() throws {
        let multiLineText = (1...12).map { "Line \($0) tall resize anchor verification text." }.joined(separator: " ")
        let cache = PlaybackCueResultMeasurementCache(capacity: 32)
        func makeCue(_ id: Int64, _ text: String) -> PlaybackCueResult {
            PlaybackCueResult(itemID: AnyHashable(id), primaryCueIdentity: AnyHashable(id), primaryCueText: text, additionalCueTexts: [], metadata: nil)
        }
        func makeReel(_ cues: [PlaybackCueResult], height: CGFloat, pos: CGFloat) -> PlaybackVirtualReelLayout {
            PlaybackVirtualReelLayout(viewportSize: CGSize(width: 480, height: height), totalCount: cues.count, loadedOrdinalRange: 0..<cues.count, fractionalOrdinal: pos, usesFullWidth: true)
        }
        func extentAt(_ cues: [PlaybackCueResult], _ layout: PlaybackVirtualReelLayout, _ ordinal: Int) -> PlaybackVirtualReelItemExtent {
            cache.extent(for: cues[ordinal], showsCueGroup: false, width: layout.contentWidth, viewportHeight: layout.usableViewportHeight)
        }
        func bandsAt(_ cues: [PlaybackCueResult], _ layout: PlaybackVirtualReelLayout, _ ordinal: Int) -> [PlaybackVirtualReelLineBand] {
            _ = extentAt(cues, layout, ordinal)
            return cache.cachedLayout(for: cues[ordinal], showsCueGroup: false, width: layout.contentWidth).plan?.lineBands() ?? []
        }

        // Measure natural height of the target cue to choose exact short (oversized) and tall (non-oversized) heights.
        let sampleCue = makeCue(100, multiLineText)
        let probeLayout = makeReel([sampleCue], height: 220, pos: 0)
        let naturalH = extentAt([sampleCue], probeLayout, 0).resolvedHeight
        let shortH = max(140, (naturalH * 0.65).rounded(.down))
        let tallH = (naturalH + 60).rounded(.up)
        #expect(naturalH > shortH - PlaybackVirtualReelLayout.edgeInset * 2)
        #expect(naturalH < tallH - PlaybackVirtualReelLayout.edgeInset * 2)

        // 1. Top-clipped after tall resize: ordinal == 0 and ordinal > 0 both restore full cue on first ↑ before stepping away.
        for (cues, targetOrdinal, expectsSecondStepOrdinal) in [
            ([makeCue(1, multiLineText), makeCue(2, "N1."), makeCue(3, "N2."), makeCue(4, "N3."), makeCue(5, "N4."), makeCue(6, "N5.")], 0, Optional<Int>.none),
            ([makeCue(10, "Prev."), makeCue(11, multiLineText), makeCue(12, "N1."), makeCue(13, "N2."), makeCue(14, "N3."), makeCue(15, "N4."), makeCue(16, "N5.")], 1, Optional(0)),
        ] {
            let startShort = makeReel(cues, height: shortH, pos: CGFloat(targetOrdinal))
            let pagedDown = try #require(startShort.nextDiscreteStep(
                fromOrdinal: targetOrdinal, direction: .forward,
                itemID: { cues[$0].itemID }, extent: { extentAt(cues, startShort, $0) }, lineBands: { bandsAt(cues, startShort, $0) }
            ))
            #expect(pagedDown.ordinal == targetOrdinal && !pagedDown.changesFocus)
            let shortLower = makeReel(cues, height: shortH, pos: pagedDown.scrollPosition)
            let shortLowerResolved = shortLower.resolveLayout(itemID: { cues[$0].itemID }, extent: { extentAt(cues, shortLower, $0) })
            let anchor = try #require(shortLower.captureResizeAnchor(
                selectedOrdinal: targetOrdinal, placements: shortLowerResolved.placements,
                edgeClampShift: shortLowerResolved.edgeClampShift, lineBands: { bandsAt(cues, shortLower, $0) }
            ))

            let tallProbe = makeReel(cues, height: tallH, pos: pagedDown.scrollPosition)
            let restoredPos = try #require(tallProbe.restoredFractionalOrdinal(
                for: anchor, itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallProbe, $0) }, lineBands: { bandsAt(cues, tallProbe, $0) }
            ))
            let tallClipped = makeReel(cues, height: tallH, pos: restoredPos)
            let clippedPlacement = try #require(tallClipped.resolvePlacements(itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallClipped, $0) }).first { $0.ordinal == targetOrdinal })
            #expect(!clippedPlacement.extent.isOversized)
            #expect(clippedPlacement.rect.minY < -0.5)

            // First ↑ restores full cue without changing focus.
            let restoreStep = try #require(tallClipped.nextDiscreteStep(
                fromOrdinal: targetOrdinal, direction: .backward,
                itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallClipped, $0) }, lineBands: { bandsAt(cues, tallClipped, $0) }
            ))
            #expect(restoreStep.ordinal == targetOrdinal)
            #expect(!restoreStep.changesFocus)
            let tallRestored = makeReel(cues, height: tallH, pos: restoreStep.scrollPosition)
            let fullPlacement = try #require(tallRestored.resolvePlacements(itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallRestored, $0) }).first { $0.ordinal == targetOrdinal })
            #expect(fullPlacement.rect.minY >= PlaybackVirtualReelLayout.edgeInset - 0.5 && fullPlacement.rect.maxY <= tallH - PlaybackVirtualReelLayout.edgeInset + 0.5)

            // Second ↑ either stops at ordinal 0 or steps to previous cue.
            let secondStep = tallRestored.nextDiscreteStep(
                fromOrdinal: targetOrdinal, direction: .backward,
                itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallRestored, $0) }, lineBands: { bandsAt(cues, tallRestored, $0) }
            )
            #expect(secondStep?.ordinal == expectsSecondStepOrdinal)
            if expectsSecondStepOrdinal != nil { #expect(secondStep?.changesFocus == true) }
        }

        // 2. Symmetric bottom-clipped after tall resize: middle and last cue restore full cue on first ↓ before stepping away.
        for (cues, targetOrdinal, expectsSecondStepOrdinal) in [
            ([makeCue(20, "A."), makeCue(21, "B."), makeCue(22, "C."), makeCue(23, multiLineText), makeCue(24, "D.")], 3, Optional(4)),
            ([makeCue(30, "A."), makeCue(31, "B."), makeCue(32, "C."), makeCue(33, multiLineText)], 3, Optional<Int>.none),
        ] {
            let shortBase = makeReel(cues, height: shortH, pos: CGFloat(targetOrdinal))
            let bottomAlignedPos = shortBase.fractionalOrdinal(
                afterMovingBy: naturalH - shortBase.usableViewportHeight, from: CGFloat(targetOrdinal), extent: { extentAt(cues, shortBase, $0) }
            )
            let shortBottom = makeReel(cues, height: shortH, pos: bottomAlignedPos)
            let pagedUp = try #require(shortBottom.nextDiscreteStep(
                fromOrdinal: targetOrdinal, direction: .backward,
                itemID: { cues[$0].itemID }, extent: { extentAt(cues, shortBottom, $0) }, lineBands: { bandsAt(cues, shortBottom, $0) }
            ))
            #expect(pagedUp.ordinal == targetOrdinal && !pagedUp.changesFocus)
            let shortUpper = makeReel(cues, height: shortH, pos: pagedUp.scrollPosition)
            let shortUpperResolved = shortUpper.resolveLayout(itemID: { cues[$0].itemID }, extent: { extentAt(cues, shortUpper, $0) })
            let anchor = try #require(shortUpper.captureResizeAnchor(
                selectedOrdinal: targetOrdinal, placements: shortUpperResolved.placements,
                edgeClampShift: shortUpperResolved.edgeClampShift, lineBands: { bandsAt(cues, shortUpper, $0) }
            ))

            let tallProbe = makeReel(cues, height: tallH, pos: pagedUp.scrollPosition)
            let restoredPos = try #require(tallProbe.restoredFractionalOrdinal(
                for: anchor, itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallProbe, $0) }, lineBands: { bandsAt(cues, tallProbe, $0) }
            ))
            let tallClipped = makeReel(cues, height: tallH, pos: restoredPos)
            let clippedPlacement = try #require(tallClipped.resolvePlacements(itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallClipped, $0) }).first { $0.ordinal == targetOrdinal })
            #expect(!clippedPlacement.extent.isOversized)
            #expect(clippedPlacement.rect.maxY > tallH + 0.5)

            // First ↓ restores full cue without changing focus.
            let restoreStep = try #require(tallClipped.nextDiscreteStep(
                fromOrdinal: targetOrdinal, direction: .forward,
                itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallClipped, $0) }, lineBands: { bandsAt(cues, tallClipped, $0) }
            ))
            #expect(restoreStep.ordinal == targetOrdinal)
            #expect(!restoreStep.changesFocus)
            let tallRestored = makeReel(cues, height: tallH, pos: restoreStep.scrollPosition)
            let fullPlacement = try #require(tallRestored.resolvePlacements(itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallRestored, $0) }).first { $0.ordinal == targetOrdinal })
            #expect(fullPlacement.rect.minY >= PlaybackVirtualReelLayout.edgeInset - 0.5 && fullPlacement.rect.maxY <= tallH - PlaybackVirtualReelLayout.edgeInset + 0.5)

            // Second ↓ either stops at last cue or steps to next cue.
            let secondStep = tallRestored.nextDiscreteStep(
                fromOrdinal: targetOrdinal, direction: .forward,
                itemID: { cues[$0].itemID }, extent: { extentAt(cues, tallRestored, $0) }, lineBands: { bandsAt(cues, tallRestored, $0) }
            )
            #expect(secondStep?.ordinal == expectsSecondStepOrdinal)
            if expectsSecondStepOrdinal != nil { #expect(secondStep?.changesFocus == true) }
        }
    }

    @MainActor
    @Test
    func collageTimelineHidingUncheckedMarkerPreservesCueIndentAndSkipsAdjacentConnectors() throws {
        let row0 = CGRect(x: 32, y: 20, width: 400, height: 64)
        let row1 = CGRect(x: 32, y: 92, width: 400, height: 64)
        let row2 = CGRect(x: 32, y: 164, width: 400, height: 64)

        let checked0 = PlaybackCueTimelineLayout.rowLayout(in: row0, usesCheckbox: true, showsMarker: true)
        let checked1 = PlaybackCueTimelineLayout.rowLayout(in: row1, usesCheckbox: true, showsMarker: true)
        let hidden1 = PlaybackCueTimelineLayout.rowLayout(in: row1, usesCheckbox: true, showsMarker: false)
        let checked2 = PlaybackCueTimelineLayout.rowLayout(in: row2, usesCheckbox: true, showsMarker: true)

        // Hidden marker preserves the exact leading cue horizontal slot so text never shifts.
        #expect(!checked1.markerRect.isEmpty)
        #expect(hidden1.markerRect.isEmpty)
        #expect(hidden1.cueRect == checked1.cueRect)
        #expect(
            hidden1.cueRect.minX - row1.minX
                == PlaybackCueTimelineLayout.leadingAccessoryWidth(usesCheckbox: true)
        )

        // Connectors render only between adjacent rows that both show a checkbox marker.
        #expect(PlaybackCueTimelineLayout.connectorRect(from: checked0, to: checked1) != nil)
        #expect(PlaybackCueTimelineLayout.connectorRect(from: checked0, to: hidden1) == nil)
        #expect(PlaybackCueTimelineLayout.connectorRect(from: hidden1, to: checked2) == nil)
    }

    @Test
    func playbackFooterLayoutSeparatesStatusAndRightAlignsWrappedRows() throws {
        let status = CGSize(width: 60, height: 16)
        let actions = [
            CGSize(width: 80, height: 28),
            CGSize(width: 140, height: 28),
            CGSize(width: 70, height: 28),
        ]
        // Single-line required width: 60 + 12 + (80 + 8 + 140 + 8 + 70) = 378.
        let wide = PlaybackFooterLayout.plan(in: 500, statusSize: status, actionSizes: actions)
        #expect(wide.size == CGSize(width: 500, height: 28))
        #expect(wide.statusFrame == CGRect(x: 0, y: 6, width: 60, height: 16))
        #expect(wide.actionFrames == [
            CGRect(x: 194, y: 0, width: 80, height: 28),
            CGRect(x: 282, y: 0, width: 140, height: 28),
            CGRect(x: 430, y: 0, width: 70, height: 28),
        ])

        let exactFit = PlaybackFooterLayout.plan(in: 378, statusSize: status, actionSizes: actions)
        #expect(exactFit.size == CGSize(width: 378, height: 28))
        #expect(exactFit.actionFrames[0].minX == status.width + 12)
        #expect(exactFit.actionFrames[2].maxX == 378)

        // Width 320: Row 1 fits status + [0, 1] (60 + 12 + 228 = 300 <= 320); Row 2 right-aligns [2].
        let wrappedOne = PlaybackFooterLayout.plan(in: 320, statusSize: status, actionSizes: actions)
        #expect(wrappedOne.size == CGSize(width: 320, height: 60))
        #expect(wrappedOne.statusFrame == CGRect(x: 0, y: 6, width: 60, height: 16))
        #expect(wrappedOne.actionFrames == [
            CGRect(x: 92, y: 0, width: 80, height: 28),
            CGRect(x: 180, y: 0, width: 140, height: 28),
            CGRect(x: 250, y: 32, width: 70, height: 28),
        ])

        // Extreme narrow width 140: Row 1 holds only status (budget 68 < 80); Row 2+ use full width right-aligned.
        let extremeNarrow = PlaybackFooterLayout.plan(in: 140, statusSize: status, actionSizes: actions)
        #expect(extremeNarrow.size == CGSize(width: 140, height: 16 + 4 + 28 + 4 + 28 + 4 + 28))
        #expect(extremeNarrow.statusFrame == CGRect(x: 0, y: 0, width: 60, height: 16))
        #expect(extremeNarrow.actionFrames == [
            CGRect(x: 60, y: 20, width: 80, height: 28),
            CGRect(x: 0, y: 52, width: 140, height: 28),
            CGRect(x: 70, y: 84, width: 70, height: 28),
        ])

        // No status (Command Panel root): buttons right-align directly and wrap right-aligned.
        let rootWide = PlaybackFooterLayout.plan(in: 400, statusSize: nil, actionSizes: [actions[0], actions[2]])
        #expect(rootWide.statusFrame == nil)
        #expect(rootWide.actionFrames == [
            CGRect(x: 242, y: 0, width: 80, height: 28),
            CGRect(x: 330, y: 0, width: 70, height: 28),
        ])

        // Status only (empty secondary page): status stays left-aligned with no action frames.
        let statusOnly = PlaybackFooterLayout.plan(in: 300, statusSize: status, actionSizes: [])
        #expect(statusOnly.size == CGSize(width: 300, height: 16))
        #expect(statusOnly.statusFrame == CGRect(x: 0, y: 0, width: 60, height: 16))
        #expect(statusOnly.actionFrames.isEmpty)
    }

    private static func makeExtent(
        height: CGFloat,
        isOversized: Bool = false
    ) -> PlaybackVirtualReelItemExtent {
        PlaybackVirtualReelItemExtent(
            visualLineCount: 1,
            visualLineStackHeight: height,
            resolvedContentHeight: height,
            firstVisualLineCenterOffset: height / 2,
            resolvedHeight: height,
            isOversized: isOversized
        )
    }
}
