# Clean Up Global Coordinator Forwarding Wrappers and Rehome Single-Module Concerns

- **Requirement:** `docs/human/requirements/20261118-Engineering-Global Coordinator And Accessibility Focus Navigation Simplification.md` (Steps 1 and 2)
- **Referenced Engineering Documents:**
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Base Commit:** `f9827fd` (`main`, Step 1 base; Step 2 builds on `1cd57c1`)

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
