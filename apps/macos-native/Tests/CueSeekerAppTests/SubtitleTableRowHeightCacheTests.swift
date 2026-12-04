import CoreGraphics
import Testing
@testable import CueSeekerApp

@Suite
struct SubtitleTableRowHeightCacheTests {
    @Test
    func subtitleTableRowHeightCacheReusesHeightForSameRowAndWidths() {
        var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
        let row = SubtitleTableRow(id: 1, displayTitle: "Episode 01", cues: "line one\nline two")
        var computeCount = 0

        let first = cache.lookup(rowIndex: 0, row: row, layoutKey: testLayoutKey(cuesWidth: 640), showsCueGroup: false, styleRevision: 1) { _ in
            computeCount += 1
            return testRowMeasurement(42)
        }
        let second = cache.lookup(rowIndex: 0, row: row, layoutKey: testLayoutKey(cuesWidth: 640), showsCueGroup: false, styleRevision: 1) { _ in
            computeCount += 1
            return testRowMeasurement(99)
        }

        #expect(first.value.height == 42)
        #expect(!first.isCacheHit)
        #expect(second.value.height == 42)
        #expect(second.isCacheHit)
        #expect(computeCount == 1)
    }

    @Test
    func subtitleTableRowHeightCacheMissesWhenWidthOrContentChanges() {
        var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
        let row = SubtitleTableRow(id: 1, displayTitle: "Episode 01", cues: "line one")
        _ = cache.lookup(rowIndex: 0, row: row, layoutKey: testLayoutKey(cuesWidth: 640), showsCueGroup: false, styleRevision: 1) { _ in testRowMeasurement(42) }

        var computeCount = 0
        var reusedOnWidthChange: SubtitleTableRowMeasurement?
        let differentWidth = cache.lookup(rowIndex: 0, row: row, layoutKey: testLayoutKey(cuesWidth: 641), showsCueGroup: false, styleRevision: 1) { reusable in
            computeCount += 1
            reusedOnWidthChange = reusable
            return testRowMeasurement(50)
        }
        var reusedOnContentChange: SubtitleTableRowMeasurement?
        let changedContent = cache.lookup(
            rowIndex: 0,
            row: SubtitleTableRow(id: 1, displayTitle: "Episode 01", cues: "line one\nline two"),
            layoutKey: testLayoutKey(cuesWidth: 640),
            showsCueGroup: false,
            styleRevision: 1
        ) { reusable in
            computeCount += 1
            reusedOnContentChange = reusable
            return testRowMeasurement(60)
        }

        #expect(!differentWidth.isCacheHit)
        #expect(differentWidth.value.height == 50)
        #expect(reusedOnWidthChange?.height == 42)
        #expect(!changedContent.isCacheHit)
        #expect(changedContent.value.height == 60)
        #expect(reusedOnContentChange == nil)
        #expect(computeCount == 2)
    }

    @Test
    func subtitleTableRowHeightCacheMissesWhenNonCuesColumnWidthChanges() {
        var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
        let row = SubtitleTableRow(id: 1, displayTitle: "A title that can wrap", cues: "same cue")
        _ = cache.lookup(
            rowIndex: 0,
            row: row,
            layoutKey: testLayoutKey(cuesWidth: 640, displayTitleWidth: 240),
            showsCueGroup: false,
            styleRevision: 1
        ) { _ in testRowMeasurement(42) }

        let changedDisplayWidth = cache.lookup(
            rowIndex: 0,
            row: row,
            layoutKey: testLayoutKey(cuesWidth: 640, displayTitleWidth: 180),
            showsCueGroup: false,
            styleRevision: 1
        ) { _ in testRowMeasurement(66) }

        #expect(!changedDisplayWidth.isCacheHit)
        #expect(changedDisplayWidth.value.height == 66)
    }

    @Test
    func subtitleTableRowHeightCacheRetainsOnlyMatchingLayoutKey() {
        var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
        let oldKey = testLayoutKey(cuesWidth: 640)
        let newKey = testLayoutKey(cuesWidth: 520)
        for index in 0..<20 {
            let row = SubtitleTableRow(
                id: index + 1,
                displayTitle: "Episode \(index + 1)",
                cues: "line \(index + 1)"
            )
            _ = cache.lookup(
                rowIndex: index,
                row: row,
                layoutKey: index < 9 ? newKey : oldKey,
                showsCueGroup: false,
                styleRevision: 1
            ) { _ in testRowMeasurement(42) }
        }

        cache.retain(layoutKey: newKey)

        #expect(cache.count == 9)
    }

    @Test
    func subtitleTableRowHeightCacheStoresSparseRowIndexes() {
        var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
        let row = SubtitleTableRow(id: 2_000_001, displayTitle: "Episode 2000001", cues: "line")
        var computeCount = 0

        let first = cache.lookup(rowIndex: 2_000_000, row: row, layoutKey: testLayoutKey(cuesWidth: 640), showsCueGroup: false, styleRevision: 1) { _ in
            computeCount += 1
            return testRowMeasurement(42)
        }
        let second = cache.lookup(rowIndex: 2_000_000, row: row, layoutKey: testLayoutKey(cuesWidth: 640), showsCueGroup: false, styleRevision: 1) { _ in
            computeCount += 1
            return testRowMeasurement(99)
        }

        #expect(cache.count == 1)
        #expect(first.value.height == 42)
        #expect(!first.isCacheHit)
        #expect(second.value.height == 42)
        #expect(second.isCacheHit)
        #expect(computeCount == 1)
    }

