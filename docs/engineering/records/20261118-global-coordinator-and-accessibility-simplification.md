# Clean Up Global Coordinator Forwarding Wrappers and Rehome Single-Module Concerns

- **Requirement:** `docs/human/requirements/20261118-Engineering-Global Coordinator And Accessibility Focus Navigation Simplification.md` (Step 1 only)
- **Referenced Engineering Documents:**
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Base Commit:** `f9827fd` (`main`, following the separate requirement commit from `0aab5d8`)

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
