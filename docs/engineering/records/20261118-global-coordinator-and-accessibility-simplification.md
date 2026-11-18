# Clean Up Global Coordinator Forwarding Wrappers and Rehome Single-Module Concerns

- **Requirement:** `docs/human/requirements/20261118-Engineering-Global Coordinator And Accessibility Focus Navigation Simplification.md` (Steps 1-4)
- **Referenced Engineering Documents:**
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Base Commit:** `f9827fd` (`main`, Step 1 base; Step 2 builds on `1cd57c1`, Step 3 builds on `7ff278a`, Step 4 builds on `3c8e113`)

## Scope

Execute only Step 1 of the requirement without modifying Steps 2-4 (accessibility state machine consolidation, accessibility trigger rewriting, or playback three-path consolidation) and without creating any new standalone framework/helper files:
1. Remove unused internal handles and pure single-line forwarding wrappers from `AppCoordinator+Library.swift` and `AppCoordinator+Excerpt.swift`, updating view, coordinator extension, and test callers to access `library` / `excerpt` stores directly while keeping only routing, feedback, or cross-store orchestration methods on `AppCoordinator`.
2. Relocate Settings window navigation and modal UI state (`selectedSettingsCategory`, `settingsCategoryHistory`, `settingsCategoryHistoryIndex`, `canGoBackInSettings`, `canGoForwardInSettings`, `resetSettingsCategoryHistory`, `navigateSettingsCategory`, `goBackInSettings`, `goForwardInSettings`, `activeSubtitleColorPopover`, `isShortcutRecording`) from `WorkbenchAccessibilityCoordinator` into `SettingsStore`, preserving existing category-switch cleanup side effects via `onCategorySwitchCleanup`.
3. Consolidate 3 single-module `AppCoordinator` extension files directly into their owning stores and delete the removed files:
   - `AppCoordinator+Data.swift` -> `LibraryStore+Execution.swift`
   - `AppCoordinator+FileDetail.swift` -> `LibraryStore+Execution.swift`
   - `AppCoordinator+SubtitleScreenshotExport.swift` -> `PlaybackCollagePreviewStore.swift`

## Summary of Changes

1. **Direct Domain Store Access (`AppCoordinator+Library.swift`, `AppCoordinator+Excerpt.swift`, `AppCoordinator.swift`, Views, Coordinator Extensions, Tests)**:
   - Removed 23 pure forwarding properties/methods from `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+Library.swift` and 11 pure forwarding properties/methods from `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+Excerpt.swift`.
   - Retained cross-store and routing/playback methods on `AppCoordinator` (including `openExcerptListPlayback`, `resolveExcerptListPlayback`, `openResolvedExcerptListPlayback`, `beginCreatingExcerptList`, `saveExcerptListEditor`, `deleteExcerptList`, `loadExcerptTableRowsIfNeeded`, `reloadExcerptTableRows`, `refreshExcerptOnReappearanceIfNeeded`, `updateExcerptFacetFilter`, `updateExcerptSortOrder`, `updateExcerptSearchQuery`, `residentExcerptTableProjection`, `refreshExcerptPlaybackNavigationSnapshot`, `refreshRecentOnReappearanceIfNeeded`, `openRecentLibraryWatching`, `openLibraryFolderInFile`, `openFolder`, and playback entry/navigation methods).
   - Updated callers across `ContentView.swift`, `WorkbenchWorkspaceView.swift`, `WorkbenchRecentView.swift`, `WorkbenchLibraryView.swift`, `WorkbenchFileView.swift`, `LibraryMediaCards.swift`, `ExcerptListOverviewView.swift`, `ExcerptListCardGrid.swift`, `WorkbenchExcerptTableView.swift`, coordinator extensions (`+AnkiExport`, `+Indexing`, `+LibraryRename`, `+Playback`, `+PlaybackAudioTrack`, `+PlaybackCommandPanel`, `+PlaybackLibraryChange`, `+PlaybackPlaylist`, `+PlaybackSubtitle`, `+PlaybackSubtitleFocus`, `+WorkbenchAccessibility`), and 19 affected test files under `apps/macos-native/Tests/CueSeekerAppTests/`.