    @Test
    func subtitleTableRowHeightCacheInvalidatesEveryCueLayoutKey() {
        let base = SubtitleTableRow(
            id: 7,
            primaryCueID: 70,
            displayTitle: "Episode 07",
            primaryCueText: "duplicate",
            cueGroupTexts: ["duplicate", "duplicate"],
            primaryGroupIndex: 0
        )
        let changedGroup = SubtitleTableRow(
            id: 7,
            primaryCueID: 70,
            displayTitle: "Episode 07",
            primaryCueText: "duplicate",
            cueGroupTexts: ["changed", "duplicate"],
            primaryGroupIndex: 1
        )
        let changedPrimaryIndex = SubtitleTableRow(
            id: 7,
            primaryCueID: 70,
            displayTitle: "Episode 07",
            primaryCueText: "duplicate",
            cueGroupTexts: ["duplicate", "duplicate"],
            primaryGroupIndex: 1
        )
        let changedPrimaryIdentity = SubtitleTableRow(
            id: 7,
            primaryCueID: 71,
            displayTitle: "Episode 07",
            primaryCueText: "duplicate",
            cueGroupTexts: ["duplicate", "duplicate"],
            primaryGroupIndex: 0
        )

        func misses(row: SubtitleTableRow, width: CGFloat = 640, show: Bool = false, revision: Int = 1) -> Bool {
            var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
            _ = cache.lookup(
                rowIndex: 0,
                row: base,
                layoutKey: testLayoutKey(cuesWidth: 640),
                showsCueGroup: false,
                styleRevision: 1
            ) { _ in testRowMeasurement(40) }
            return !cache.lookup(
                rowIndex: 0,
                row: row,
                layoutKey: testLayoutKey(cuesWidth: width),
                showsCueGroup: show,
                styleRevision: revision
            ) { _ in testRowMeasurement(60) }.isCacheHit
        }

        #expect(misses(row: base, width: 641))
        #expect(misses(row: base, show: true))
        #expect(misses(row: base, revision: 2))
        #expect(misses(row: changedGroup))
        #expect(misses(row: changedPrimaryIndex))
        #expect(misses(row: changedPrimaryIdentity))
    }

