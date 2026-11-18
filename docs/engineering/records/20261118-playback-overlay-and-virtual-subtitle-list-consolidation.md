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

---

# 2026-11-19 Step 3 Playback Media Card Grid Positioning Bridge and Collage Preview Slimming

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Playback Overlay And Virtual Subtitle List Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Design Rules.md` (Section 5 cover anti-flicker readiness)
  - `docs/human/design/ui/UI Interaction Rules.md` (Section 4 hover/selection and Collage preview hover scale/click jump)
  - `docs/human/design/ui/UI Components - Domain.md` (`C-11.5`)
  - `docs/human/design/ui/UI Layouts - Playback.md` (`L-08.5`, `L-08.6`, `L-09`)
- **Branch / Baseline**: `main` (Step 2 commit `8eda4c3`)

## Scope

Execute only Step 3 (Section 5.3: wiring Collage preview scrollbar onto `TableScrollbarPrimitive`, slimming `PlaybackCollagePerformanceLogger`, removing dead Command Panel card grid anchors, unifying Playback Overlay Video Playlist and Command Panel Recent Videos / Recent Excerpt Lists card frame/first-row/scroll positioning, replacing the dual 10ms polling loops in `PlaybackMediaScrollPositionBridge`, and consolidating the duplicated Overlay/Command Panel page transition readiness trackers), leaving Steps 4 and 5 untouched and adding no standalone public frameworks, `*ForTesting` backdoors, or fake-window/synthetic-event UI tests.

## Summary of Changes

1. **Connected Collage Preview Scrollbar to `TableScrollbarPrimitive` and Slimmed `PlaybackCollagePerformanceLogger`**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCollagePreview.swift`: Removed the 70-line custom `PlaybackCollagePreviewScrollbarView` subclass and configured `TableScrollbarOverlayView` directly with `visibleAxes = [.vertical]`, `isInteractionFrozen = !isInteractionEnabled`, and `bindScrollView({ [weak self] in self?.scrollView }, axes: { [.vertical] })`, preserving strip hover growth beyond image edges, continuous shrink-back across preview updates, and click-to-jump to the group's first cue.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCollagePreviewStore.swift`: Slimmed `PlaybackCollagePerformanceLogger` by removing the duplicate `formatLine`, `formatDetails`, `targetDescription`, and `formattedMilliseconds` wrappers, formatting directly inside `record(...)` only when `appLogger.isEnabled` is true.
   - `apps/macos-native/Tests/CueSeekerAppTests/PlaybackCollagePreviewTests.swift`: Updated log rotation line-length calculation to use `AppLogger.formatLine(...)` instead of the removed `PlaybackCollagePerformanceLogger.formatLine(...)`.

2. **Unified Playback Card Grid Selection, Frame Recording, and Scroll Positioning Across All Three Playback Card Grids**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackMediaSelectionStore.swift`: Added stored `sectionItemCounts`, `isFirstRowSelection`, default adaptive grid metrics on `updateAdaptiveGrid`, `selectItem(_:scrollsIntoView:)`, and `reset()` (reused by `invalidate()`); passed `sectionItemCounts` inside `move(_:)` and preserved `preferredSelectionID` fallback when `selectedItemID` is nil.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/PlaybackStore.swift`, `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+PlaybackCommandPanel.swift`, and `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+PlaybackAccessibility.swift`: Replaced `commandPanelRecentCardColumnCount`, `commandPanelRecentCardScrollSequence`, and their update/reset helpers with a shared `commandPanelRecentCardSelection: PlaybackMediaSelectionStore` synchronized via `synchronizeCommandPanelRecentCardSelection(resetsSelection:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCommandPanel.swift` and `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackLibraryOverlay.swift`: Removed `PlaybackCommandPanelCardGrid` (including dead `scrollAnchor(...)`), `ItemFramesStorage`, `itemFramesRevision`, duplicate `CardHighlightModel`, unused `onSelect`/`onGridLayoutChange` plumbing, and duplicated `isFirstRowSelection` calculations; both `PlaybackLibraryOverlay` (`Playlist`) and `PlaybackCommandPanelRecentCards` (`Recent Videos` / `Recent Excerpt Lists`) now bind `PlaybackMediaScrollPositionBridge(selection:restoresScrollOffset:topPadding:bottomPadding:)` over `PlaybackMediaSelectionStore`.
   - `apps/macos-native/Tests/CueSeekerAppTests/PlaybackMediaSelectionTests.swift`: Added pure-logic unit coverage for `sectionItemCounts` storage, `isFirstRowSelection`, `selectItem`, and `reset()`.

