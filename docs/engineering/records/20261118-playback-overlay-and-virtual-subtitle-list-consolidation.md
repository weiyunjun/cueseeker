# 2026-11-18 Step 1 Main-Workbench Virtual Subtitle Table Snapshot and Height Cache Slimming

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Playback Overlay And Virtual Subtitle List Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Components - Controls.md` (`C-06`)
  - `docs/human/design/ui/UI Layouts - Workbench.md` (`L-05.3` ~ `L-05.5`)
- **Branch / Baseline**: `main` (requirement commit `f3b459f`)

## Scope

Execute only Step 1 (Section 5.1: slimming legacy data snapshots and duplicated row-payload height caches in the main-workbench virtual subtitle table) while leaving Steps 2 through 5 untouched, preserving `SubtitleTableExternalTextSelection.swift`, introducing no standalone shared frameworks/manager layers or `*ForTesting` backdoors, and adding no fake-window or synthetic-event tests.

## Summary of Changes

1. **Removed Legacy Snapshot Storage and Dead Wrappers in `SubtitleTableRowModelStore.swift` (and Test Assertions)**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableRowModelStore.swift`: Removed legacy `materializedRows`, `materializedRowCount`, `rows`, zero-write `searchResultsByEntryID`, zero-write `excerptCuePresentationsByEntryID`, zero-caller `hydrateResidentSearchResults`, and single-item forwarding wrapper `removeResidentExcerpt(id:tableName:)` along with their `materializedRows` fallback branches in `TableSandboxRowsSnapshot` and `TableSandboxRowModelStore`.
   - Retained only the two active reference paths: Search (`searchCueIDs` / `searchRankByCueID` / `searchCueContentProvider`) and Excerpt (`excerptRelations` / `excerptsByEntryID` / `cueContentProvider`), preserving unavailable-row display-index skipping (`unavailableRows` / `displayIndex`), content-change markers, and Search/Excerpt refresh semantics.
   - `apps/macos-native/Tests/CueSeekerAppTests/TableSandboxRowModelStoreTests.swift` and `apps/macos-native/Tests/CueSeekerAppTests/SearchStoreTests.swift`: Removed assertions checking the retired `materializedRowCount` property.
   - Checked `apps/macos-native/Sources/SearchBench/main.swift` (references `TableSandboxRowModelStore` only in a comment and builds cleanly against `CueSeekerCore`).

2. **Relocated `TableSandboxSearchHydrationPage` to `Search` and Deleted Shell File**:
   - `apps/macos-native/Sources/CueSeekerApp/Search/SearchStore+Execution.swift`: Moved `TableSandboxSearchHydrationPage` directly into the Search module alongside `SearchStorePageLoad` and `loadSearchRows` / `loadAllCueRows` / `applyAllCueSearchPage`.
   - Deleted `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableVisibleSearchHydrator.swift`.

3. **Removed Full `SubtitleTableRow` Retention from `SubtitleTableRowHeightCache.swift`**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableRow.swift`: Added lightweight scalar `SubtitleTableRowMeasurementDigest` (holding `rowID`, `primaryCueIdentity`, `primaryGroupIndex`, and two independent 64-bit hashes over identity and layout-affecting content fields: `dateAdded`, `displayTitle`, `timeRange`, `primaryCueText`, `cueGroupTexts`, `tags`, and `cueState`) plus `measurementDigest` on `SubtitleTableRow`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableRowHeightCache.swift`: Replaced `CacheEntry`'s retained `SubtitleTableRow` copy with `validationDigest: SubtitleTableRowMeasurementDigest`, updated `lookup`, `cachedMeasurement`, `cachedMeasurement(rowIndex:primaryCueIdentity:)`, and `prune` to validate against `validationDigest` without retaining cue texts, tags, or full row models (preserving alignment with `SubtitleVirtualRowHeightCache.swift`, `SubtitleTableCueGeometry.swift`, and `04_architecture_rules.md` Section 7.1).
   - `apps/macos-native/Tests/CueSeekerAppTests/SubtitleTableRowHeightCacheTests.swift`: Added pure-logic verification covering `tags`, `cueState`, and `cachedMeasurement(rowIndex:primaryCueIdentity:)` (both `.cue` and `.rowFallback`) and verifying via `Mirror` that cache entries retain no `SubtitleTableRow`, `WorkbenchTag`, `SubtitleTableCueState`, or `String` row payloads.

## Verification

- **Static check for removed symbols**:
  - Command: `rg -n "materializedRow|searchResultsByEntryID|excerptCuePresentationsByEntryID|hydrateResidentSearchResults|removeResidentExcerpt\(" apps/macos-native/`
  - Result: exited `1` (zero matches).
- **Package, test, and executable builds**:
  - Command: `swift build --package-path apps/macos-native`
  - Result: exited `0` (`12.62s`, zero warnings in modified files).
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`22.21s`, zero warnings in modified files).
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`0.30s`).
  - Command: `swift build --package-path apps/macos-native --product SearchBench`
  - Result: exited `0` (`0.26s`).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "tableSandbox|SubtitleTable|SearchStore|searchInputNormalizer|Excerpt"`
  - Result: XCTest `0` of `0`; Swift Testing ran `180` tests (`179` passed in `3.139s`, `1` pre-existing unrelated failure in `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` at `LibraryFolderRemovalTests.swift:683` caused by `appendingPathComponent(..., isDirectory: true)` trailing-slash URL comparison against `URL.fromMediaPath`, already documented on baseline commits `146bc75` / `cc7d35a`).
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "SubtitleTableRowHeightCacheTests|TableSandboxRowModelStoreTests|SubtitleTableCueGeometryTests|SubtitleTableClipboardTests|SearchStoreTests|CueContentStoreTests|ExcerptLifecycleAndInvalidItemsTests|ExcerptPresentationTests|ExcerptListEditorTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `112` of `112` tests (`2.229s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-playback-overlay-and-virtual-subtitle-list-consolidation.md`
  - Result: exited `0`.

## Outcome

Step 1 is complete: `TableSandboxRowsSnapshot` and `TableSandboxRowModelStore` retain only the Search (`CueID`) and Excerpt (`ExcerptRelation`) reference paths, `SubtitleTableVisibleSearchHydrator.swift` is deleted after moving `TableSandboxSearchHydrationPage` into `SearchStore+Execution.swift`, and `SubtitleTableRowHeightCache` validates rows via scalar `SubtitleTableRowMeasurementDigest` without retaining `SubtitleTableRow`, cue strings, or tags. All builds, `112` targeted Step 1 unit/integration tests, and `179` of `180` prompt-filtered tests (excluding the 1 pre-existing unrelated `LibraryFolderRemovalTests` URL trailing-slash failure) pass.