2. **Settings Window State Relocation (`SettingsStore.swift`, `WorkbenchAccessibility.swift`, Settings Views, `AppDelegate.swift`)**:
   - Moved `selectedSettingsCategory`, `settingsCategoryHistory`, `settingsCategoryHistoryIndex`, `activeSubtitleColorPopover`, `isShortcutRecording`, `canGoBackInSettings`, `canGoForwardInSettings`, `resetSettingsCategoryHistory()`, `navigateSettingsCategory(to:)`, `goBackInSettings()`, and `goForwardInSettings()` from `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchAccessibility.swift` into `apps/macos-native/Sources/CueSeekerApp/Settings/SettingsStore.swift`, wired via `SettingsStore.onCategorySwitchCleanup` in `AppCoordinator.swift` so category switches continue to clear static text selection, dismiss tooltips/hover/focus, and unfocus settings text inputs.
   - Updated `SettingsView.swift`, `SettingsSubtitleCategory.swift`, `SettingsShortcutsCategory.swift`, `SettingsLanguageCategory.swift`, `AppDelegate.swift`, and `AppCoordinator+WorkbenchAccessibility.swift` (`clearSettingsAccessibility` helper + color popover focus sync) to read/mutate `SettingsStore` directly.

3. **Single-Module Coordinator File Consolidation (`LibraryStore+Execution.swift`, `PlaybackCollagePreviewStore.swift`)**:
   - Replaced `LibraryStore.hasHeldWorkbenchRouteProvider` with `heldWorkbenchRouteProvider: () -> WorkbenchRoute?` and added `onWillPresentFileDetailDialog` / `onDidUpdateFileDetailDialog` hooks in `LibraryStore.swift`.
   - Moved File route directory/object hydration (`loadFileSubfolders`, `loadFileObjects`, `hydrateFileSubfoldersAsync`, `hydrateFileObjectsAsync`, `invalidateFileTreeCache`, `refreshFileOnReappearanceIfNeeded`) and File detail dialog assembly/dismissal (`requestRootFolderDetail`, `requestSubfolderDetail`, `requestVideoDetail`, `requestSubtitleDetail`, `presentFileDetailDialog`, `closeFileDetailDialog`) into `apps/macos-native/Sources/CueSeekerApp/Library/LibraryStore+Execution.swift`, unifying the duplicate root-folder vs. subfolder detail construction into shared helper `requestFolderDetail` and deleting `AppCoordinator+Data.swift` and `AppCoordinator+FileDetail.swift`.
   - Moved `SubtitleCollageSavePanel` directly into `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCollagePreviewStore.swift` and deleted `AppCoordinator+SubtitleScreenshotExport.swift`.

## Verification

- **Full App and Test Target Compilation**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: Exited `0` in `13.41s`; both `CueSeekerApp` and `CueSeekerNativePackageTests` compiled and linked cleanly.
- **Required Headless Step 1 Suites**:
  - Command: `swift test --package-path apps/macos-native --filter "FileRouteNavigationTests|FileDetailDialogTests|LibraryRouteSnapshotReuseTests|LibraryCoverEditingWorkflowTests|ExcerptListEditorTests|ExcerptLifecycleAndInvalidItemsTests|WorkbenchInvalidationTests|SettingsStorePlaybackTests|PlaybackCollagePreviewTests"`
  - Result: `71` of `71` Swift Testing tests passed in `0.906s`.
- **Additional Edited Headless & Settings/Playback Suites**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "Settings|WorkbenchAccessibility|ExcerptPresentationTests|AppStartupDatabaseTests|PlaybackExcerptOverlayTests|PlaybackEntryAndExcerptNavigationTests|PlaybackNormalShortcutTests|PlaybackSegmentCompletionTests|URLSchemeCuePlaybackTests|URLSchemeSearchRoutingTests|PlaybackSubtitleFocusKeyboardActionTests|RecentPlaybackSessionRegressionTests"`
  - Result: `134` of `134` Swift Testing tests passed in `3.954s`.
- **PlaybackLibraryChangeTests Suite**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "PlaybackLibraryChangeTests"`
  - Result: `14` of `14` Swift Testing tests passed in `0.599s`.
