import CoreGraphics
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct PlaybackMediaSelectionTests {
    @Test
    func playbackMediaSelectionUsesVisualGridDirectionsAndScrollTargets() throws {
        let selection = PlaybackMediaSelectionStore()
        selection.replaceItems(
            orderedItemIDs: ["0", "1", "2", "3", "4", "5"],
            availableItemIDs: ["0", "2", "3", "4", "5"],
            resetsSelection: true
        )
        selection.updateColumnCount(3)
        #expect(selection.columnCount == 3)

        #expect(selection.selectedItemID == "0")
        let initialRequest = try #require(selection.scrollRequest)
        #expect(initialRequest.itemID == "0")
        #expect(selection.pendingScrollRequest == initialRequest)
        selection.markScrollRequestHandled(sequence: initialRequest.sequence)
        #expect(selection.pendingScrollRequest == nil)

        #expect(selection.move(.right))
        #expect(selection.selectedItemID == "2")
        let rightRequest = try #require(selection.scrollRequest)
        #expect(rightRequest.itemID == "2")
        #expect(rightRequest.sequence > initialRequest.sequence)
        #expect(selection.pendingScrollRequest == rightRequest)
        #expect(!selection.move(.right))

        #expect(selection.move(.down))
        #expect(selection.selectedItemID == "5")
        #expect(selection.scrollRequest?.itemID == "5")
        #expect(!selection.move(.down))

        #expect(selection.move(.left))
        #expect(selection.selectedItemID == "4")
        #expect(selection.scrollRequest?.itemID == "4")

        #expect(selection.move(.left))
        #expect(selection.selectedItemID == "3")
        #expect(selection.scrollRequest?.itemID == "3")

        #expect(selection.move(.up))
        #expect(selection.selectedItemID == "0")
        #expect(selection.scrollRequest?.itemID == "0")
        #expect(!selection.move(.left))
        #expect(!selection.move(.up))

        selection.recordScrollOffsetY(37.5)
        #expect(selection.scrollOffsetY == 37.5)

        let requestBeforeResize = try #require(selection.scrollRequest)
        selection.updateColumnCount(2)
        #expect(selection.columnCount == 2)
        #expect(selection.scrollRequest == requestBeforeResize)

        selection.updateColumnCount(6)
        #expect(selection.columnCount == 6)
    }

    @Test
    func playbackMediaSelectionHasNoSelectionWhenEveryItemIsUnavailable() {
        let selection = PlaybackMediaSelectionStore()
        selection.replaceItems(
            orderedItemIDs: ["0", "1"],
            availableItemIDs: [],
            resetsSelection: true
        )

        #expect(selection.selectedItemID == nil)
        #expect(selection.scrollRequest == nil)
        #expect(!selection.move(.right))
        #expect(!selection.move(.down))
    }

    @Test
    func playbackMediaSelectionUsesAvailablePreferredInitialItem() {
        let selection = PlaybackMediaSelectionStore()
        selection.replaceItems(
            orderedItemIDs: ["0", "1", "2"],
            availableItemIDs: ["0", "2"],
            resetsSelection: true,
            preferredSelectionID: "2"
        )

        #expect(selection.selectedItemID == "2")
        #expect(selection.scrollRequest?.itemID == "2")

        selection.replaceItems(
            orderedItemIDs: ["0", "1", "2"],
            availableItemIDs: ["0", "2"],
            resetsSelection: true,
            preferredSelectionID: "1"
        )

        #expect(selection.selectedItemID == "0")
        #expect(selection.scrollRequest?.itemID == "0")
    }

    @Test
    func playbackMediaSelectionTargetIndexRespectsSectionRowBoundaries() {
        let orderedItemIDs = (0..<9).map(String.init)
        let availableItemIDs = Set(orderedItemIDs)
        let sectionItemCounts = [5, 4]

        for index in [6, 7, 8] {
            #expect(
                PlaybackMediaSelectionStore.targetIndex(
                    from: index,
                    direction: .up,
                    orderedItemIDs: orderedItemIDs,
                    availableItemIDs: availableItemIDs,
                    columnCount: 4,
                    sectionItemCounts: sectionItemCounts
                ) == 4
            )
        }

        #expect(
            PlaybackMediaSelectionStore.targetIndex(
                from: 4,
                direction: .right,
                orderedItemIDs: orderedItemIDs,
                availableItemIDs: availableItemIDs,
                columnCount: 4,
                sectionItemCounts: sectionItemCounts
            ) == nil
        )

        for index in [1, 2, 3] {
            #expect(
                PlaybackMediaSelectionStore.targetIndex(
                    from: index,
                    direction: .down,
                    orderedItemIDs: orderedItemIDs,
                    availableItemIDs: availableItemIDs,
                    columnCount: 4,
                    sectionItemCounts: sectionItemCounts
                ) == 4
            )
        }
    }

    @Test
    func playbackMediaSelectionTargetScrollOffsetYRespectsViewportAndFirstRow() {
        let firstRowFrame = CGRect(x: 0, y: 28, width: 220, height: 156)
        let middleFrame = CGRect(x: 0, y: 180, width: 220, height: 156)
        let bottomFrame = CGRect(x: 0, y: 300, width: 220, height: 156)

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: middleFrame,
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == nil
        )

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: bottomFrame,
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == 164
        )

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: middleFrame,
                isFirstRow: false,
                currentOffsetY: 200,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == 172
        )

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: firstRowFrame,
                isFirstRow: true,
                currentOffsetY: 120,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == 0
        )
    }

    @Test
    func playbackMediaSelectionTargetScrollOffsetYIncludesEdgePaddingAndClampsShortViewports() {
        let padding: CGFloat = 4
        let viewportHeight: CGFloat = 300

        // Flush or sub-padding clearance at top/bottom triggers corrective scroll.
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: 100, width: 220, height: 156),
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: viewportHeight,
                topPadding: padding,
                bottomPadding: padding
            ) == 96
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: 102, width: 220, height: 156),
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: viewportHeight,
                topPadding: padding,
                bottomPadding: padding
            ) == 98
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: 104, width: 220, height: 156),
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: viewportHeight,
                topPadding: padding,
                bottomPadding: padding
            ) == nil
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: 244, width: 220, height: 156),
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: viewportHeight,
                topPadding: padding,
                bottomPadding: padding
            ) == 104
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: 242, width: 220, height: 156),
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: viewportHeight,
                topPadding: padding,
                bottomPadding: padding
            ) == 102
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: 240, width: 220, height: 156),
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: viewportHeight,
                topPadding: padding,
                bottomPadding: padding
            ) == nil
        )

        // First row with sub-padding top clearance resets to 0 to reveal section header.
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: 28, width: 220, height: 156),
                isFirstRow: true,
                currentOffsetY: 26,
                viewportHeight: viewportHeight,
                topPadding: padding,
                bottomPadding: padding
            ) == 0
        )

        // Short viewport clamps padding symmetrically to (viewport - item) / 2 without oscillation.
        let cardFrame = CGRect(x: 0, y: 200, width: 220, height: 156)
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: cardFrame,
                isFirstRow: false,
                currentOffsetY: 0,
                viewportHeight: 160,
                topPadding: padding,
                bottomPadding: padding
            ) == 198
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: cardFrame,
                isFirstRow: false,
                currentOffsetY: 300,
                viewportHeight: 160,
                topPadding: padding,
                bottomPadding: padding
            ) == 198
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: cardFrame,
                isFirstRow: false,
                currentOffsetY: 198,
                viewportHeight: 160,
                topPadding: padding,
                bottomPadding: padding
            ) == nil
        )

        // Viewport shorter than item degrades padding to 0 and never oscillates once filling viewport.
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: cardFrame,
                isFirstRow: false,
                currentOffsetY: 0,
                viewportHeight: 140,
                topPadding: padding,
                bottomPadding: padding
            ) == 216
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: cardFrame,
                isFirstRow: false,
                currentOffsetY: 216,
                viewportHeight: 140,
                topPadding: padding,
                bottomPadding: padding
            ) == nil
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: cardFrame,
                isFirstRow: false,
                currentOffsetY: 300,
                viewportHeight: 140,
                topPadding: padding,
                bottomPadding: padding
            ) == 200
        )
        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: cardFrame,
                isFirstRow: false,
                currentOffsetY: 200,
                viewportHeight: 140,
                topPadding: padding,
                bottomPadding: padding
            ) == nil
        )
    }

    @Test
    func playbackMediaSelectionStoresSectionCountsTracksFirstRowAndResetsCleanly() {
        let selection = PlaybackMediaSelectionStore()
        let orderedIDs = (0..<9).map(String.init)
        selection.updateColumnCount(4)
        selection.replaceItems(
            orderedItemIDs: orderedIDs,
            availableItemIDs: Set(orderedIDs),
            resetsSelection: true,
            sectionItemCounts: [5, 4]
        )

        #expect(selection.selectedItemID == "0")
        #expect(selection.isFirstRowSelection)

        #expect(selection.move(.right))
        #expect(selection.selectedItemID == "1")
        #expect(selection.isFirstRowSelection)

        #expect(selection.move(.down))
        #expect(selection.selectedItemID == "4")
        #expect(!selection.isFirstRowSelection)

        #expect(selection.move(.down))
        #expect(selection.selectedItemID == "5")
        #expect(!selection.isFirstRowSelection)

        selection.selectItem("6", scrollsIntoView: true)
        #expect(selection.selectedItemID == "6")
        #expect(selection.move(.up))
        #expect(selection.selectedItemID == "4")

        selection.reset()
        #expect(selection.selectedItemID == nil)
        #expect(selection.orderedItemIDs.isEmpty)
        #expect(selection.sectionItemCounts == nil)
        #expect(selection.columnCount == 1)

        selection.replaceItems(
            orderedItemIDs: ["a", "b"],
            availableItemIDs: ["a", "b"],
            resetsSelection: true
        )
        #expect(selection.selectedItemID == "a")
    }
}