3. **Eliminated Dual `Task.sleep` Polling Loops in `PlaybackMediaScrollPositionBridge.swift`**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackMediaScrollPositionBridge.swift`: Removed `attachmentTask` and `restorationTask` (`Task.sleep(for: .milliseconds(10))` loops). `AttachmentView` now triggers attachment deterministically on `viewDidMoveToSuperview()`, `viewDidMoveToWindow()`, and `layout()`, while `Coordinator` observes `NSClipView` bounds/frame notifications and `documentView` frame notifications to restore saved offsets synchronously on layout without clobbering `scrollOffsetY` before restoration (with a single `DispatchQueue.main.async` clamped fallback if content height remains shorter than the saved offset).

4. **Consolidated Overlay and Command Panel Page Transition Readiness Tracking**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusOverlay.swift` and `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCommandPanel.swift`: Merged the duplicated `PlaybackOverlayModuleTransitionTracker` and `PlaybackCommandPanelTransitionTracker` classes into a single generic `PlaybackPageTransitionTracker<Destination: Equatable>` preserving full-page cover readiness gating before swapping modules or Command Panel secondary pages.

## Verification

- **Static check for removed symbols and polling loops**:
  - Command: `rg -n "PlaybackCollagePreviewScrollbarView|PlaybackCommandPanelCardGrid|scrollAnchor\(|PlaybackOverlayModuleTransitionTracker|PlaybackCommandPanelTransitionTracker|commandPanelRecentCardColumnCount|commandPanelRecentCardScrollSequence|updateCommandPanelRecentCardGridLayout|noteCommandPanelRecentCardSelectionMoved|updatePlaybackCommandPanelRecentCardGridLayout" apps/macos-native/`
  - Result: exited `1` (zero matches).
  - Command: `rg -n "Task\.sleep|attachmentTask|restorationTask" apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackMediaScrollPositionBridge.swift`
  - Result: exited `1` (zero matches).
- **Package, test, and executable builds**:
  - Command: `swift build --package-path apps/macos-native --build-tests && swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`--build-tests` in `0.30s`, `--product CueSeeker` in `0.30s`; prior full build after edits completed in `12.33s` and `28.85s` with zero warnings in modified files).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "PlaybackMediaSelectionTests|PlaybackLibraryOverlayTests|PlaybackCollagePreviewTests|PlaybackPresentationTransitionTests|PlaybackSearchOverlayTests|WorkbenchAccessibility"`
  - Result: XCTest `0` of `0`; Swift Testing passed `43` of `43` tests (`2.197s`).
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "ExcerptPresentationTests|PlaybackLibraryChangeTests|WorkbenchInvalidationTests|PlaybackSubtitleFocusKeyboardActionTests|PlaybackStoreTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `54` of `54` tests (`2.397s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-playback-overlay-and-virtual-subtitle-list-consolidation.md`
  - Result: exited `0`.

## Outcome

Step 3 is complete: Collage preview scrolling reuses `TableScrollbarOverlayView.bindScrollView`, `PlaybackCollagePerformanceLogger` has a single enabled-guarded `record` path, all three Playback card grids (`Playlist`, `Recent Videos`, and `Recent Excerpt Lists`) share `PlaybackMediaSelectionStore` and `PlaybackMediaScrollPositionBridge` without polling loops or dead `PlaybackCommandPanelCardGrid` glue, and `PlaybackPageTransitionTracker` unifies async cover readiness gating across `PlaybackOverlay` and `PlaybackCommandPanel`. All builds and `97` targeted headless pure-logic tests (`43` prompt-filtered + `54` supplementary Playback/Command Panel/Excerpt/Invalidation suites) pass.

---

