# 2026-11-19 Excerpt List Precomputed Sort Order Switching

- **Covering Requirement**: `docs/human/requirements/20261119-Performance-Excerpt List Precomputed Sort Order Switching.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/Data.md`
  - `docs/human/design/workbench/Excerpt and Export.md`
  - `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (prior code baseline `56f2759`, requirement commit `a17c317`)

## Outcome Summary

Added background precomputation and caching of all four `ExcerptSortOrder` base relation sequences in `ExcerptResidentSnapshot`, eliminated redundant main-thread sorting, empty-filter traversal, and `CueContent` / `Excerpt` lookups when switching Excerpt sort order, and eliminated full `[Int64: Excerpt]` dictionary re-keying/copying and deep comparisons in `TableSandboxRowModelStore`.

### Implementation Steps

1. **Precomputed Sort Orders in Resident Snapshots (`ExcerptDatabaseModels.swift`, `ExcerptDatabase.swift`, `ExcerptStore.swift`)**:
   - Extended `ExcerptResidentSnapshot` with `latestDateAddedRelations`, `mostCharactersRelations`, and `fewestCharactersRelations`, plus O(1) `relations(for sortOrder:)` lookup.
   - Added `ExcerptResidentSnapshot.precomputedCharacterSortOrders(relations:characterWidths:)` to compute both `fewestCharacters` and `mostCharacters` from a single lightweight integer index sort with `earliestDateAdded` tie-breaking.
   - Populated the four precomputed sequences directly in `ExcerptDatabase.excerptResidentSnapshot(listID:)` during the background read transaction using already-fetched `characterWidths` (`latestDateAddedRelations` as `Array(relations.reversed())`).
   - Updated `ExcerptStore` (`residentLatestDateAddedRelations`, `residentMostCharactersRelations`, `residentFewestCharactersRelations`, `residentRelations(for:)`, shared `applyResidentSnapshotState`, `clearResidentSnapshot`, `applyRename`, and `removeExcerptsFromCurrentProjection(ids:)`) so removals filter all four cached sequences in-place without re-sorting while keeping existing cross-list, reindex, and watch-state invalidation semantics unchanged.

2. **Zero-Resort, Empty-Filter Fast Path (`ExcerptStore+Execution.swift`)**:
   - Updated `resolveListPlayback` and `residentExcerptTableProjection` to select the target pre-sorted base sequence in O(1) via `relations(for:)` / `residentRelations(for:)`.
   - Updated `ExcerptStore.projectRelations` to return `(baseRelations, .zero)` directly when `trimmedSearchText.isEmpty && normalizedFilter.isEmpty && !includeDistribution`, skipping `facetProjection`, `Set<Int64>` allocation, and full-table `CueContent` / `Excerpt` lookups.
   - Preserved single-pass order-preserving filtering on `baseRelations` when search text, facet filtering, or `includeDistribution` is active, without reading `characterWidth` or sorting on the main thread.

3. **Direct `Int64` Dictionary Reuse in Table Snapshot (`SubtitleTableRowModelStore.swift`)**:
   - Changed `TableSandboxRowsSnapshot` from `excerptsByEntryID: [Int: Excerpt]` to `resolvedExcerptsByID: [Int64: Excerpt]`, combining relation-index mapping and unavailable-row detection into one loop.
   - Updated `TableSandboxRowModelStore.updateResidentExcerptRelations`, `refreshReferencedCueContent`, `removeResidentExcerpts`, `row(at:)`, `excerpt(entryID:)`, and `excerptCuePresentation(entryID:)` to reuse `[Int64: Excerpt]` directly and skip deep dictionary comparison whenever `relations` or `cueContentRevision` already changed.

4. **Headless Pure-Logic Unit Tests (`ExcerptPresentationTests.swift`, `TableSandboxRowModelStoreTests.swift`)**:
   - Added `precomputedExcerptSortOrdersStayAccurateOverThousandPlusItemsWithFilteringSearchingAndRemovals()` covering `1,200` Excerpt rows across all four sort orders, same-timestamp `id` tie-breaking, same-`characterWidth` `earliestDateAdded` tie-breaking, exact `latestDateAdded` reversal, combined search and facet filter order preservation, and order-preserving removals across all four cached sequences.
   - Added `tableSandboxRowModelStoreReusesExcerptsAndRemapsUnavailableRowsOnSortOrderSwitch()` verifying `1,200`-row sort-order switching, unavailable row index remapping, no-op reload skipping on identical input, and `removeResidentExcerpts(ids:)` consistency.

## Verification

- `swift build --package-path apps/macos-native`: passed (`0` errors).
- `swift test --package-path apps/macos-native --no-parallel --filter "ExcerptDatabaseTests|ExcerptPresentationTests|ExcerptLifecycleAndInvalidItemsTests|ExcerptListEditorTests|TableSandbox|PlaybackEntryAndExcerptNavigationTests|PlaybackExcerptOverlayTests|CueContentStoreTests|PlaybackMultiModuleOverlayIntegrationTests"`: `105` tests passed in `1.755s`, `0` failures.
- `swift test --package-path apps/macos-native --no-parallel --filter "Excerpt|TableSandbox"`: `119` of `120` matched tests passed (including all Excerpt and TableSandbox tests); `1` unrelated pre-existing failure in `LibraryFolderRemovalTests.swift:683` (`renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch()`, caused by `URL.fromMediaPath` using `isDirectory: false` vs `isDirectory: true` in the test expectation).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-excerpt-list-precomputed-sort-order-switching.md`: run prior to commit.