- **Engineering Documentation Language Verification**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-global-coordinator-and-accessibility-simplification.md`.

## Outcome

Step 1 is complete across 55 modified/deleted tracked code and test files (`3` single-module `AppCoordinator+*` extensions deleted, `1165 insertions(+), 1548 deletions(-)`) plus this engineering record, with zero changes under `docs/human/` and all verified test runs passing cleanly.


---

## Step 2: Unified Accessibility Focus Base and Input Dispatch Consolidation

### Scope

Execute only Step 2 of `docs/human/requirements/20261118-Engineering-Global Coordinator And Accessibility Focus Navigation Simplification.md` without altering Step 3 target-activation business logic or Step 4 playback three-path consolidation, and without adding standalone frameworks, view-scanning engines, or production test hooks:
1. Consolidate the 5 parallel focus states, 5 identical card-menu callback registries, and 2 isomorphic text-input focus registries in `WorkbenchAccessibility.swift` into window-domain focus state (`mainFocus` and `settingsFocus`), 1 scoped card-action registry with `ownerToken` verification, and 1 domain-scoped text-input registry.
2. Merge the 5 cyclic `(index +- 1 + count) % count` focus-stepping blocks and 8 duplicated keyboard/controller accessibility boilerplate blocks across `AppCoordinator+WorkbenchAccessibility.swift`, `AppCoordinator+PlaybackInputRouter.swift`, and `AppCoordinator+ControllerInput.swift`, and replace the unconditional 5-way reconcile fan-out in `AppCoordinator.swift` (`setupInterfaceLayerObservers`) with an active-layer fast-path check.
3. Add minimal headless pure-state unit tests in `WorkbenchAccessibilityStateTests.swift` and update `FileRouteNavigationTests.swift` for the unified scoped card-action API.

### Summary of Changes

1. **Unified Focus Base & Registries (`WorkbenchAccessibility.swift`, `WorkbenchDialogLayer.swift`, `InterfaceLayerRegistry.swift`, View Callers)**:
   - Replaced the 5 parallel focus properties (`focusedTarget`, `activeDialogID`/`focusedDialogTarget`, `focusedSettingsTarget`, `focusedSettingsDialogTarget`, `activePlaybackSurface`/`focusedPlaybackTarget`) in `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchAccessibility.swift` with 2 independent window-domain focus states: `mainFocus: MainWindowAccessibilityFocus?` (`.workbench`, `.dialog`, `.playback`) and `settingsFocus: SettingsWindowAccessibilityFocus?` (`.page`, `.dialog`), preserving unfocused-window focus rings across window switches while guaranteeing single-layer ownership per window.
   - Merged the 5 card-menu callback dictionaries (`mediaCard`, `fileCard`, `taskCard`, `playbackOverlayCard`, `commandPanelCard`) into 1 `cardMenuOpeners` dictionary keyed by `AccessibilityActionScope` + `id` with `ownerToken` protection (`registerCardAction`, `unregisterCardAction`, `activateCardAction`), updating callers in `ExcerptListCardGrid.swift`, `LibraryMediaCards.swift`, `WorkbenchFileView.swift`, `TaskPanel.swift`, `AppCoordinator+WorkbenchAccessibility.swift`, and `FileRouteNavigationTests.swift`.
   - Merged `dialogTextInputs` and `settingsTextInputs` into 1 generic `textInputs` / `activeTextInputs` registry keyed by `AccessibilityTextInputKey` (`.dialog(...)` / `.settings(...)`), updating callers in `WorkbenchFormControls.swift`, `AnkiExportDialog.swift`, and `SettingsSubtitleCategory.swift`.
   - Kept Search field focus/unfocus, Workbench card-grid `Select` linkage, and Playback `Player UI` visibility persistence (`onMainFocusChanged` -> `playback.chromeVisibility.setAccessibilityFocused`) intact, and moved dialog/layer static-text-selection clearing to `WorkbenchDialogLayer.swift` (`onChange(of: allDialogIDs)`) and `InterfaceLayerRegistry.swift` (`setOpen`) so closing/opening layers still clears static text selections when accessibility focus is inactive.

2. **Unified Cyclic Stepping, Input Dispatch, and Active-Layer Reconciliation (`AppCoordinator+WorkbenchAccessibility.swift`, `AppCoordinator+PlaybackInputRouter.swift`, `AppCoordinator+ControllerInput.swift`, `AppCoordinator.swift`, `AppDelegate.swift`)**:
   - Added `WorkbenchAccessibilityCoordinator.nextCyclicTarget(in:current:forward:)`, `reconcileMainFocus`, `reconcileSettingsFocus`, `handleAccessibilityKeyDown`, and `handleAccessibilityControllerButton`.
   - Replaced all 5 duplicated cyclic focus-stepping loops and all 8 duplicated IME `hasMarkedText` / `Tab` / `Shift+Tab` / `R1` / `L1` / 1st-vs-2nd `Esc` / `O` / `Space` / `Return` / `X` dispatch blocks across Workbench, Main Dialogs, Settings, Settings Confirmation, Player Stage, Playback Overlay, Collage Editor, and Command Panel.
   - Replaced the unconditional 5-reconcile call block in `AppCoordinator.setupInterfaceLayerObservers` with `reconcileActiveAccessibilityFocusIfNeeded()`, returning early when neither window has active accessibility focus or pending text-input/popover cleanup state.

3. **Headless Pure-State Verification (`WorkbenchAccessibilityStateTests.swift`, `FileRouteNavigationTests.swift`)**:
   - Added `apps/macos-native/Tests/CueSeekerAppTests/WorkbenchAccessibilityStateTests.swift` (98 lines) covering `Tab`/`Shift+Tab` first/last entry, wrap-around, and cross-window preservation, auto-exit on focused target removal, 1st-`Esc` clear ring vs. 2nd-`Esc` close (with IME `hasMarkedText` and repeat handling), and `ownerToken` scoping across card-action scopes.
   - Updated `FileRouteNavigationTests.swift` `ownerToken` assertions to use `registerCardAction` / `unregisterCardAction` / `activateCardAction`.

### Verification

- **Full App and Test Target Compilation**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: Exited `0` in `3.79s`; both `CueSeekerApp` and `CueSeekerNativePackageTests` compiled and linked cleanly.
- **Required Headless Step 2 Suites**:
  - Command: `swift test --package-path apps/macos-native --filter "WorkbenchAccessibilityStateTests|FileRouteNavigationTests|ExcerptListEditorTests|ControllerInputTests|PlaybackNormalShortcutTests|PlaybackSubtitleFocusKeyboardActionTests"`
  - Result: `54` of `54` Swift Testing tests passed in `1.651s` with zero window popups.
- **Engineering Documentation Language Verification**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-global-coordinator-and-accessibility-simplification.md`.