# 2026-11-19 Step 4 Playback Cue Reel Scroll Driver, Selection Commit, Overlay Session Consolidation, and Dead Entry Removal

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Playback Overlay And Virtual Subtitle List Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Accessibility Rules.md`
  - `docs/human/design/ui/UI Components - Domain.md` (`C-13.4`)
  - `docs/human/design/ui/UI Layouts - Playback.md` (`L-08`, `L-09.3`)
- **Branch / Baseline**: `main` (Step 3 commit `80129ea`)

## Scope

Execute only Step 4 (Section 5.4: unifying the dual `NSViewRepresentable` reel wrappers, dual keyboard request validation paths, dual position animators/motion gating states, dual selection commit channels, and outer deferred-action overlay boilerplate, slimming `PlaybackSubtitleFocusSessionStore`, folding `PlaybackSubtitleFocusDatabaseReader.swift` into `AppCoordinator+PlaybackSubtitleFocus.swift`, and removing verified dead coordinator entries), preserving all keyboard/controller navigation, discrete wheel, precise trackpad scroll + inertial settle, scrollbar drag, focus fade timing, selected-text menu, and Command Panel/dialog occlusion behavior, introducing no standalone shared frameworks or `*ForTesting` backdoors, and adding no fake-window or synthetic-event tests.

## Summary of Changes

1. **Unified Reel Representable Wrapper, Overlay Shell, and Deferred Action Trigger**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackPlaylistReelAdapter.swift`: Updated `CueSliceState` and `update(cues:totalCount:displayTitle:datasetID:generation:)` to accept an explicit `datasetID` (defaulting to `"current"`) so `.current` and `.collage` both carry deterministic `datasetID` and `generation` tokens on `PlaybackVirtualReelSnapshot`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusReel.swift`: Consolidated `PlaybackSubtitleFocusReelRepresentable` and `PlaybackCueResultReelRepresentable` into a single `PlaybackSubtitleFocusReelRepresentable` driven by `Source` (`.cueSlice` vs `.windowStore`) and `Coordinator.resolvedAdapter(for:)`; removed `PlaybackSubtitleFocusReelContainerView.currentCueAdapter`, its `update(cues:...)` overload, and unused `PlaybackVirtualReelContainerView`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusOverlay.swift` and `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCommandPanel.swift`: Replaced `PlaybackSubtitleFocusOverlay` and `PlaybackCueResultOverlay` with a single `PlaybackCueReelOverlay` sharing deferred-action scheduling (`scheduleDeferredActionIfReady`), scrollbar/motion gating, and unified selection commit across `Current`, `Collage`, and `Playlist`; extracted `PlaybackOverlayCueFooter` for `Current` and `Playlist`; switched `PlaybackCommandPanelSearchReel` onto the unified `PlaybackSubtitleFocusReelRepresentable`; removed duplicate `overlayModuleDiagnosticLabel` in favor of `session.diagnosticLabel`.
   - Deleted `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackPlaylistOverlay.swift`.

