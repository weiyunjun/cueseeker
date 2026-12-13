import Combine
import Foundation
import Testing
import CueSeekerCore
@testable import CueSeekerApp

@Suite
struct WorkbenchPageScrollbarTests {
    @MainActor
    @Test
    func libraryAndExcerptOverviewStoresFilterSortPersistAndFreezeUntilReappearance() throws {
        let suiteName = "CueSeekerTests.OverviewSearchAndSort.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        defer {
            defaults.removePersistentDomainAndPlist(forName: suiteName)
        }

        let libraryStore = LibraryStore(
            userDefaults: defaults,
            libraryCoverDirectory: URL(fileURLWithPath: "/tmp/cueseeker-test-covers")
        )
        libraryStore.completeLibraryFolderSummaries = [
            CompleteLibraryFolderSummaryPresentation(
                folderPath: "/Media/ShowB",
                folderTitle: "Show B",
                coverPath: nil,
                coverRevision: nil,
                episodeCount: 4,
                indexedAt: "2026-10-01T00:00:00Z"
            ),
            CompleteLibraryFolderSummaryPresentation(
                folderPath: "/Media/ShowA",
                folderTitle: "Show A",
                coverPath: nil,
                coverRevision: nil,
                episodeCount: 6,
                indexedAt: "2026-10-05T00:00:00Z"
            ),
            CompleteLibraryFolderSummaryPresentation(
                folderPath: "/Media/MovieC",
                folderTitle: "Movie C",
                coverPath: nil,
                coverRevision: nil,
                episodeCount: 1,
                indexedAt: "2026-10-10T00:00:00Z"
            ),
        ]
        let routeState = WorkbenchRouteState(panelMode: .testLibrary)
        libraryStore.routeState = routeState
        libraryStore.refreshCompleteLibrary(force: false)
        #expect(libraryStore.libraryNeedsReloadAfterIndexedMutation)
        withExtendedLifetime(routeState) {}