### Outcome

Step 2 is complete across `20` modified tracked files plus `1` new headless test file (`WorkbenchAccessibilityStateTests.swift`) and this engineering record, with zero edits under `docs/human/` and all verified builds and tests passing cleanly.


---

## Step 3: Accessibility Action Reuse, Validation Unification, and Responsibility Split

### Scope

Execute only Step 3 of `docs/human/requirements/20261118-Engineering-Global Coordinator And Accessibility Focus Navigation Simplification.md` while keeping data-order target-list generation (without introducing any view-coordinate scanning framework), preserving existing UI accessibility behavior and zero regressions across disabled/selected states, virtualized scroll-reveal, and on-demand action controls, and without touching Step 4 playback three-path consolidation:
1. Remove duplicated Filter dialog counting/section logic from accessibility and reuse `CueFacetFilterPanel.swift` calculations directly.
2. Flatten remaining `.webdav` / `.smb` / `.ftp` / `.nfs` protocol switches in `isDialogAccessibilityTargetEnabled` onto `library.remoteFolderDialog.activeSession`.
3. Consolidate Excerpt List Editor, Rename, and Anki Export primary-button validation and invalid-field focusing between dialog views and dialog accessibility, and merge duplicated main Confirmation vs. Settings Confirmation accessibility handling.
4. Reuse existing page/view/store entry points across Library detail cover summary `Resume / Play`, File status detail opening, inline search clearing, Settings subtitle color presets / default reset, and Command Panel filter opening, and replace hardcoded footer string IDs with a type-safe enum.
5. Split accessibility coordinator extensions cleanly by UI domain and keep `ExcerptListEditorTests.swift` / `PlaybackSubtitleFocusLayoutTests.swift` aligned and verified.

### Summary of Changes