2. **Converged Dual Position Animators, Motion Gating, Keyboard Validation, and Selection Commit**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusReel.swift`: Merged `keyboardAnimator` and `wheelAnimator` into one `scrollAnimator` (`PlaybackSubtitleFocusReelPositionAnimator`), collapsed duplicate `isKeyboardMotionActive` / `isWheelMotionActive` / `isScrollbarMotionActive` / `activeKeyboardRequest` / `activeWheelTargetOrdinal` states into `AnimatedScrollTarget` + `isMotionActive` + `startAnimatedScroll` + `completeAnimatedScroll` + `updateMotionGatingAndNotify()`, merged `onNativeMotionGateChanged` and `onKeyboardMotionChanged` (and removed `motionCallbackTask`/`motionCallbackGeneration`) into single `onMotionChanged`, unified dual keyboard sequence validation into `validPendingKeyboardNavigationToken(for:)` using `lastHandledKeyboardToken` and `lastHandledKeyboardSequence`, and replaced `onCommitKeyboardNavigation`, `onCommitNativeReelSelection`, and `onCommitVirtualReelSelection` with single `onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusSessionStore.swift` and `apps/macos-native/Sources/CueSeekerApp/Playback/PlaybackStore.swift`: Made `contentDatasetID: String` and `contentGeneration: UInt64` non-optional on `PlaybackSubtitleFocusKeyboardNavigationRequest`; converged `commitKeyboardNavigation`, `commitNativeReelSelection`, and `commitVirtualReelSelection` into unified `commitReelSelection(_:)` / `commitReelSelection(_:module:)`; replaced `[PlaybackOverlayModule: ...]` observation dictionaries and `cueResultWindow(for:)` with direct `playlistWindowSnapshotCancellable` and `observedPlaylistSnapshot` tracking.

3. **Folded Isolated Background Reader and Removed Dead Coordinator Entries**:
   - `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+PlaybackSubtitleFocus.swift`: Moved `PlaybackSubtitleFocusDatabaseReader` in as a `private actor` scoped to `startPlaybackSubtitleFocusInitialLoad` and `startPlaybackSubtitleFocusCompleteLoadIfNeeded`; removed `cancelPlaybackSubtitleFocusActionTask()`, the zero-production-caller 3-parameter `executePlaybackSubtitleFocusAction` overload (and its `openPlaylistItem` closure parameter), and `PlaybackSubtitleFocusCompleteCueBatchLoader` / `completeCueBatchLoader`.
   - `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator.swift`: Removed stored property `playbackSubtitleFocusDatabaseReader` (and its `init` construction), never-assigned `playbackSubtitleFocusActionTask` and `playbackSubtitleFocusActionGeneration`, and zero-caller `makeExcerptFileGroups` (plus its orphaned `excerptSort` helper).
   - Deleted `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusDatabaseReader.swift`.

4. **Adapted Pure-Logic Tests**:
   - `apps/macos-native/Tests/CueSeekerAppTests/PlaybackSubtitleFocusSessionStoreTests.swift`, `apps/macos-native/Tests/CueSeekerAppTests/PlaybackSubtitleFocusKeyboardActionTests.swift`, and `apps/macos-native/Tests/CueSeekerAppTests/PlaybackMultiModuleOverlayIntegrationTests.swift`: Adapted calls to unified `commitReelSelection`, added pure-logic assertions verifying `commitReelSelection` rejects stale generation and mismatched module `datasetID`, updated `playbackPlaylistEnterDispatchesSelectedTargetAndDestroysOverlaySession` to invoke the real 1-parameter `executePlaybackSubtitleFocusAction`, and removed the `completeCueBatchLoader` injection argument.

## Verification

- **Static check for removed symbols**:
  - Command: `rg -n "PlaybackSubtitleFocusDatabaseReader|PlaybackCueResultOverlay|PlaybackCueResultReelRepresentable|playbackSubtitleFocusActionTask|playbackSubtitleFocusActionGeneration|cancelPlaybackSubtitleFocusActionTask|completeCueBatchLoader|PlaybackSubtitleFocusCompleteCueBatchLoader|makeExcerptFileGroups|onCommitKeyboardNavigation|onCommitNativeReelSelection|onCommitVirtualReelSelection|commitKeyboardNavigation|commitNativeReelSelection|commitVirtualReelSelection|keyboardAnimator|wheelAnimator|PlaybackVirtualReelContainerView" apps/macos-native/`
  - Result: matched only the `private actor PlaybackSubtitleFocusDatabaseReader` helper inside `AppCoordinator+PlaybackSubtitleFocus.swift`; zero remaining matches for all removed symbols.
- **Package, test, and executable builds**:
  - Command: `swift build --package-path apps/macos-native --build-tests && swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`--build-tests` in `4.94s`, `--product CueSeeker` in `0.37s`; zero warnings in modified files; prior clean app build completed in `12.01s`).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "PlaybackSubtitleFocus|PlaybackMultiModuleOverlay|PlaybackLibraryChange|playback|PlaybackSearchOverlay|PlaybackPlaylist"`
  - Result: XCTest `0` of `0`; Swift Testing ran `151` tests (`148` passed in `8.498s`; `3` pre-existing unrelated SQLite-seeding failures in `PlaybackPlaylistSourceTests` at lines `290`, `397`, and `459`, already documented in Step 2).
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "PlaybackSubtitleFocus|PlaybackMultiModuleOverlay|PlaybackLibraryChange|PlaybackSearchOverlay|PlaybackPlaylistReelAdapter|PlaybackNormalShortcut|PlaybackStoreTests|PlaybackLibraryOverlayTests|PlaybackCollagePreviewTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `108` of `108` tests (`2.251s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-playback-overlay-and-virtual-subtitle-list-consolidation.md`
  - Result: exited `0`.

## Outcome

Step 4 is complete: `Current`, `Collage`, `Playlist`, and `Command Panel Search Results` share one `PlaybackSubtitleFocusReelRepresentable`, one `PlaybackCueReelOverlay` deferred-action shell (for the three overlay modules), one `scrollAnimator` + `AnimatedScrollTarget` motion driver, one unified keyboard request validation path, and one `PlaybackVirtualReelSelectionCommit` / `commitReelSelection` channel; `PlaybackSubtitleFocusDatabaseReader` is folded as a `private actor` inside `AppCoordinator+PlaybackSubtitleFocus.swift`; `PlaybackPlaylistOverlay.swift` and `PlaybackSubtitleFocusDatabaseReader.swift` are deleted along with verified dead coordinator entries. All builds and `108` targeted headless pure-logic tests pass (and `148` of `151` under the prompt filter excluding the `3` pre-existing `PlaybackPlaylistSourceTests` SQLite-seeding failures).

---

# 2026-11-19 Step 1 Follow-up Slimming: Virtual Subtitle Table Digest, Cache Pruning, and Dead Parameter Removal

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Playback Overlay And Virtual Subtitle List Consolidation.md` (Step 1 follow-up consolidation)
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Components - Controls.md` (`C-06`)
  - `docs/human/design/ui/UI Layouts - Workbench.md` (`L-05.3` ~ `L-05.5`)
- **Branch / Baseline**: `main` (Step 4 commit `bc128cc`)

## Scope

Execute only the Step 1 follow-up cleanup in place without touching Step 5 table header, drawing, external text selection (`SubtitleTableExternalTextSelection.swift`), or menu files, introducing no standalone modules/manager layers or `*ForTesting` backdoors, and adding no fake-window or synthetic-event UI tests.

## Summary of Changes

1. **Replaced Hand-Rolled Byte Digest Mixer with Standard `Hasher` Digest**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchTags/WorkbenchTag.swift`: Added `Hashable` conformance to `WorkbenchTag` and `WorkbenchTagColorID`.
   - `apps/macos-native/Sources/CueSeekerCore/ExcerptDatabaseModels.swift`: Added `Hashable` conformance to `ExcerptUnavailableReason`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableRow.swift`: Added `Hashable` conformance to `SubtitleTableCueState`, deleted `SubtitleTableRowDigestMixer`, and slimmed `SubtitleTableRowMeasurementDigest` to store only `primaryCueIdentity: SubtitleTablePrimaryCueIdentity` and `contentDigest: Int` computed via standard `Hasher` across `id`, `primaryCueID`, `primaryGroupIndex`, `dateAdded`, `displayTitle`, `timeRange`, `primaryCueText`, `cueGroupTexts`, `tags`, and `cueState` (preserving zero retained strings or tags).
   - `apps/macos-native/Tests/CueSeekerAppTests/SubtitleTableRowHeightCacheTests.swift`: Simplified `containsDisallowedRetainedValues` by removing the redundant `.dictionary` traversal branch and separate `containsAnyString` helper.

2. **Removed Unused Legacy Snapshot Pruning Methods from `SubtitleTableRowHeightCache.swift`**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableRowHeightCache.swift`: Removed `prune(to rows: [SubtitleTableRow])` and `prune(rowCount: Int, rowProvider: (Int) -> SubtitleTableRow?)`, leaving `retain(rowIndices:)`, `remove(rowIndex:)`, and `removeAll()` as the active cache eviction paths.
   - `apps/macos-native/Tests/CueSeekerAppTests/SubtitleTableRowHeightCacheTests.swift`: Removed `subtitleTableRowHeightCachePrunesRowsNotInSnapshot` covering the deleted `prune` method.