        libraryStore.overviewSearchDraft = "show"
        libraryStore.sortOrder = .oldestAdded
        #expect(
            libraryStore.displayedCompleteLibraryFolderSummaries.map(\.folderTitle)
                == ["Show B", "Show A"]
        )
        libraryStore.sortOrder = .latestAdded
        #expect(
            libraryStore.displayedCompleteLibraryFolderSummaries.map(\.folderTitle)
                == ["Show A", "Show B"]
        )

        // Pre-populate legacy sort key to verify one-time upgrade reset to latestEdited.
        defaults.set("oldest_created", forKey: "excerpt_overview_sort_order")

        let excerptStore = ExcerptStore(
            cueContentStore: CueContentStore(),
            userDefaults: defaults,
            databaseURL: nil,
            database: nil,
            coverStorage: ExcerptListCoverStorage(
                coverDirectory: URL(fileURLWithPath: "/tmp/cueseeker-test-covers")
            )
        )
        #expect(excerptStore.overviewSortOrder == .latestEdited)
        #expect(defaults.object(forKey: "excerpt_overview_sort_order") == nil)

        excerptStore.installListOverview(
            ExcerptListOverview(
                lists: [
                    ExcerptListSummary(
                        list: ExcerptList(
                            id: 1,
                            name: "Study List",
                            description: "Daily",
                            coverPath: nil,
                            createdAt: "2026-10-01T00:00:00Z",
                            editedAt: "2026-10-05T00:00:00Z"
                        ),
                        cueCount: 2,
                        validCueIDs: [10, 20]
                    ),
                    ExcerptListSummary(
                        list: ExcerptList(
                            id: 2,
                            name: "Study Finals",
                            description: "Exam",
                            coverPath: nil,
                            createdAt: "2026-10-02T00:00:00Z",
                            editedAt: "2026-10-02T00:00:00Z"
                        ),
                        cueCount: 2,
                        validCueIDs: [20, 30]
                    ),
                    ExcerptListSummary(
                        list: ExcerptList(
                            id: 3,
                            name: "Comedy",
                            description: "Study in description only",
                            coverPath: nil,
                            createdAt: "2026-10-03T00:00:00Z",
                            editedAt: "2026-10-03T00:00:00Z"
                        ),
                        cueCount: 1,
                        validCueIDs: [40]
                    ),
                ],
                uniqueCueCount: 4
            )
        )

        excerptStore.markReloadNeededAfterIndexedContentMutation()
        #expect(excerptStore.needsReloadAfterIndexedContentMutation)

        excerptStore.overviewSearchDraft = "study"
        #expect(excerptStore.displayedListSummaries.map(\.id) == [1, 2])
        #expect(excerptStore.displayedUniqueCueCount == 3)
        // Destination menus follow overviewSortOrder and ignore overviewSearchDraft.
        #expect(excerptStore.destinationLists().map(\.id) == [1, 3, 2])
        #expect(excerptStore.destinationLists(excludingListID: 3).map(\.id) == [1, 2])

        excerptStore.overviewSortOrder = .latestCreated
        #expect(excerptStore.displayedListSummaries.map(\.id) == [2, 1])
        #expect(excerptStore.destinationLists().map(\.id) == [3, 2, 1])
        #expect(defaults.string(forKey: "excerpt_overview_sort_order_v2") == "latest_created")

        _ = excerptStore.upsertListSummary(
            ExcerptList(
                id: 4,
                name: "Study Extra",
                description: "",
                coverPath: nil,
                createdAt: "2026-10-04T00:00:00Z"
            )
        )
        #expect(excerptStore.displayedListSummaries.map(\.id) == [4, 2, 1])
        #expect(excerptStore.displayedUniqueCueCount == 3)

        let reloadedExcerptStore = ExcerptStore(
            cueContentStore: CueContentStore(),
            userDefaults: defaults,
            databaseURL: nil,
            database: nil,
            coverStorage: ExcerptListCoverStorage(
                coverDirectory: URL(fileURLWithPath: "/tmp/cueseeker-test-covers")
            )
        )
        #expect(reloadedExcerptStore.overviewSortOrder == .latestCreated)
        #expect(reloadedExcerptStore.overviewSearchDraft.isEmpty)
    }

    @MainActor
    @Test
    func externalChromeMetricsStageAndFlushSynchronouslyWhileExposingMeasuredTopHeight() {
        let scrollbar = WorkbenchPageScrollbar()
        #expect(scrollbar.measuredExternalChromeTopHeight == 0)
        #expect(scrollbar.externalChromeTopHeight == 0)
        #expect(scrollbar.externalChromeMetrics == nil)
        #expect(!scrollbar.hasScrollableHeader)

        let splitMetrics = SubtitleTableExternalChromeMetrics(
            scrollableHeaderHeight: 204,
            pinnedHeaderHeight: 100
        )
        scrollbar.recordMeasuredExternalChromeMetrics(splitMetrics)
        #expect(scrollbar.measuredExternalChromeTopHeight == 304)
        #expect(scrollbar.externalChromeMetrics == nil)

        _ = scrollbar.flushStagedExternalChromeMetrics(rebuildingTableLayout: false)
        #expect(scrollbar.externalChromeMetrics == splitMetrics)
        #expect(scrollbar.externalChromeTopHeight == 304)
        #expect(scrollbar.hasScrollableHeader)

        let backdropMetrics = SubtitleTableExternalChromeMetrics(
            scrollableHeaderHeight: 249,
            pinnedHeaderHeight: 100
        )
        scrollbar.recordMeasuredExternalChromeMetrics(backdropMetrics)
        #expect(scrollbar.measuredExternalChromeTopHeight == 349)
        #expect(scrollbar.externalChromeTopHeight == 304)

        _ = scrollbar.flushStagedExternalChromeMetrics(rebuildingTableLayout: false)
        #expect(scrollbar.externalChromeMetrics == backdropMetrics)
        #expect(scrollbar.externalChromeTopHeight == 349)

        scrollbar.updateExternalChromeMetrics(nil)
        #expect(scrollbar.measuredExternalChromeTopHeight == 0)
        #expect(scrollbar.externalChromeMetrics == nil)
        #expect(!scrollbar.hasScrollableHeader)
    }

    @MainActor
    @Test
    func detailChromeScrollOffsetResolvesLiveValueIsolatesMotionAndFlipsBoundaryOnce() async {
        let scrollbar = WorkbenchPageScrollbar()
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 42) == 42)

        scrollbar.updateExternalChromeMetrics(
            SubtitleTableExternalChromeMetrics(
                scrollableHeaderHeight: 204,
                pinnedHeaderHeight: 100
            )
        )

        var boundaryPublishes = 0
        var motionPublishes = 0
        var cancellables: Set<AnyCancellable> = []
        scrollbar.detailChromeScrollState.objectWillChange
            .sink { boundaryPublishes += 1 }
            .store(in: &cancellables)
        scrollbar.detailChromeScrollState.motion.objectWillChange
            .sink { motionPublishes += 1 }
            .store(in: &cancellables)

        scrollbar.syncDetailChromeScrollOffset(40)
        scrollbar.syncDetailChromeScrollOffset(120)
        scrollbar.syncDetailChromeScrollOffset(203.4)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 203.4)
        #expect(scrollbar.detailChromeScrollState.motion.visualSummaryShiftY == 203.4)
        #expect(!scrollbar.detailChromeScrollState.isSummaryScrolledOff)
        #expect(boundaryPublishes == 0)
        #expect(motionPublishes == 3)

        scrollbar.syncDetailChromeScrollOffset(203.6)
        #expect(scrollbar.detailChromeScrollState.isSummaryScrolledOff)
        #expect(scrollbar.detailChromeScrollState.motion.visualSummaryShiftY == 203.6)
        #expect(boundaryPublishes == 1)
        #expect(motionPublishes == 4)

        scrollbar.syncDetailChromeScrollOffset(204)
        scrollbar.syncDetailChromeScrollOffset(500)
        scrollbar.syncDetailChromeScrollOffset(900)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 204) == 900)
        #expect(scrollbar.detailChromeScrollState.motion.visualSummaryShiftY == 204)
        #expect(scrollbar.detailChromeScrollState.isSummaryScrolledOff)
        #expect(boundaryPublishes == 1)
        #expect(motionPublishes == 5)

        scrollbar.beginDeferringChromeStatePublish()
        scrollbar.syncDetailChromeScrollOffset(-15)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 204) == 0)
        #expect(scrollbar.detailChromeScrollState.motion.visualSummaryShiftY == 204)
        #expect(scrollbar.detailChromeScrollState.isSummaryScrolledOff)
        scrollbar.endDeferringChromeStatePublish()
        #expect(boundaryPublishes == 1)
        #expect(motionPublishes == 5)

        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
        #expect(scrollbar.detailChromeScrollState.motion.visualSummaryShiftY == 0)
        #expect(!scrollbar.detailChromeScrollState.isSummaryScrolledOff)
        #expect(boundaryPublishes == 2)
        #expect(motionPublishes == 6)
    }

    @MainActor
    @Test
    func detailChromeScrollOffsetCompensatesStagedHeaderHeightJumpOnlyWhenScrolled() {
        let splitMetrics = SubtitleTableExternalChromeMetrics(
            scrollableHeaderHeight: 204,
            pinnedHeaderHeight: 100
        )
        let backdropMetrics = SubtitleTableExternalChromeMetrics(
            scrollableHeaderHeight: 249,
            pinnedHeaderHeight: 100
        )
        let tallerToolbarSplitMetrics = SubtitleTableExternalChromeMetrics(
            scrollableHeaderHeight: 204,
            pinnedHeaderHeight: 136
        )

        // Before appliedMetrics exists, staging header metrics does not synthesize a delta.
        let initialScrollbar = WorkbenchPageScrollbar()
        initialScrollbar.syncDetailChromeScrollOffset(80)
        initialScrollbar.recordMeasuredExternalChromeMetrics(splitMetrics)
        #expect(initialScrollbar.resolvedDetailScrollOffset(fallback: 0) == 80)

        let scrollbar = WorkbenchPageScrollbar()
        scrollbar.updateExternalChromeMetrics(splitMetrics)

        // At top (<= 0.5pt), Split -> Backdrop keeps offset anchored at the top without jumping.
        scrollbar.syncDetailChromeScrollOffset(0)
        scrollbar.recordMeasuredExternalChromeMetrics(backdropMetrics)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 99) == 0)

        scrollbar.syncDetailChromeScrollOffset(0.4)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 99) == 0.4)

        // Partially scrolled: Split (204) -> Backdrop (249) compensates +45pt in the same frame.
        scrollbar.syncDetailChromeScrollOffset(120)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 165)

        // Scrolled past summary: Split (204) -> Backdrop (249) keeps toolbar pinned at 0 (>= 249).
        scrollbar.syncDetailChromeScrollOffset(220)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 265)

        // After flush consumes stagedMetrics, no double compensation occurs.
        _ = scrollbar.flushStagedExternalChromeMetrics(rebuildingTableLayout: false)
        scrollbar.syncDetailChromeScrollOffset(265)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 265)

        // Backdrop (249) -> Split (204) compensates -45pt and clamps at 0 for shallow scroll.
        scrollbar.syncDetailChromeScrollOffset(180)
        scrollbar.recordMeasuredExternalChromeMetrics(splitMetrics)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 135)

        scrollbar.syncDetailChromeScrollOffset(20)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 0)

        // Returning to exact appliedMetrics clears stagedMetrics without shift.
        scrollbar.syncDetailChromeScrollOffset(120)
        scrollbar.recordMeasuredExternalChromeMetrics(backdropMetrics)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 120)

        // Changing only pinnedHeaderHeight (toolbar height) leaves scrollOffset unshifted.
        scrollbar.updateExternalChromeMetrics(splitMetrics)
        scrollbar.syncDetailChromeScrollOffset(120)
        scrollbar.recordMeasuredExternalChromeMetrics(tallerToolbarSplitMetrics)
        #expect(scrollbar.resolvedDetailScrollOffset(fallback: 0) == 120)
    }
}