1. **Filter Dialog Deduplication (`CueFacetFilterPanel.swift`, `AppCoordinator+DialogAccessibility.swift`)**:
   - Removed `filterDialogCountsAndOptions(for:)` and `filterDialogSections(for:)` from accessibility code.
   - Extracted `ExcerptFacetFilterDialog.resolveState(for:excerptStore:appState:)`, `CueFacetFilterDialog.isResetEnabled(filter:availableFolders:)`, `CueFacetFilterDialog.isShowEnabled(source:isQueryEmpty:counts:)`, and `AppCoordinator.filterDialogPresentationState(for:)` in `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/CueFacetFilterPanel.swift` so Filter dialog views and `.filter` / `.filterReset` / `.filterShow` / `.filterChip` accessibility paths share one implementation.

2. **Remote Folder Dialog Flattening (`AppCoordinator+DialogAccessibility.swift`, `WorkbenchAccessibility.swift`)**:
   - Collapsed all 4 remaining `.webdav / .smb / .ftp / .nfs` switches inside `isDialogAccessibilityTargetEnabled` onto direct queries against `library.remoteFolderDialog.activeSession`.
   - Removed unused legacy closures `onToggleSelectionMoveToMenu` and `onRemoteDialogConnect` from `WorkbenchAccessibilityCoordinator`.

3. **Dialog Validation & Confirmation Unification (`AppCoordinator+Excerpt.swift`, `ExcerptListEditor.swift`, `AppCoordinator+LibraryRename.swift`, `LibraryRenameDialog.swift`, `AppCoordinator+AnkiExport.swift`, `AnkiExportDialog.swift`, `AppCoordinator+DialogAccessibility.swift`, `AppCoordinator+SettingsAccessibility.swift`)**:
   - Moved validation + error-input focusing into `AppCoordinator.saveExcerptListEditor(_:)`, `AppCoordinator.confirmRename(_:)`, and `AppCoordinator.confirmAnkiExport(_:)`, removing duplicate validation/focus logic from `ExcerptListEditorDialog`, `LibraryRenameDialog`, `AnkiExportDialog`, and dialog accessibility activation.
   - Merged main Confirmation (`confirmation.session`) and Settings Confirmation (`settings.confirmation.session`) target generation, dismissal, and button activation into shared `confirmationAccessibilityTargets(for:)`, `closeConfirmationAccessibilityDialog(in:isSettings:)`, and `activateConfirmationAccessibilityTarget(_:in:isSettings:)` helpers.

4. **Workbench, Settings, & Playback Action Reuse (`AppCoordinator+Library.swift`, `WorkbenchLibraryView.swift`, `AppCoordinator+Indexing.swift`, `WorkbenchFileView.swift`, `WorkbenchNativeTextFields.swift`, `WorkbenchFormControls.swift`, `WorkbenchControls.swift`, `SettingsStore.swift`, `SettingsSubtitleCategory.swift`, `AppCoordinator+Search.swift`, `PlaybackCueFooter.swift`, `PlaybackLibraryOverlay.swift`, `PlaybackCommandPanel.swift`, `PlaybackSubtitleFocusLayoutTests.swift`)**:
   - Moved Library detail cover summary helpers (`recentLibraryWatchingItem(forFolderPath:)`, `isLibraryFolderSummaryPlaybackEnabled(forFolderPath:)`, `openLibraryFolderSummaryPlayback(forFolderPath:)`) to `AppCoordinator+Library.swift` for shared use by `WorkbenchLibraryView.swift` and `.coverSummaryPrimaryButton`.
   - Added `currentFileStatusInfo`, `canOpenFileStatusTaskDetail`, and `openCurrentFileStatusTaskDetail()` on `AppCoordinator+Indexing.swift` for shared use by `WorkbenchFileView.swift` and File accessibility.
   - Added `onClearBinding` wiring on `WorkbenchNativeSingleLineTextField` (`WorkbenchSingleLineTextInput.Coordinator.clearBoundText()`) so `clearTextAndFocus()` updates the SwiftUI search binding directly, allowing both `WorkbenchControls.swift`'s inline clear button and `.toolbarSearchClearButton` / `.commandPanelSearchClearButton` to share one path without the 4-route clear `switch`.
   - Moved subtitle preset color application (`applySubtitlePresetColor`) and default style reset (`restoreDefaultSubtitleStyle`) onto `SettingsStore` alongside `ColorFieldID.styleKeyPath` on `SettingsSubtitleCategory`.
   - Extracted `AppCoordinator.openSearchFacetFilterDialog()` and introduced type-safe `PlaybackCueFooterActionID` (with shared `cueActionIDs`, `collageActionIDs`, and `subtitleFocusAction` mapping) across `PlaybackCueFooter.swift`, `PlaybackLibraryOverlay.swift`, `PlaybackCommandPanel.swift`, `WorkbenchAccessibility.swift`, `AppCoordinator+PlaybackAccessibility.swift`, and `PlaybackSubtitleFocusLayoutTests.swift`.

