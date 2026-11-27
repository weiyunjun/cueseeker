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
        let slots3Col = [
            CGRect(x: 0, y: 0, width: 220, height: 156),
            CGRect(x: 228, y: 0, width: 220, height: 156),
            CGRect(x: 456, y: 0, width: 220, height: 156),
            CGRect(x: 0, y: 164, width: 220, height: 156),
            CGRect(x: 228, y: 164, width: 220, height: 156),
            CGRect(x: 456, y: 164, width: 220, height: 156),
        ]
        selection.syncLayout(columnCount: 3, slots: slots3Col)
        #expect(selection.columnCount == 3)
        #expect(selection.slots.count == 6)
        #expect(selection.slot(for: "2") == slots3Col[2])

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
        let slots2Col = [
            CGRect(x: 0, y: 0, width: 220, height: 156),
            CGRect(x: 228, y: 0, width: 220, height: 156),
            CGRect(x: 0, y: 164, width: 220, height: 156),
            CGRect(x: 228, y: 164, width: 220, height: 156),
            CGRect(x: 0, y: 328, width: 220, height: 156),
            CGRect(x: 228, y: 328, width: 220, height: 156),
        ]
        selection.syncLayout(columnCount: 2, slots: slots2Col)
        #expect(selection.columnCount == 2)
        #expect(selection.slot(for: "3") == slots2Col[3])
        #expect(selection.scrollRequest == requestBeforeResize)

        selection.syncLayout(columnCount: 6, slots: slots2Col)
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
        let firstRowSlot = CGRect(x: 0, y: 20, width: 220, height: 156)
        let middleSlot = CGRect(x: 0, y: 172, width: 220, height: 156)
        let bottomSlot = CGRect(x: 0, y: 292, width: 220, height: 156)

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: middleSlot,
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == nil
        )

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: bottomSlot,
                isFirstRow: false,
                currentOffsetY: 100,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == 164
        )

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: middleSlot,
                isFirstRow: false,
                currentOffsetY: 200,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == 172
        )

        #expect(
            PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: firstRowSlot,
                isFirstRow: true,
                currentOffsetY: 120,
                viewportHeight: 300,
                topPadding: 8,
                bottomPadding: 8
            ) == 0
        )
    }

    @Test
    func playbackMediaSelectionStoresSectionCountsTracksFirstRowAndResetsCleanly() {
        let selection = PlaybackMediaSelectionStore()
        let orderedIDs = (0..<9).map(String.init)
        selection.replaceItems(
            orderedItemIDs: orderedIDs,
            availableItemIDs: Set(orderedIDs),
            resetsSelection: true,
            sectionItemCounts: [5, 4]
        )
        selection.syncLayout(
            columnCount: 4,
            slots: orderedIDs.indices.map {
                CGRect(x: CGFloat($0 % 4) * 228, y: CGFloat($0 / 4) * 164, width: 220, height: 156)
            }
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
        #expect(selection.slots.isEmpty)
        #expect(selection.slot(for: "0") == nil)

        var layoutReadyNotifications = 0
        let observerID = ObjectIdentifier(selection)
        selection.setLayoutReadyObserver(id: observerID) {
            layoutReadyNotifications += 1
        }
        selection.replaceItems(
            orderedItemIDs: ["a", "b"],
            availableItemIDs: ["a", "b"],
            resetsSelection: true
        )
        #expect(selection.selectedItemID == "a")
        #expect(selection.pendingScrollRequest?.itemID == "a")
        selection.syncLayout(
            columnCount: 2,
            slots: [
                CGRect(x: 0, y: 0, width: 220, height: 156),
                CGRect(x: 228, y: 0, width: 220, height: 156),
            ]
        )
        #expect(layoutReadyNotifications == 1)
        #expect(selection.slot(for: "b") == CGRect(x: 228, y: 0, width: 220, height: 156))
    }
}