3. **Removed Unused `tableName` and `isHydration` Parameters from `TableSandboxRowModelStore`**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableRowModelStore.swift`: Removed unused `tableName: String` and `isHydration: Bool` parameters from `refreshReferencedCueContent`, `updateResidentSearchResults`, `updateResidentSearchReferences`, `updateResidentExcerptRelations`, and `removeResidentExcerpts`.
   - Updated production call sites in `apps/macos-native/Sources/CueSeekerApp/Search/SearchStore.swift`, `apps/macos-native/Sources/CueSeekerApp/Search/WorkbenchSearchView.swift`, `apps/macos-native/Sources/CueSeekerApp/Excerpt/ExcerptStore.swift` (also removing orphaned `tableName` parameters on `clearTableRowsForReload` and `invalidateTableRows`), and `apps/macos-native/Sources/CueSeekerApp/Excerpt/ExcerptStore+Execution.swift`.
   - Updated unit test call sites in `apps/macos-native/Tests/CueSeekerAppTests/CueContentStoreTests.swift`, `apps/macos-native/Tests/CueSeekerAppTests/SearchStoreTests.swift`, `apps/macos-native/Tests/CueSeekerAppTests/TableSandboxRowModelStoreTests.swift`, and `apps/macos-native/Tests/CueSeekerAppTests/PlaybackMultiModuleOverlayIntegrationTests.swift`.

## Verification

- **Static check for removed symbols**:
  - Command: `rg -n "SubtitleTableRowDigestMixer|\.prune\(|isHydration|contentDigestA|contentDigestB" apps/macos-native/`
  - Result: exited `1` (zero matches).
- **Package, test, and executable builds**:
  - Command: `swift build --package-path apps/macos-native`
  - Result: exited `0` (`15.63s`).
  - Command: `swift build --package-path apps/macos-native --build-tests && swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`--build-tests` in `30.35s`, `--product CueSeeker` in `0.32s`; zero warnings in modified files).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "SubtitleTableRowHeightCacheTests|TableSandboxRowModelStoreTests|SubtitleTableCueGeometryTests|SubtitleTableClipboardTests|SearchStoreTests|CueContentStoreTests|ExcerptLifecycleAndInvalidItemsTests|ExcerptPresentationTests|PlaybackMultiModuleOverlayIntegrationTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `109` of `109` tests (`2.043s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-playback-overlay-and-virtual-subtitle-list-consolidation.md`
  - Result: exited `0`.