5. **Domain Responsibility Split & Line-Count Comparison**:
   - Split the 3,125-line `AppCoordinator+WorkbenchAccessibility.swift` into four domain-focused files:
     - `AppCoordinator+WorkbenchAccessibility.swift`: `971` lines
     - `AppCoordinator+DialogAccessibility.swift`: `801` lines
     - `AppCoordinator+PlaybackAccessibility.swift`: `615` lines
     - `AppCoordinator+SettingsAccessibility.swift`: `525` lines
   - Accessibility file line-count comparison (before Step 3 -> after Step 3):
     - `AppCoordinator+*Accessibility.swift`: `3,125` lines -> `2,912` lines (`-213` lines)
     - `WorkbenchAccessibility.swift`: `1,287` lines -> `1,279` lines (`-8` lines)
     - Combined accessibility coordination codebase: `4,412` lines -> `4,191` lines (`-221` lines), with zero duplicated UI/dialog/footer business branches remaining.
   - Verified `ExcerptListEditorTests.swift` `currentWorkbenchAccessibilityTargets()` assertions compile and pass without modification.

### Verification

- **Full App and Test Target Compilation**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: Exited `0` in `30.06s`; both `CueSeekerApp` and `CueSeekerNativePackageTests` compiled and linked cleanly.
- **Required Headless Step 3 Suites**:
  - Command: `swift test --package-path apps/macos-native --filter "WorkbenchAccessibilityStateTests|ExcerptListEditorTests|NoFolderOnboardingAndFileEmptyStateTests|WebDAVFolderDialogTests|SMBFolderDialogTests|FTPNFSFolderDialogTests|TaskQueueStoreTests|PlaybackMultiModuleOverlayIntegrationTests"`
  - Result: `54` of `54` Swift Testing tests passed in `0.489s` with zero window popups.
- **Touched-Area Headless Regression Check**:
  - Command: `swift test --package-path apps/macos-native --filter "PlaybackSubtitleFocusLayoutTests|SettingsStorePlaybackTests|ExcerptLifecycleAndInvalidItemsTests|FileRouteNavigationTests"`
  - Result: `39` of `39` Swift Testing tests passed in `0.604s`.
