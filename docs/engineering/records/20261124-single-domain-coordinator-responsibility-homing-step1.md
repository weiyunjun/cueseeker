# Step 1/2: Single-Domain Coordinator Responsibility Homing and Pure Rule Extraction

Date: 2026-11-24
Branch: `main`
Baseline Short Hash: `3561055`
Requirement Commit Short Hash: `6ec24c2`
Covering Requirement: `docs/human/requirements/20261124-Engineering-Single Domain Coordinator Responsibility Homing And Thin Orchestration Consolidation.md`
Plan Reference (read-only): `CueSeeker-Frontend-Plan-6-StateAndCoordinator.md` (Step `6.2`, `Step 1/2`)

## Referenced Engineering & Design Documents

- `docs/engineering/02_git_workflow.md` (Sections 4.1, 5, 10, 11)
- `docs/engineering/04_architecture_rules.md` (Sections 2.1-2.4, 3, 5, 7, 15)
- `docs/engineering/06_testing_rules.md` (Sections 2, 14)
- `docs/human/design/ui/UI Index.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`

## Outcome Summary

Executed `Step 1/2` of Plan-6 `6.2` strictly within scope, moving single-domain UI flows, task assembly, forwarding glue, and UI-independent domain rules out of `AppCoordinator` back into existing domain stores (`TaskQueueStore`, `LibraryDialogCenter`, `LibraryStore`, `IndexingStore`, `ExcerptStore`, `SearchStore`) and `CueSeekerCore`, without introducing `@Observable`, Rust FFI, new frameworks, or Step `2/2` playback refactors.

### 1. Anki Export Homing (`AppCoordinator+AnkiExport.swift` deleted)

- Moved `ankiExportItem(for result:)`, `ankiExportItem(for excerpt:)`, `makeExportItem`, and `resolveDefaultAudioTracks(in:using:cueContentDatabase:)` into `apps/macos-native/Sources/CueSeekerApp/Export/AnkiPackageExporter.swift`.
- Moved Anki export dialog open/close state flow, last export folder resolution (`Downloads` fallback), `NSOpenPanel` folder picker, `NSAlert` overwrite confirmation, export enqueueing, and `configureAnkiExport(...)` runner binding into `apps/macos-native/Sources/CueSeekerApp/Tasks/TaskQueueStore.swift` (marked `ankiExportRunner` `nonisolated` to avoid Swift 6 isolation warnings from default `init` arguments).
- Updated views, workbench accessibility, and `AnkiPackageExporterTests` to call `tasks` and `AnkiPackageExporter` directly, and deleted `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+AnkiExport.swift` via `git rm`.

### 2. Remote Folder Dialog State Machine Homing (`AppCoordinator+RemoteFolderDialogs.swift` deleted)

- Consolidated all 4-protocol remote folder dialog creation, validation input node mapping (`remoteDialogValidationTextInputNodeID`), connection checks, directory browsing state machine, and `configure(...)` wiring onto `LibraryDialogCenter` in `apps/macos-native/Sources/CueSeekerApp/Library/RemoteFolderDialogSessions.swift` and `apps/macos-native/Sources/CueSeekerApp/Library/LibraryStore.swift`.
- Updated `ContentView`, `WorkbenchFileView`, `AppCoordinator+WorkbenchAccessibility`, and dialog test suites (`WebDAVFolderDialogTests`, `SMBFolderDialogTests`, `FTPNFSFolderDialogTests`, `FileRouteNavigationTests`, `WorkbenchNumberFieldTests`) to use `library.dialogs` directly, and deleted `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+RemoteFolderDialogs.swift` via `git rm`.

### 3. Folder & Episode Rename Homing (`AppCoordinator+LibraryRename.swift` deleted)

- Moved rename dialog open/confirm/close flows (`requestFolderRename`, `requestRootFolderRename`, `requestFileGroupRename`, `confirmRename`, `closeRenameDialog`) onto `LibraryDialogCenter` in `apps/macos-native/Sources/CueSeekerApp/Library/LibraryStore.swift`.
- Added `apps/macos-native/Sources/CueSeekerApp/Indexing/IndexingStore+Execution.swift` housing `LibraryTaskFailure` and `IndexingStore.runRename(...)`.
- Moved the 4-snapshot post-rename presentation reload to `LibraryStore.reloadPresentationsAfterRename(under:)` in `apps/macos-native/Sources/CueSeekerApp/Library/LibraryStore+Execution.swift`, keeping only cross-module path synchronization (`applyCompletedRename(_:)`) in `AppCoordinator`.
- Updated views, accessibility, and `LibraryFolderRemovalTests`, and deleted `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+LibraryRename.swift` via `git rm`.

### 4. Indexing Pipeline, Database Maintenance & Pure Rules Extraction