## Outcome

Step 1 follow-up slimming is complete: `SubtitleTableRowMeasurementDigest` uses standard `Hasher` with native `Hashable` conformances instead of `SubtitleTableRowDigestMixer`, obsolete `prune(...)` helpers are removed from `SubtitleTableRowHeightCache`, and unused `tableName` / `isHydration` parameters are removed from `TableSandboxRowModelStore` and its callers. All builds and `109` targeted headless pure-logic tests pass without warnings in modified files.

---

# 2026-11-19 Step 5 Main-Workbench Virtual Subtitle Table Parameter Folding, Native Header Drawing, Dead Focus Removal, and Layout Consolidation

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Playback Overlay And Virtual Subtitle List Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Text Selection Rules.md`
  - `docs/human/design/ui/UI Accessibility Rules.md`
  - `docs/human/design/ui/UI Components - Controls.md` (`C-04`, `C-06`, `C-07`)
- **Branch / Baseline**: `main` (commit `6f3d17c`)

## Scope

Execute Step 5 (Section 5.5: removing the multi-layer host view nesting for static header titles in `SubtitleVirtualTableHeaderView`, removing the unreachable legacy local checkbox keyboard focus system, folding duplicated `SubtitleTableView` / `Coordinator` configuration parameters and deleting single-line header forwarding wrappers, unifying duplicated body/hover/selection text fragment construction and measurement, and reusing `MenuHighlightModel.handleStandardMenuKey` for row action menus and destination submenus), keeping `SubtitleTableExternalTextSelection.swift` untouched, introducing no standalone modules, frameworks, or `*ForTesting` backdoors, and adding no fake-window or synthetic-event tests.

## Summary of Changes

1. **Replaced Multi-Layer Static Column Header Hosting Views with Direct Drawing**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableChromeAndHeaderViews.swift`: Deleted `SubtitleTableHeaderCellView`, `SubtitleTableHeaderTextRepresentable`, `SubtitleTableHeaderTextNSView`, and the five `NSHostingView` subviews (`dateAddedHeaderHost`, `nameHeaderHost`, `timeHeaderHost`, `cuesHeaderHost`, `languageHeaderHost`) along with `updateHeaderHost` and `updateHeaderFrame`.
   - `SubtitleVirtualTableHeaderView` now uses a `SubtitleTextLayout(maximumNumberOfLines: 1)` instance in `draw(_:)` to draw all visible column titles directly in place (including `"#"` centered in `indexRect` when the select-all checkbox is hidden), while preserving `indexHeaderHost` (`SubtitleTablePageChromeHostingView`) for the select-all `WorkbenchCheckboxButton`, hover/select-mode toggling, accessibility focus ring, horizontal scroll offset sync, header text selection background, copy, and pointer shape evaluation.