- **Engineering Documentation Language Verification**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-global-coordinator-and-accessibility-simplification.md`.

### Outcome

Step 3 is complete across `23` modified tracked files, `3` new accessibility extension files (`AppCoordinator+DialogAccessibility.swift`, `AppCoordinator+SettingsAccessibility.swift`, `AppCoordinator+PlaybackAccessibility.swift`), and this engineering record, with zero edits under `docs/human/` and all verified builds and tests passing cleanly.


---

## Step 4: Playback Three-Path Opening and Overlay Cue Action Deduplication

### Scope

Execute Step 4 of `docs/human/requirements/20261118-Engineering-Global Coordinator And Accessibility Focus Navigation Simplification.md` by extracting lightweight shared private/internal coordinator methods in place without creating any new playback manager classes or intermediate models, while preserving all playlist-source, Library resume-position, latency-probe, and overlay-dismissal behaviors:
1. Merge the duplicated ~105-line cue playback execution flow in `AppCoordinator+Playback.swift` (`play(_ result: SubtitleSearchResult, ...)`) and `AppCoordinator+Excerpt.swift` (`play(_ excerpt: Excerpt, ...)`) into one shared `playCue(...)` method on `AppCoordinator+Playback.swift`, preserving `.search` vs. `.excerpt` source identity, logging tags, and `excerpt.recordRecentExcerptPlayback(for:)` updates.
2. Extract shared playback-entry preparation (`preparePlaybackOpenContext`), out-of-library stop handling (`stopPlaybackForItemNotInLibrary`), and async open/not-in-library completion (`completePlaybackOpen`) across `openLibraryVideo` (`AppCoordinator+Library.swift`), `openSearchResult` (`AppCoordinator+Playback.swift`), and `openExcerpt` (`AppCoordinator+Excerpt.swift`), keeping each path's playlist-source setup, Library resume-position resolution, and latency-probe tags unchanged.
3. Merge duplicated cue action validation, clipboard writes, and toast feedback (`.excerpt`, `.copyCueText`, and `.copyCueMarkdownLink`) between `executePlaybackSubtitleFocusAction` (`AppCoordinator+PlaybackSubtitleFocus.swift`) and `requestPlaybackCommandPanelSearchAction` (`AppCoordinator+PlaybackCommandPanel.swift`) into shared `executeSharedPlaybackCueAction`, keeping each surface's `.playFromThisCue` dismissal and playback behavior intact.

### Summary of Changes

1. **Shared Cue Playback Execution (`AppCoordinator+Playback.swift`, `AppCoordinator+Excerpt.swift`)**:
   - Added `AppCoordinator.playCue(source:videoPath:subtitlePath:subtitleFormat:startMilliseconds:endMilliseconds:didPrepareTransition:)` in `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+Playback.swift` covering player initialization, open-video seek reuse vs. `PlaybackRequest` creation, decode-mode selection and `Playback requested` logging (`source=search` / `source=excerpt`), auto-stop boundary activation, subtitle readability validation, pending presentation binding, and failure handling.
   - Rewrote `play(_ result: SubtitleSearchResult, ...)` in `AppCoordinator+Playback.swift` and `play(_ excerpt: Excerpt, ...)` in `AppCoordinator+Excerpt.swift` as thin delegates to `playCue(...)`, retaining `self.excerpt.recordRecentExcerptPlayback(for: excerpt)` on Excerpt playback start, and removed the two orphaned `playbackSubtitleSource(for:)` overloads on `AppCoordinator+Playback.swift`.

2. **Three-Path Playback Open Preparation & Completion (`AppCoordinator+Playback.swift`, `AppCoordinator+Library.swift`, `AppCoordinator+Excerpt.swift`)**:
   - Extracted `preparePlaybackOpenContext(savesCurrentPlaybackHistory:forcesKeyboardFocusClear:)`, `stopPlaybackForItemNotInLibrary()`, and `completePlaybackOpen(...)` in `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+Playback.swift`.
   - Updated `openLibraryVideo`, `openSearchResult`, and `openExcerpt` to share those helpers while preserving `forcesKeyboardFocusClear: true` and `libraryPlaybackHistory(for:)` / `LibraryPlaybackIntentResolver.startPositionMilliseconds(history:)` resume resolution on Library opens, Search/Excerpt playlist installation, `excerpt.isValid || allowsUnavailableTarget` guarding, and `DebugInteractionLatencyProbe` target/trigger labels.

3. **Shared Playback Overlay & Command Panel Cue Actions (`AppCoordinator+PlaybackSubtitleFocus.swift`, `AppCoordinator+PlaybackCommandPanel.swift`)**:
   - Added `AppCoordinator.executeSharedPlaybackCueAction(_:surface:cueText:cueID:actionContext:isTargetInLibrary:)` in `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+PlaybackSubtitleFocus.swift` to unify `.excerpt` library checks and destination-menu toggling, `.copyCueText` clipboard copy and Toast feedback, and `.copyCueMarkdownLink` library checks, deep-link copy, and Toast feedback.
   - Updated `executePlaybackSubtitleFocusAction` (also reusing `stopPlaybackForItemNotInLibrary()` for out-of-library `.current` play and removing unused `copyPlaybackSubtitleFocusCueText`) and `requestPlaybackCommandPanelSearchAction` to delegate those three non-playback actions while keeping each surface's `.playFromThisCue` dismissal and playback behavior unchanged.

### Verification

- **Full App Compilation**:
  - Command: `swift build --package-path apps/macos-native`
  - Result: Exited `0` in `6.12s`.
- **Full App and Test Target Compilation**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: Exited `0` in `9.50s`.
- **Prompt-Specified Headless Playback & Navigation Filter**:
  - Command: `swift test --package-path apps/macos-native --filter "PlaybackEntryAndExcerptNavigationTests|PlaybackExcerptOverlayTests|PlaybackSearchOverlayTests|PlaybackLibraryOverlayTests|PlaybackLibraryChangeTests|PlaybackPlaylistSourceTests|PlaybackSegmentCompletionTests|RecentPlaybackSessionRegressionTests|URLSchemeCuePlaybackTests|URLSchemeSearchRoutingTests"`
  - Result: `94` of `97` Swift Testing tests passed; `3` pre-existing baseline failures occurred in untouched `PlaybackPlaylistSourceTests` (`PlaybackPlaylistSourceTests.swift` lines `290`, `397`, and `459`, where `isCueInLibrary` / `excerptIDsInLibrary` query an empty temporary database for unindexed mock items, matching the baseline state prior to Step 1).
- **Clean Headless Playback, Action, & Accessibility Verification**:
  - Command: `swift test --package-path apps/macos-native --filter "PlaybackEntryAndExcerptNavigationTests|PlaybackExcerptOverlayTests|PlaybackSearchOverlayTests|PlaybackLibraryOverlayTests|PlaybackLibraryChangeTests|PlaybackSegmentCompletionTests|RecentPlaybackSessionRegressionTests|URLSchemeCuePlaybackTests|URLSchemeSearchRoutingTests|PlaybackSubtitleFocusKeyboardActionTests|WorkbenchAccessibilityStateTests"`
  - Result: `110` of `110` Swift Testing tests passed in `2.549s` with zero window popups.
- **Additional Related Headless Regression Check**:
  - Command: `swift test --package-path apps/macos-native --filter "SearchInvalidItemsPruningTests|PlaybackMultiModuleOverlayIntegrationTests|WorkbenchInvalidationTests|ControllerInputTests|PlaybackStoreTests|ExcerptLifecycleAndInvalidItemsTests"`
  - Result: `43` of `43` Swift Testing tests passed in `1.132s`.
- **Engineering Documentation Language Verification**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-global-coordinator-and-accessibility-simplification.md`.

