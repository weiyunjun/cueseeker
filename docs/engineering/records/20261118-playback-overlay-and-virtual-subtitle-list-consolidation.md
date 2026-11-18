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

---

# 2026-11-18 Step 2 Playback Cue Reel Adapter Consolidation and Redundant Cache Removal

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Playback Overlay And Virtual Subtitle List Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Text Selection Rules.md`
  - `docs/human/design/ui/UI Components - Domain.md` (`C-13.1` ~ `C-13.4`)
  - `docs/human/design/ui/UI Layouts - Playback.md` (`L-08`, `L-09.3`)
- **Branch / Baseline**: `main` (Step 1 commit `8c681bd`)

## Scope

Execute only Step 2 (Section 5.2: unifying the Playback cue reel single-cue and cue-result layout, measurement cache, and content adapter paths, and removing the row bitmap offscreen cache and static metadata plan cache), leaving Step 3 (`5.3` media card grid / collage preview) and Step 4 (`5.4` scroll animator, selection commit, and reader consolidation) untouched, preserving all typography/centering/timeline/selection behaviors, introducing no standalone shared frameworks or `*ForTesting` backdoors, and adding no fake-window or synthetic-event tests.

## Summary of Changes

1. **Unified Single-Cue and Cue-Result Adapter, Measurement Cache, and Layout Pipeline**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCueResult.swift`: Added `PlaybackCueResult.init(cue:displayTitle:)` for single-cue Current/Collage items (empty `additionalCueTexts` and metadata without `#N` ordinal); updated `PlaybackCueResultLayout.prepare` to accept `isEnabled` and `updatesColors`, preserve the `PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight` floor before adding optional metadata height, and defer metadata frame computation to draw time; simplified `PlaybackCueResultMeasurementCache` to key on natural content and width (independent of `viewportHeight` and selection state) and clamp `resolvedHeight` / `isOversized` on return.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackPlaylistReelAdapter.swift`: Consolidated `PlaybackCueResultReelAdapter` to back both `windowStore` (`Playlist` / `Command Panel Search Results`) and `cueSlice` (`Current` / `Collage`, via `init(measurementCacheCapacity:)` and `update(cues:totalCount:displayTitle:generation:)`) through the same `PlaybackCueResultMeasurementCache` and `PlaybackCueResultLayout` drawing/hit-testing path, preserving `Int64` `cue.id` as `itemID` for Collage selection lookup.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusReel.swift`: Switched `PlaybackSubtitleFocusReelContainerView.currentCueAdapter` from `PlaybackSubtitleFocusCueReelAdapter` to `PlaybackCueResultReelAdapter`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackVirtualReelContracts.swift`: Deleted the duplicated `PlaybackSubtitleFocusCueMeasurementCache` and `PlaybackSubtitleFocusCueReelAdapter`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackVisualLineStackLayout.swift`: Deleted `PlaybackSubtitleFocusCueTextMeasurer`, `PlaybackSubtitleFocusNativeTextLayout`, and their unused single-text helper methods (`PlaybackVisualLineStackPlan.typographicRects(in:)` and `PlaybackVisualLineStackLayout.prepare(text:color:width:)`), and added `updatesColors` on `prepare(segments:width:updatesColors:)` so hit-testing and line-rect queries do not unnecessarily overwrite `textStorage` color attributes.

2. **Removed Double-Layered Redundant Rendering Caches**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusReelDocumentView.swift`: Removed the 12-field `RowBitmapCacheKey`, `RowBitmapCacheEntry`, `rowBitmapCache`, `sRGBColorSpace`, `viewDidMoveToWindow()`, `CGContext` offscreen row rendering, and `drawCachedRowImage(_:in:)`. Steady-state and focus-fade rows now invoke `drawRowDirectly` uniformly to draw prepared text glyphs and Collage checkboxes directly.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCueResult.swift`: Removed `PlaybackCueMetadataLayout`'s 128-entry static `planCache` (`PlanCacheKey`, `PlanCacheEntry`, `planCacheCapacity`, `planCache`, `planCacheAccessSequence`) so single-line metadata (`#N` + display title + time range) is computed statelessly on demand during drawing.

3. **Updated Headless Pure-Logic Tests**:
   - `apps/macos-native/Tests/CueSeekerAppTests/PlaybackSubtitleFocusLayoutTests.swift`: Replaced `PlaybackSubtitleFocusCueReelAdapter` usage with `PlaybackCueResultReelAdapter`, verified single-cue plain metadata (no `#N` ordinal), `Int64` `itemID`, `minimumNaturalCueHeight` and metadata height behavior, `setShowsCueGroup` / `invalidate` / re-update behavior, `PlaybackCueResultMeasurementCache` viewport clamping, `PlaybackCueResultLayout` selection hit-testing, and stateless `PlaybackCueMetadataLayout.makePlan` layout with and without ordinals.

## Verification

- **Static check for removed symbols**:
  - Command: `rg -n "PlaybackSubtitleFocusCueReelAdapter|PlaybackSubtitleFocusCueMeasurementCache|PlaybackSubtitleFocusCueTextMeasurer|PlaybackSubtitleFocusNativeTextLayout|RowBitmapCacheKey|RowBitmapCacheEntry|rowBitmapCache|PlanCacheKey|PlanCacheEntry|planCache" apps/macos-native/`
  - Result: exited `1` (zero matches).
- **Package, test, and executable builds**:
  - Command: `swift build --package-path apps/macos-native`
  - Result: exited `0` (`0.27s`, zero warnings in modified files).
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`3.93s`, zero warnings in modified files).
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`0.38s`).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "PlaybackSubtitleFocus|PlaybackPlaylist|playbackPlaylist|PlaybackSearchOverlay"`
  - Result: XCTest `0` of `0`; Swift Testing ran `67` tests (`64` passed in `1.478s`; `3` pre-existing unrelated failures in `PlaybackPlaylistSourceTests`: `searchPlaybackPlaylistTracksAndRetainsItsWorkbenchResultRun`, `searchPlaybackPlaylistUsesTheFilteredResults`, and `excerptPlaybackPlaylistReadsWorkbenchScopeOrderDirectly` at lines `290`, `397`, and `459`, where those tests seed in-memory `SearchStore` / `ExcerptStore` IDs without inserting rows into SQLite while `AppCoordinator+PlaybackPlaylist` validates live cue IDs against SQLite).
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "PlaybackSubtitleFocus|PlaybackPlaylistReelAdapter|PlaybackSearchOverlay|PlaybackCollagePreview|PlaybackExcerptOverlay|PlaybackMultiModuleOverlay|PlaybackNormalShortcut"`
  - Result: XCTest `0` of `0`; Swift Testing passed `82` of `82` tests (`1.468s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-playback-overlay-and-virtual-subtitle-list-consolidation.md`
  - Result: exited `0`.

## Outcome

Step 2 is complete: `Current / Collage` and `Playlist / Command Panel Search Results` share one `PlaybackCueResultReelAdapter`, `PlaybackCueResultMeasurementCache`, and `PlaybackCueResultLayout` pipeline over `PlaybackVisualLineStackLayout`, the duplicated `PlaybackSubtitleFocusCueReelAdapter`, `PlaybackSubtitleFocusCueMeasurementCache`, `PlaybackSubtitleFocusCueTextMeasurer`, and `PlaybackSubtitleFocusNativeTextLayout` types are removed, and both the 12-field `RowBitmapCache` and 128-entry static metadata `planCache` are removed. All builds and `82` targeted headless pure-logic tests pass (excluding the `3` pre-existing SQLite-seeding failures in `PlaybackPlaylistSourceTests`).