2. **Removed the Unreachable Legacy Local Checkbox Keyboard Focus System**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableView.swift`, `SubtitleTableChromeAndHeaderViews.swift`, `SubtitleTableCoordinator+Drawing.swift`, and `SubtitleTableCoordinator+SelectionAndInput.swift`: Removed `keyboardFocusEventMonitor`, `installKeyboardFocusEventMonitor`, `handleKeyboardFocusEvent`, `handleKeyDown`, `focusedCheckboxRow`, `moveFocusedCheckbox`, `moveFocusedCheckboxByTab`, `exitFocusedCheckboxByTab`, `updateFocusedCheckbox`, `scrollFocusedCheckboxIntoVisible`, `focusFirstVisibleCheckboxFromKeyboard`, `firstFocusableCheckboxRow`, `clearFocusedCheckbox`, `isLastInteractiveHeaderResponder`, `updateHeaderKeyViewBridge`, `lastInteractiveHeaderHost`, and `documentViewForKeyboardFocusBridge`. Main-window table checkbox, cue text, and action-button focus remains driven exclusively by `WorkbenchAccessibilityCoordinator`.

3. **Folded Repetitive Table Parameter Plumbing, Unified Cell Fragment Layout, and Reused Standard Menu Key Handling**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableView.swift`, `apps/macos-native/Sources/CueSeekerApp/Search/WorkbenchSearchView.swift`, and `apps/macos-native/Sources/CueSeekerApp/Excerpt/WorkbenchExcerptTableView.swift`: Grouped column titles/layout flags, selection state/callbacks, and row action callbacks into nested value structs (`SubtitleTableView.Columns`, `SubtitleTableView.Selection`, `SubtitleTableView.Actions`) and file-local `SubtitleTableView.Configuration`, collapsing repeated parameter lists across `SubtitleTableView`, `makeCoordinator`, `updateNSView`, `Coordinator.init`, and `Coordinator.update`, removing duplicated `containsColumn` / `columnTitle` helpers in callers, and deleting `dateAddedHeaderForRendering()` through `showsLanguageColumnForRendering()` (plus `selectionHeaderStateForRendering()` and `isSelectionModeForRendering()`).
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableTextLayout.swift`, `SubtitleTableCoordinator+Drawing.swift`, and `SubtitleTableCoordinator+SelectionAndInput.swift`: Consolidated header/body/cue/tag fragment construction, layout updates, hit-testing, hover/cursor rect calculation, and multi-click/drag offset resolution via `SubtitleTextLayout` helpers (`update(with:)`, `updateBodyText`, `headerFragment`, `bodyFragment`, `usedRects(for:)`, `clippedUsedRects(for:in:)`, `bounds(for:)`, `containsText(in:at:)`) and coordinator helpers (`resolvedMeasurement(for:rowRect:)`, `cellTextFragments(...)`, `drawTextFragments(...)`, `fragmentsContentHoverRect(...)`, `resolvedUTF16Offset(...)`, `multiClickLocalUTF16Range(...)`), deleting `drawBody`, `drawCues`, `bodyContentHoverRect`, `cuesContentHoverRect`, `bodyTextOrigin`, `cuesTextTrailingInset`, and `textBounds(for:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableCoordinator+Menus.swift`: Updated `handleMenuKey(_:)` to handle submenu expand/collapse on right/left arrow keys and delegate `Tab`, `Shift+Tab`, `Up`, `Down`, `Return`/`Space`, and step-by-step `Esc` dismissal to `MenuHighlightModel.handleStandardMenuKey(keyCode:onActivate:onDismiss:)` across both parent row menu and Excerpt destination submenu.

## Verification

- **Static check for removed symbols and preserved protocol boundary**:
  - Command: `rg -n "SubtitleTableHeaderCellView|SubtitleTableHeaderTextRepresentable|SubtitleTableHeaderTextNSView|dateAddedHeaderHost|nameHeaderHost|timeHeaderHost|cuesHeaderHost|languageHeaderHost|keyboardFocusEventMonitor|installKeyboardFocusEventMonitor|handleKeyboardFocusEvent|handleKeyDown|focusedCheckboxRow|moveFocusedCheckbox|exitFocusedCheckboxByTab|focusFirstVisibleCheckboxFromKeyboard|firstFocusableCheckboxRow|clearFocusedCheckbox|updateFocusedCheckbox|scrollFocusedCheckboxIntoVisible|isLastInteractiveHeaderResponder|updateHeaderKeyViewBridge|lastInteractiveHeaderHost|documentViewForKeyboardFocusBridge|dateAddedHeaderForRendering|displayTitleHeaderForRendering|timeHeaderForRendering|cuesHeaderForRendering|languageHeaderForRendering|showsDateAddedColumnForRendering|showsDisplayTitleColumnForRendering|showsTimeColumnForRendering|showsLanguageColumnForRendering|selectionHeaderStateForRendering|isSelectionModeForRendering|drawBody\(|drawCues\(|bodyContentHoverRect\(|cuesContentHoverRect\(|cuesTextTrailingInset\(|bodyTextOrigin\(|textBounds\(for" apps/macos-native/`
  - Result: exited `1` (zero matches).
  - Command: `git diff -- apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/SubtitleTableExternalTextSelection.swift`
  - Result: exited `0` with empty diff.
- **Package, test, and executable builds**:
  - Command: `swift build --package-path apps/macos-native`
  - Result: exited `0` (`0.30s`; prior build `5.61s` with zero warnings in modified files).
  - Command: `swift build --package-path apps/macos-native --build-tests && swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`--build-tests` in `26.84s`, `--product CueSeeker` in `0.38s`; zero warnings in modified files).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "SubtitleTable|SubtitleTextLayout|tableSandbox|TableSandbox|WorkbenchAccessibility|MenuHighlight|SearchStore|Excerpt"`
  - Result: XCTest `0` of `0`; Swift Testing ran `191` tests (`190` passed in `3.267s`; `1` pre-existing unrelated failure in `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` at `LibraryFolderRemovalTests.swift:683` already documented in Step 1).
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests --filter "SubtitleTable|SubtitleTextLayout|TableSandbox|WorkbenchAccessibility|SearchStoreTests|ExcerptLifecycleAndInvalidItemsTests|ExcerptPresentationTests|ExcerptListEditorTests|SelectionActionOverlayInvalidItemsTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `140` of `140` tests (`2.139s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-playback-overlay-and-virtual-subtitle-list-consolidation.md`
  - Result: exited `0`.

## Outcome

Step 5 is complete: static table header columns (including `"#"`) render directly in `SubtitleVirtualTableHeaderView.draw(_:)` without five-layer host wrappers while preserving the select-all checkbox and header text selection/pointer interactions; the unreachable legacy local checkbox keyboard focus monitor and key handlers are removed; repetitive `SubtitleTableView` and `Coordinator` configuration boilerplate and single-line forwarding wrappers are collapsed into lightweight file-scoped value structs; body drawing, hover/cursor hot-zone measurement, and in-table text selection share unified `SubtitleTextLayout` and cell fragment helpers; and row action menus reuse `MenuHighlightModel.handleStandardMenuKey`. All builds and `140` targeted headless pure-logic tests pass (`190` of `191` under the prompt filter excluding the `1` pre-existing `LibraryFolderRemovalTests` URL trailing-slash failure).