### Outcome

Step 4 is complete across `5` modified tracked files under `apps/macos-native/Sources/CueSeekerApp/App/` (`312 insertions(+), 403 deletions(-)`, net `-91` lines) plus this engineering record, with zero edits under `docs/human/` and zero regressions across all verified headless suites.

---

## Overall 4-Step Convergence Summary

- **Architecture & Red-Line Compliance**: Completed all 4 steps on `main` without introducing any new standalone framework, view-scanning engine, playback manager class, redundant intermediate model, or production test hook; preserved cross-module indexing, rename sync, URL routing, controller support, data-order accessibility traversal, and UI/playback design parity.
- **Cumulative Source Footprint (`f9827fd` -> Step 4)**: Across `apps/macos-native/Sources/`, touched `57` source files with `4,227 insertions(+), 4,902 deletions(-)` (net `-675` lines overall; net `-1,136` lines across `apps/macos-native/Sources/CueSeekerApp/App/`):
  - Step 1 eliminated `3` isolated single-module `AppCoordinator` extensions (`+Data`, `+FileDetail`, `+SubtitleScreenshotExport`) and `34` pure forwarding wrappers, and moved Settings UI state out of `WorkbenchAccessibilityCoordinator`.
  - Step 2 collapsed `5` parallel accessibility focus states, `5` card-action callback dictionaries, `2` text-input registries, and `8` duplicated keyboard/controller boilerplate paths into unified window-domain focus bases (`mainFocus` / `settingsFocus`), unified stepping/dispatch helpers, and an active-layer reconcile fast path, backed by new headless `WorkbenchAccessibilityStateTests`.
  - Step 3 removed duplicated accessibility-side validation/counting/protocol-switch branches so accessibility activation reuses the primary UI action paths, and split `AppCoordinator+WorkbenchAccessibility.swift` (`3,125` lines) into 4 focused domain extensions totaling `2,912` lines.
  - Step 4 consolidated cue playback execution (`playCue`), three-path playback opening preparation/completion (`preparePlaybackOpenContext`, `stopPlaybackForItemNotInLibrary`, `completePlaybackOpen`), and overlay/command-panel cue actions (`executeSharedPlaybackCueAction`).