- Extracted pure business logic into `CueSeekerCore`:
  - `SubtitleIndexingResult.formUnion(_:)` in `apps/macos-native/Sources/CueSeekerCore/SubtitleIndexer.swift` (replacing `AppCoordinator.aggregate(_:into:)`).
  - `DatabaseStorageStats` compaction threshold constants (`compactionMinimumReclaimableBytes`, `compactionMinimumFreelistRatio`), `isCompactionRecommended`, and `hasEnoughDiskSpaceForCompaction(availableBytes:)` in `apps/macos-native/Sources/CueSeekerCore/DatabaseMaintenanceModels.swift`.
  - `LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(positionMilliseconds:duration:finishMetadata:)` in `apps/macos-native/Sources/CueSeekerCore/LibraryPlaybackIntentResolver.swift`.
- Moved `appErrorMessage(for:)` and `IndexingStatus.running(...)` / `.completed(...)` builders to `apps/macos-native/Sources/CueSeekerApp/App/AppTypes.swift`.
- Moved `CompletedFolderIndex`, `IndexRunContext`, `performFolderIndex`, `IndexingStore.runIndex`, `discardUnfinishedFolderAdditions` (returning whether rollback ran so `AppCoordinator` triggers `search.reloadEmptySearchFacetDistribution()`), `fileStatusTargetTaskID`, `openCurrentFileStatusTaskDetail`, `openFileStatusTaskDetail`, `prepareForAutomaticDatabaseCompaction`, `refreshDatabaseStorageStats`, `performDatabaseCompaction`, `availableDiskSpaceBytes`, and `isDatabaseCompactionRecommended` into `IndexingStore` (`IndexingStore.swift` and `IndexingStore+Execution.swift`).
- Moved `makeLibraryFolderGroups(from:)` and `cancelDatabaseReadTasksBeforeIndexing()` into `LibraryStore+Execution.swift`; removed dead `startupDatabaseTask` / `cancelStartupDatabaseTask()` and 5 one-to-one static wrappers (`MediaFolderPathMatching` / `FileSizeFormatter`) from `AppCoordinator.swift`.

### 5. Excerpt, Search & Library Single-Domain Cleanup

- Moved `ExcerptSaveReport`, collaborator storage, and `configure(...)` injection into `ExcerptStore` (`ExcerptStore.swift`, `ExcerptStore+Execution.swift`), removing one-to-one forwarding wrappers from `AppCoordinator+Excerpt.swift` and updating UI views, playback callers, and Excerpt tests to use `excerpt` directly.
- Moved `searchNavigationPanelRadius`, `searchNavigationTotalCount`, `resetTableSelectionAndAnchorForFilterOrSortChange`, `loadMoreSearchResultsIfNeeded`, `searchCandidateCueIDsForPruning`, `loadedSearchNavigationSnapshot`, and `searchNavigationSnapshot` to `SearchStore` (`SearchStore.swift`, `SearchStore+Execution.swift`), and updated `AppCoordinator+Search.swift` and `AppCoordinator+PlaybackPlaylist.swift`.
- Moved `openFolder`, `revealFile`, `libraryPlaybackHistory`, `libraryResumePositionMilliseconds`, `libraryNavigationAvailability`, and `libraryAdjacentVideo(to:offset:)` to `LibraryStore+Execution.swift`, updating `AppCoordinator+Library.swift`, `AppCoordinator+Playback.swift`, library/excerpt/search views, and related tests.

## Quantitative Diff Summary (`3561055` vs Step 1/2)

`apps/macos-native/Sources/` diff summary (`git diff --shortstat 3561055..HEAD -- apps/macos-native/Sources/`):
- `38 files changed, 2392 insertions(+), 2696 deletions(-)` (net `-304` lines, including creation of `IndexingStore+Execution.swift`)

`AppCoordinator*.swift` line counts (`11286 -> 9226`, net `-2060` lines):
- `AppCoordinator+AnkiExport.swift`: `271 -> 0` (deleted)
- `AppCoordinator+RemoteFolderDialogs.swift`: `326 -> 0` (deleted)
- `AppCoordinator+LibraryRename.swift`: `179 -> 0` (deleted)
- `AppCoordinator+Indexing.swift`: `1126 -> 481` (`-645`)
- `AppCoordinator+Excerpt.swift`: `711 -> 290` (`-421`)
- `AppCoordinator+Search.swift`: `784 -> 591` (`-193`)
- `AppCoordinator+Library.swift`: `590 -> 530` (`-60`)
- `AppCoordinator+Playback.swift`: `1017 -> 1007` (`-10`)
- `AppCoordinator.swift`: `1261 -> 1306` (`+45`, from domain store `configure(...)` wiring after removing wrappers/constants/dead properties)
- Other `AppCoordinator+*.swift` files with unchanged line counts in `Step 1/2`: `AppCoordinator+ControllerInput.swift` (`278`), `AppCoordinator+PlaybackAudioTrack.swift` (`206`), `AppCoordinator+PlaybackAutoStop.swift` (`358`), `AppCoordinator+PlaybackCommandPanel.swift` (`996`), `AppCoordinator+PlaybackInputRouter.swift` (`776`), `AppCoordinator+PlaybackLibraryChange.swift` (`338`), `AppCoordinator+PlaybackPlaylist.swift` (`448`), `AppCoordinator+PlaybackSubtitle.swift` (`145`), `AppCoordinator+PlaybackSubtitleFocus.swift` (`661`), `AppCoordinator+URLScheme.swift` (`252`), `AppCoordinator+WorkbenchAccessibility.swift` (`563`)

