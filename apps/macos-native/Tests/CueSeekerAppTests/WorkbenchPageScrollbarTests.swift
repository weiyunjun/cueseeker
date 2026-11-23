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

        let excerptStore = ExcerptStore(
            cueContentStore: CueContentStore(),
            userDefaults: defaults,
            databaseURL: nil,
            database: nil,
            coverStorage: ExcerptListCoverStorage(
                coverDirectory: URL(fileURLWithPath: "/tmp/cueseeker-test-covers")
            )
        )
        #expect(excerptStore.overviewSortOrder == .oldestCreated)

        excerptStore.installListOverview(
            ExcerptListOverview(
                lists: [
                    ExcerptListSummary(
                        list: ExcerptList(
                            id: 1,
                            name: "Study List",
                            description: "Daily",
                            coverPath: nil,
                            createdAt: "2026-10-01T00:00:00Z"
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
                            createdAt: "2026-10-02T00:00:00Z"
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
                            createdAt: "2026-10-03T00:00:00Z"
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

        excerptStore.overviewSortOrder = .latestCreated
        #expect(excerptStore.displayedListSummaries.map(\.id) == [2, 1])
        #expect(defaults.string(forKey: "excerpt_overview_sort_order") == "latest_created")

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
}