    @Test
    func subtitleTableRowHeightCacheInvalidatesDisplayTitleThatCanChangeHeight() {
        let base = SubtitleTableRow(
            id: 7,
            displayTitle: "Episode 07",
            cues: "same cue"
        )
        let changedTitle = SubtitleTableRow(
            id: 7,
            displayTitle: "A much longer display title that wraps across more lines",
            cues: "same cue"
        )

        var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
        _ = cache.lookup(
            rowIndex: 0,
            row: base,
            layoutKey: testLayoutKey(cuesWidth: 640),
            showsCueGroup: false,
            styleRevision: 2
        ) { _ in testRowMeasurement(40) }

        #expect(!cache.lookup(
            rowIndex: 0,
            row: changedTitle,
            layoutKey: testLayoutKey(cuesWidth: 640),
            showsCueGroup: false,
            styleRevision: 2
        ) { _ in testRowMeasurement(64) }.isCacheHit)
    }

    @Test
    func subtitleTableRowHeightCacheInvalidatesTagsCueStateAndPrimaryIdentityFallbackWithoutRetainingRowPayloads() {
        let base = SubtitleTableRow(
            id: 7,
            primaryCueID: 70,
            dateAdded: "2026-11-18 10:00:00",
            displayTitle: "Episode 07",
            timeRange: "00:01 - 00:02",
            primaryCueText: "hello",
            cueGroupTexts: ["hello"],
            primaryGroupIndex: 0,
            tags: [WorkbenchTag(key: "ja", label: "Japanese", colorID: .blue)],
            cueState: .normal
        )
        let changedTag = SubtitleTableRow(
            id: 7,
            primaryCueID: 70,
            dateAdded: "2026-11-18 10:00:00",
            displayTitle: "Episode 07",
            timeRange: "00:01 - 00:02",
            primaryCueText: "hello",
            cueGroupTexts: ["hello"],
            primaryGroupIndex: 0,
            tags: [WorkbenchTag(key: "en", label: "English", colorID: .gray)],
            cueState: .normal
        )
        let changedState = SubtitleTableRow(
            id: 7,
            primaryCueID: 70,
            dateAdded: "2026-11-18 10:00:00",
            displayTitle: "Episode 07",
            timeRange: "00:01 - 00:02",
            primaryCueText: "hello",
            cueGroupTexts: ["hello"],
            primaryGroupIndex: 0,
            tags: [WorkbenchTag(key: "ja", label: "Japanese", colorID: .blue)],
            cueState: .unavailable(.videoMissing)
        )
        let fallbackRow = SubtitleTableRow(
            id: 8,
            primaryCueID: nil,
            displayTitle: "Episode 08",
            primaryCueText: "fallback",
            cueGroupTexts: ["fallback"],
            primaryGroupIndex: 0
        )

        var cache = SubtitleTableRowCache<SubtitleTableRowMeasurement>()
        _ = cache.lookup(
            rowIndex: 0,
            row: base,
            layoutKey: testLayoutKey(cuesWidth: 640),
            showsCueGroup: false,
            styleRevision: 4
        ) { _ in testRowMeasurement(48) }
        _ = cache.lookup(
            rowIndex: 1,
            row: fallbackRow,
            layoutKey: testLayoutKey(cuesWidth: 640),
            showsCueGroup: false,
            styleRevision: 4
        ) { _ in testRowMeasurement(72) }

        #expect(cache.cachedValue(rowIndex: 0, primaryCueIdentity: .cue(70))?.height == 48)
        #expect(cache.cachedValue(rowIndex: 0, primaryCueIdentity: .rowFallback(7)) == nil)
        #expect(cache.cachedValue(rowIndex: 1, primaryCueIdentity: .rowFallback(8))?.height == 72)
        #expect(cache.cachedValue(rowIndex: 1, primaryCueIdentity: .cue(8)) == nil)

        #expect(!cache.lookup(
            rowIndex: 0,
            row: changedTag,
            layoutKey: testLayoutKey(cuesWidth: 640),
            showsCueGroup: false,
            styleRevision: 4
        ) { _ in testRowMeasurement(52) }.isCacheHit)
        #expect(!cache.lookup(
            rowIndex: 0,
            row: changedState,
            layoutKey: testLayoutKey(cuesWidth: 640),
            showsCueGroup: false,
            styleRevision: 4
        ) { _ in testRowMeasurement(56) }.isCacheHit)

        #expect(!containsDisallowedRetainedValues(cache))
    }

    @Test
    func subtitleTableRowCacheEvictsLeastRecentlyUsedEntriesAtCapacityAndInvalidatesOnEnabledChange() {
        var cache = SubtitleTableRowCache<Int>(capacity: 3)
        let layoutKey = testLayoutKey(cuesWidth: 640)
        func row(_ id: Int) -> SubtitleTableRow {
            SubtitleTableRow(id: id, displayTitle: "Ep \(id)", cues: "Cue \(id)")
        }

        _ = cache.lookup(rowIndex: 0, row: row(0), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) { _ in 10 }
        _ = cache.lookup(rowIndex: 1, row: row(1), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) { _ in 20 }
        _ = cache.lookup(rowIndex: 2, row: row(2), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) { _ in 30 }
        // Touch row 0 so row 1 becomes least recently used.
        let hit0 = cache.lookup(rowIndex: 0, row: row(0), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) { _ in 99 }
        #expect(hit0.isCacheHit)
        #expect(hit0.value == 10)

        // Inserting row 3 evicts row 1 while retaining rows 0, 2, 3.
        _ = cache.lookup(rowIndex: 3, row: row(3), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) { _ in 40 }
        #expect(cache.count == 3)
        #expect(cache.cachedValue(rowIndex: 0, row: row(0), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) == 10)
        #expect(cache.cachedValue(rowIndex: 1, row: row(1), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) == nil)
        #expect(cache.cachedValue(rowIndex: 2, row: row(2), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) == 30)
        #expect(cache.cachedValue(rowIndex: 3, row: row(3), layoutKey: layoutKey, showsCueGroup: false, styleRevision: 1) == 40)

        // Switching isEnabled invalidates the cached entry for that row.
        let disabledLookup = cache.lookup(
            rowIndex: 0,
            row: row(0),
            layoutKey: layoutKey,
            showsCueGroup: false,
            isEnabled: false,
            styleRevision: 1
        ) { _ in 11 }
        #expect(!disabledLookup.isCacheHit)
        #expect(disabledLookup.value == 11)
    }

    private func containsDisallowedRetainedValues(
        _ root: Any,
        allowsStrings: Bool = false
    ) -> Bool {
        if root is SubtitleTableRow
            || root is WorkbenchTag
            || root is SubtitleTableCueState
            || (!allowsStrings && root is String) {
            return true
        }
        let childAllowsStrings = allowsStrings || root is SubtitleTableRowMeasurementLayoutKey
        return Mirror(reflecting: root).children.contains {
            containsDisallowedRetainedValues($0.value, allowsStrings: childAllowsStrings)
        }
    }

    private func testRowMeasurement(_ height: CGFloat) -> SubtitleTableRowMeasurement {
        SubtitleTableRowMeasurement(height: height, primaryLineCount: 1, extraCueLineCounts: [])
    }

    private func testLayoutKey(
        cuesWidth: CGFloat,
        displayTitleWidth: CGFloat? = nil
    ) -> SubtitleTableRowMeasurementLayoutKey {
        var columnWidths = ["cues": cuesWidth]
        columnWidths["display"] = displayTitleWidth
        return SubtitleTableRowMeasurementLayoutKey(columnWidths: columnWidths)
    }
}