## Verification

All checks below ran after the final code edit:

1. Full package build:
   - `swift build --package-path apps/macos-native` -> exited with code `0` (`Build complete!`).
2. Focused pure-logic & headless regression tests (no GUI window suites, `--no-parallel` to avoid shared `AppLocalization` race in `TaskQueueStoreTests`):
   - `swift test --package-path apps/macos-native --no-parallel --filter "DatabaseMaintenanceTests|LibraryPlaybackIntentResolverTests|SubtitleIndexerTests|AnkiPackageExporterTests|WebDAVFolderDialogTests|SMBFolderDialogTests|FTPNFSFolderDialogTests|FileRouteNavigationTests|WorkbenchNumberFieldTests|WorkbenchOverviewAndRemoteOpenTests|WorkbenchInvalidationTests|AppStartupDatabaseTests|SettingsStorePlaybackTests|SubscriptionBoundaryIsolationTests|TaskQueueStoreTests|aFolderAdditionRemovedAfterPublishingLeavesNoFolderInTheFilter|anAddedFolderJoinsTheListOnceItIsIndexed|aRemovedFolderAdditionLeavesNothingBehind|anUnfinishedFolderAdditionIsTakenBackAtLaunch|indexNowIndexesEachGroupOnceInGroupOrder|indexKeepsPlayingAVideoItTakesOutOfTheLibrary|tasksCompactDatabaseOnlyWhenSubtitleCuesMutate|libraryFolderRemovalPublishesProgressWithoutBlockingMainActor|libraryFolderRemovalExecutorCommitsTargetedDatabaseDeletion|libraryFolderRemovalKeepsUnavailableExcerptAndClearsCanonicalCueContent|aRunningFolderRemovalRefusesOtherLibraryTasks|removingARootAnotherRootHoldsChangesNothingIndexed|removingARootKeepsTheRootsItHolds|failedLibraryFolderRemovalPreservesFolderAndPresentationState|indexedCueMutationFailureRecoveryReloadsPrunedResidentSearch|libraryFolderRemovalNoticeClearsWhenIndexingStarts|unchangedFolderIndexPreservesLoadedSearchState|libraryFolderRemovalPreservesSearchStoreResultsAndCueContent|addingOrRemovingEmptyFolderDoesNotMarkDeferredPageRefreshes|LibraryRouteSnapshotReuseTests|SearchStoreTests|SearchInvalidItemsPruningTests|ExcerptPresentationTests|ExcerptLifecycleAndInvalidItemsTests|ExcerptListEditorTests|PlaybackExcerptOverlayTests|PlaybackEntryAndExcerptNavigationTests|RecentPlaybackSessionRegressionTests|PlaybackLibraryChangeTests|PlaybackSegmentCompletionTests|PlaybackMultiModuleOverlayIntegrationTests|PlaybackLibraryOverlayTests|PlaybackSubtitleFocusSessionStoreTests|PlaybackSubtitleFocusKeyboardActionTests"`
   - Result: exited with code `0`; `355` tests passed after `9.368` seconds (`0` failures).
   - Scope note: Excludes pre-existing `b0a17a1` `URL.fromMediaPath` trailing-slash failures observed prior to `Step 1/2` final changes (`renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` in `LibraryFolderRemovalTests` and 3 cases in `LibraryFolderAdditionTests`), as well as GUI window tests (`DebugE2EControllerTests`).
3. New unit tests added in `Step 1/2`:
   - `CueSeekerCoreTests/SubtitleIndexerTests`: `subtitleIndexingResultFormUnionAggregatesCountsAndDeduplicatesPaths`
   - `CueSeekerCoreTests/DatabaseMaintenanceTests`: `databaseStorageStatsEvaluatesCompactionThresholdAndDiskSpace`
   - `CueSeekerCoreTests/LibraryPlaybackIntentResolverTests`: `libraryPlaybackCompletionThresholdRespectsFinishMetadataAndDuration`
   - `CueSeekerAppTests/AnkiPackageExporterTests`: extended `ankiExportResolvesDefaultAudioTracksInBackground` for default track `0` fallback and `isInLibrary = false` marking when video or cue rows are missing.
