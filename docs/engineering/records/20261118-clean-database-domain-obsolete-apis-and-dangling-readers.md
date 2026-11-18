# 2026-11-18 Step 1 Cleanup of Dangling File Tree Reader and Obsolete Database Domain APIs

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Database Domain Wrapper And Remote Protocol Boilerplate Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-step commit `99edc77`)

## Scope

Execute only Step 1 of the database domain cleanup requirement across `apps/macos-native/Sources/` and `apps/macos-native/Tests/`: remove the obsolete whole-tree File page loading path, remove unused public wrappers and orphan models across database domains, consolidate overlapping in-memory cue write overloads in `IndexingDatabase.swift`, and migrate affected headless unit tests without introducing new modules, test backdoors, or changes to `docs/human/` or Steps 2-5.

## Summary of Changes

1. **Removed Dangling Whole-Tree File Page Loading Path**:
   - `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+Data.swift` and `apps/macos-native/Sources/CueSeekerApp/Library/LibraryStore.swift`: Removed `indexedContentTree()`, `hydrateLibraryFileTreeAsync()`, `fileTreeStatus`, `fileTreeRoots`, and `fileTreeLoadedRevision`.
   - `apps/macos-native/Sources/CueSeekerCore/IndexedContentDatabase.swift` and `apps/macos-native/Sources/CueSeekerCore/IndexedContentDatabaseModels.swift`: Removed `contentTree()`, `IndexedContentRoot`, `loadVideoLocations(forRootID:)`, `loadSubtitles(into:objectLocations:)`, `RootBuilder`, `FolderBuilder`, `ObjectBuilder`, `VideoLocation`, and `ObjectLocation`, replacing `loadRootBuilders()` with `loadRoots()` and simplifying `readMatchedSubtitles(from:)` while keeping `subfolders(under:)` and `objects(in:)`.

2. **Cleaned Unused Public Database APIs, Models, and Overloads Across Domains**:
   - `PlaybackSubtitleDatabase.swift` & `PlaybackSubtitleDatabaseModels.swift`: Removed `entries(forSubtitleFile:)` (both overloads), `subtitleEntryIndex(forSubtitleFile:)`, `entry(from:)`, `PlaybackSubtitleEntry`, `PlaybackSubtitleEntryIndexItem`, and `StoredSubtitleLanguageDetection` (moved test-only `StoredSubtitleLanguageDetection` into `IndexingDatabase+TestInspection.swift`). Kept `PlaybackSubtitleFocusDatabaseReader`, `subtitleFocusInitialSnapshot`, `subtitleFocusCueBatch`, `cueLineRecords(forSubtitleFile:)`, `cueTimings`, `cueTextSelection`, `subtitleFocusDefaultCueText`, `subtitleFocusDefaultCueTiming`, `playbackFinishMetadata`, `validatedASSEventOffsetIndex`, and `assFontReferences`.
   - `LibraryDatabase.swift`, `LibraryDatabase+Presentation.swift`, `LibraryDatabaseModels.swift`, `LibraryDatabase+FileDetail.swift`, and `LibraryCoverDatabase.swift`: Removed `refreshVideoFileMetadata(_:)`, `updateVideoDuration(videoFile:duration:)`, `setDefaultAudioTrackIndex(_:forVideoFile:)`, `setDefaultSubtitleFileID(_:forVideoFile:)`, `completeLibraryPresentation(under:)`, `CompleteLibraryFolderPresentation`, `libraryFolderCover(folderPath:)`, and `LibraryFolderCover`; narrowed `fileDetailVideoInfo(for:)` and `fileDetailSubtitleInfo(for:)` to `private`; preserved `VideoPlaybackOpenMetadata`, `LibraryVideoPresentation`, `replacingPlaybackHistory(_:)`, and `fileDetailPairedItems`.
   - `SearchDatabase.swift`, `ExcerptDatabase.swift`, `DatabaseMaintenanceDatabase.swift`, and `DatabaseMaintenanceModels.swift`: Removed `search(_:... )` array wrapper and `cueOccurrenceCount(for:under:)`, `excerptCount(listID:)`, `configuredCacheSizeKibibytes`, `configuredMmapSizeBytes`, `journalMode()`, `synchronousMode()`, `cacheSize()`, `mmapSize()`, `allocatedBytes`, and `usedBytesEstimate`.
   - `IndexingDatabase.swift` & `IndexingDatabase+LibraryHierarchy.swift`: Removed `addSearchPath(_:type:)`, `replaceCueGroupsForIndexingBatch`, `reconcileIndexedContent(activeFolders:)`, `removeStaleEntries(under:keeping:)`, `removeIndexedData(under:keeping:missingVideoSubtitlePaths:removeSearchPath:unavailableReason:)`, and the unused `rebuildSearchDerivedIndex` branch in `removeIndexedDataInCurrentTransaction`; merged `replaceEntries` (2->1) and `replaceCueGroups` (2->1) in place using `languageAnalysis: SubtitleLanguageAnalysis? = nil` while preserving `rebuildSearchDerivedIndexInCurrentTransaction` and `rebuildSearchOrderRows`.

