# Consolidate Cross-Domain Database Queries, Path Filters, and Row Mappers

- **Requirement:** `docs/human/requirements/20261118-Engineering-Database Domain Wrapper And Remote Protocol Boilerplate Consolidation.md` (Step 4 only)
- **Base Commit:** `b0a17a1`
- **Scope:** Consolidate repeated folder path-prefix range filtering, batched `IN (?, ...)` placeholders/bindings, nullable field bindings, `SubtitleCueLineRecord` decoding, cue time-range formatting, and `LibraryDatabaseProtocols` forwarding overloads in `CueSeekerCore`, while keeping Section 5.1 database domain boundaries isolated and leaving Step 5 (`Sources/CSMBClient/`) untouched.

## Summary of Changes

1. **Folder Path Prefix and Relative Path Consolidation (`RemoteFolderCommon.swift`)**
   - Added `MediaFolderPathMatching.pathPrefix(forFolderPath:)`, `MediaFolderPathMatching.folderPath(forSubtitlePath:)`, and `MediaFolderPathMatching.relativeMediaPath(for:under:)`.
   - Updated `MediaFolderPathMatching.folderPathPrefixes(forPath:)` to reuse `pathPrefix(forFolderPath:)`.

2. **SQLite Statement Binding and Batching Helpers (`SQLiteDatabase.swift`)**
   - Added `SQLiteDatabase.defaultInClauseBatchSize` (`500`) and `forEachBatch(of:batchSize:body:)` for safe batched `IN (?, ...)` execution.
   - Added internal `SQLiteBindable` conformance for `String`, `Int`, `Int64`, `Double`, and `Data`, plus `SQLiteStatement` helpers:
     - `inPlaceholders(count:)`
     - `pathPrefixRangeCondition(column:count:)`
     - `bind<Value: SQLiteBindable>(_ value: Value?, at:)`
     - `bindValues(_:startingAt:)`
     - `bindPathPrefixRanges(_:startingAt:)`

3. **Shared Subtitle Cue Row Decoding and Time Range Display (`PlaybackSubtitleDatabaseModels.swift`)**
   - Added `SubtitleCueLineRecord.standardColumnsSQL` and `SubtitleCueLineRecord.init(statement:startingAt:)`.
   - Replaced duplicated local `cueTimeRange` wrappers in `SearchDatabase` and `IndexingDatabase` with direct calls to `SubtitleCueTimeRangeDisplay.text(startMilliseconds:endMilliseconds:)`.

4. **Protocol Forwarding Cleanup (`LibraryDatabaseProtocols.swift`)**
   - Collapsed three telescoping `PlaybackVideoMetadataPersistence.updateVideoMetadata` forwarding overloads into one extension method defaulting the optional format fields while omitting `hdrMetadata` so compiler conformance checks remain intact.
   - Extracted shared `parentFolders(forVideoPaths:)` inside the `LibraryCoverPersistence` extension.

5. **Domain Database Adoption Across `CueSeekerCore`**
   - Replaced per-file `bindOptional`, manual `bindNull` branches, `folderPathPrefixes` / `pathPrefixUpperBound` / `folderPathVariants` forwarders, `>= ? AND < ?` loop builders, manual `IN` placeholder/binding loops, and duplicated `SubtitleCueLineRecord` row mappers across:
     - `CueContentDatabase.swift`
     - `CueLineLanguages.swift`
     - `ExcerptDatabase.swift`
     - `IndexedContentDatabase.swift`
     - `IndexingDatabase.swift`
     - `IndexingDatabase+LibraryHierarchy.swift`
     - `IndexingDatabase+Rename.swift`
     - `IndexingDatabase+TombstoneReconciliation.swift`
     - `LibraryCoverDatabase.swift`
     - `LibraryDatabase.swift`
     - `LibraryDatabase+FileDetail.swift`
     - `LibraryDatabase+Presentation.swift`
     - `PlaybackSubtitleDatabase.swift`
     - `SearchDatabase.swift`
     - `TaskRecordDatabase.swift`
   - Preserved all existing SQL shapes, parameter binding orders, `INDEXED BY` clauses, unsplit 5,000-row FTS covering queries, and UTF-8 byte-order sorting in `LibraryCoverDatabase.libraryCoverDisplayCandidates(videoPaths:)`.
   - Net change across the 19 modified `CueSeekerCore` source files: `741 insertions(+), 1524 deletions(-)`.

## Verification

- Language check: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-consolidate-database-domain-queries-and-mappers.md`
- Package build: `swift build --package-path apps/macos-native` -> passed (`Build complete! (16.95s)`)
- Benchmark tool build: `swift build --package-path apps/macos-native --product SearchBench` -> passed (`Build of product 'SearchBench' complete! (0.28s)`)
- Targeted headless test run:
  `swift test --package-path apps/macos-native --no-parallel --filter "Database|SearchDatabase|Excerpt|LibraryRename|FileDetail|LibraryCover|CueContentStore|IndexPathIdentity|NestedLibraryRoot" --skip DebugE2EControllerTests`
  - Result: `335/336` passed, `1` pre-existing failure (`LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch`).
- Standalone `TaskQueueStoreTests` verification:
  `swift test --package-path apps/macos-native --no-parallel --filter TaskQueueStoreTests`
  - Result: `34/34` passed.
- Full headless test suite:
  `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests`
  - XCTest: `24/24` passed (`0` failures).
  - Swift Testing: `1045/1054` passed, `9` failed (`10` issues), matching the `b0a17a1` baseline with zero regressions:
    - `LibraryFolderAdditionTests` (`3` tests, `4` issues)
    - `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` (`1` test, `1` issue)
    - `PlaybackPlaylistSourceTests` (`3` tests, `3` issues)
    - `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench` (`1` test, `1` issue)
    - `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts` (`1` test, `1` issue)