3. **Migrated Headless Tests**:
   - Removed 5 tests that exclusively exercised deleted APIs (`subtitleEntryIndexAndWindowLoadCurrentSubtitleRows`, `completeLibraryPresentationBuildsFolderCardsAndContinueTargets`, `completeLibraryContinueTargetUsesLatestHistoryThenFallsBackToFirstEpisode`, `reconcileIndexedContentClearsAllDataWhenNoFoldersAreActive`, and `reconcileIndexedContentPrunesDataOutsideActiveFolders`).
   - Updated remaining callers across `CueSeekerCoreTests`, `CueSeekerPlaybackTests`, and `CueSeekerAppTests` (31 test files) to use live APIs (`searchPage`, `searchResultCount`, `cueLineRecords`, `excerpts`, `fileDetailPairedItems`, `completeLibraryFolderDetail`, `subfolders(under:)`/`objects(in:)`, `updateVideoMetadata`, `publishLibraryIndex`, `removeIndexedFolder`, and internal SQLite helpers under `@testable import CueSeekerCore`).

## Verification

- **Targets, Benchmark, and Test Build**:
  - Command: `swift build --package-path apps/macos-native --build-tests && swift build --package-path apps/macos-native --product SearchBench && swift build --package-path apps/macos-native --product CueSeeker`
  - Result: Exited `0` (`--build-tests` in `0.30s`, `SearchBench` in `0.15s`, `CueSeeker` in `0.44s`; initial full test link in `17.51s`).
- **Targeted Step 1 Pure-Logic Test Suites**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "DatabaseBootstrapTests|DatabaseMaintenanceTests|IndexedContentDatabaseTests|IndexingDatabaseTests|LibraryDatabaseTests|LibraryRenameTests|IndexPathIdentityTests|FileDetailDatabaseTests|PlaybackSubtitleDatabaseTests|SubtitleFocusTests|SearchDatabaseTests|ExcerptDatabaseTests|SubtitleLanguageDatabaseTests|SubtitleIndexerTests|CueFacetCountCacheTests|WebDAVSupportTests|SMBSupportTests|FTPNFSSupportTests|ASSEventOffsetIndexTests|LibraryCoverIndexerTests|AppStartupDatabaseTests|ExcerptPresentationTests|PlaybackLibraryChangeTests|SearchInvalidItemsPruningTests|LibraryFolderRemovalTests|AnkiPackageExporterTests|ExcerptLifecycleAndInvalidItemsTests|ExcerptListEditorTests|PlaybackNormalShortcutTests|PlaybackSegmentCompletionTests|PlaybackSubtitleFocusKeyboardActionTests"`
  - Result: `433` Swift Testing tests ran (`431` passed in `12.418s`, `2` failed on unmodified pre-existing assertions already documented on `99edc77`: `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` and `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts`).
- **Full Headless Sweep (Skipping Windowed `DebugE2EControllerTests`)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests`
  - Result: `24` of `24` XCTest cases passed (`CASSRenderingProbeTests` `12/12`, `DebugInteractionLatencyProbeTests` `7/7`, `FileSizeFormatterTests` `5/5`, `0.059s`); `1081` Swift Testing tests ran (`1069` passed in `45.313s`, `12` issues across pre-existing failures: `LibraryFolderAdditionTests` `3` tests / `4` issues, `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` `1` issue, `PlaybackPlaylistSourceTests` `3` tests / `3` issues, `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench` `1` issue, `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts` `1` issue, plus `TaskQueueStoreTests` `2` transient scheduling issues that passed `34` of `34` in `0.472s` when run in isolation).
- **Engineering Documentation Language Check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-clean-database-domain-obsolete-apis-and-dangling-readers.md`.

## Outcome

Step 1 is complete: the obsolete whole-tree File page reader and unused public database domain wrappers/overloads are removed (`48` edited files, `686` insertions, `1585` deletions, `-899` net lines), production and benchmark builds succeed cleanly, and all Step 1 pure-logic test suites show zero regressions.
