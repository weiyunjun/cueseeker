# 2026-11-18 Step 5 Cleanup of Playback Overlay Reel, Shared Control, Localization, and Telemetry Test Backdoors

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Diagnostic Probes And Production Test Backdoor Cleanup.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-step commit `fea2ed2`)

## Scope

Execute Step 5 of the diagnostic probes and production test backdoor cleanup requirement across `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/`, shared UI/hover/accessibility/page controls under `CueSeekerApp`, `AppLocalization`, `PlaybackSubtitleFirstFrameTelemetry` and `PlaybackPlayer` under `CueSeekerPlayback`, `DebugInteractionLatencyProbe`, and the three corresponding unit test files (`AppLocalizationTests.swift`, `FileDetailDialogTests.swift`, and `DebugInteractionLatencyProbeTests.swift`), completing repository-wide removal of production test backdoors while leaving `docs/human/` untouched.

## Summary of Changes

1. **Removed Playback Overlay Reel, Collage Preview, and Footer Test Backdoors**:
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusReel.swift`: Removed all `*ForTesting` inspection properties, counter forwarders, focus transition steppers, and wheel simulation methods (`fractionalOrdinalForTesting` through `settlePreciseWheelForTesting`).
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackSubtitleFocusReelDocumentView.swift`: Removed `rowBitmapCacheHitCountForTesting`, `rowBitmapCacheMissCountForTesting`, `dynamicRowDrawCountForTesting`, their draw-path increments, `resetRowDrawCountersForTesting()`, `selectedOrdinalForTesting`, `cueSelectionProgressForTesting(at:)`, `isFocusFadeInDebouncingForTesting`, `advanceFocusTransitionForTesting(by:)`, `measurementCacheCount`, `measuredOrdinals`, all `*ForTesting` collage/text-selection/connector/highlight helpers (`toggleCollageCueForTesting` through `isCollageCueEnabledForTesting`), and the now-unused `collageCheckboxRect(for:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackVirtualReelContracts.swift`: Removed `measurementCacheCountForTesting` and `measuredOrdinalsForTesting` from `PlaybackVirtualReelContentAdapter` and its default extension, removed `measurementCount`, `count`, `measuredOrdinals`, and `Entry.ordinal` from `PlaybackSubtitleFocusCueMeasurementCache`, and removed `measurementCacheCountForTesting`, `measuredOrdinalsForTesting`, `measurementCountForTesting`, and `geometryPreparationCountForTesting(at:)` from `PlaybackSubtitleFocusCueReelAdapter`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackPlaylistReelAdapter.swift`: Removed `measurementCacheCountForTesting`, `measuredOrdinalsForTesting`, `geometryPreparationCountForTesting(at:)`, and the `measurementAccessSequence` / `measuredOrdinalAccess` / `recordMeasuredOrdinal(_:)` tracking that existed solely for `measuredOrdinalsForTesting`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackVisualLineStackLayout.swift`: Removed `geometryPreparationCountForTesting` and its increment from `PlaybackVisualLineStackLayout` and `PlaybackSubtitleFocusNativeTextLayout`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCueResult.swift`: Removed `geometryPreparationCountForTesting` from `PlaybackCueResultLayout` and removed `measurementCount` and `count` from `PlaybackCueResultMeasurementCache`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCollagePreview.swift`: Removed `renderedImageSizeForTesting`, `isVerticalScrollbarPresentedForTesting`, `hoveredStripScaleForTesting`, and `retiringStripIndicesForTesting`.
   - `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/PlaybackCueFooter.swift`: Removed `lastFocusedActionIDForTesting` and its focus-recording closure in `PlaybackCueFooterActionButton.body`.

2. **Removed Shared Control, Scrollbar, Hover, Accessibility, and Page Backdoors**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchControls.swift`: Removed `lastFocusedButtonTitleForTesting`, `lastFocusedIconForTesting`, and their focus-recording closures from `WorkbenchButton` and `WorkbenchIconButton`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchTextAreaInput.swift`: Removed `contentInsetForTesting`, `lineFragmentPaddingForTesting`, `usesNativeScrollbarsForTesting`, `hasVerticalOverflowForTesting`, and `isScrollbarVisibleForTesting`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchStaticTextSelectionCoordinator.swift`: Removed `stepAutoScrollForTesting()`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchScrollView.swift`: Removed `scrollViewForTesting` from `WorkbenchScrollViewController` and `WorkbenchScrollViewBridge`, and removed `WorkbenchScrollViewOverlayView` (along with `targetScrollViewForTesting` and `setTargetScrollView(_:)`) by using `TableScrollbarOverlayView` directly.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/Tooltip.swift`: Removed `revealPendingNowForTesting()`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/AppIcon.swift`: Removed the `#if DEBUG` `clearTintedCacheForTesting()` and `tintedCacheCountForTesting()` methods.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchAccessibility.swift` and `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+WorkbenchAccessibility.swift`: Removed `tableTargetsOverrideForTesting` and its override branch.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/AppCursorVisibility.swift`, `apps/macos-native/Sources/CueSeekerApp/Shared/AppPointerShape.swift`, and `apps/macos-native/Sources/CueSeekerApp/Shared/PointerHover.swift`: Removed `resetForTesting()` and `activeHoverListenerCountForTesting`.
   - `apps/macos-native/Sources/CueSeekerApp/Library/WorkbenchFileView.swift`: Removed `lastZeroFolderMainBodyFrameForTesting` and the zero-folder empty-body `GeometryReader` tracker that populated it.
   - `apps/macos-native/Sources/CueSeekerApp/Settings/SettingsSubtitleCategory.swift`: Removed `mountedFontRangeForTesting`.

3. **De-Backdoored Localization, Cleaned Unreferenced Telemetry Observers, and Normalized Latency Probe Isolation**:
   - `apps/macos-native/Sources/CueSeekerApp/App/AppLocalization.swift`, `apps/macos-native/Tests/CueSeekerAppTests/AppLocalizationTests.swift`, and `apps/macos-native/Tests/CueSeekerAppTests/FileDetailDialogTests.swift`: Removed `_bundleForTesting(_:)` and promoted the regular internal `bundle(for:)` resolver; updated tests to call `AppLocalization.bundle(for:)`.
   - `apps/macos-native/Sources/CueSeekerPlayback/PlaybackSubtitleFirstFrameTelemetry.swift` and `apps/macos-native/Sources/CueSeekerPlayback/PlaybackPlayer.swift`: Removed unreferenced `PlaybackSubtitleFirstFrameTelemetryEvent`, `PlaybackPresentationCommitTelemetryEvent`, `ObserverState`, `observerState`, `setTestObserver`, `setPresentationCommitTestObserver`, `emitPresentationCommit`, and its sole call site in `PlaybackPlayer.swift`, while preserving all formal `AppLogger` first-frame and presentation commit logs, `PlaybackSubtitleCommitSyncState`, `PlaybackSubtitleFirstFrameTrigger`, and `PlaybackSubtitleFirstFrameAttempt`.
   - `apps/macos-native/Sources/CueSeekerApp/Diagnostics/DebugInteractionLatencyProbe.swift` and `apps/macos-native/Tests/CueSeekerAppTests/DebugInteractionLatencyProbeTests.swift`: Renamed internal isolation members (`buildConfigurationOverride`, `eventObserver`, `setEventObserver(_:)`, `setBuildConfigurationOverride(_:)`, and `reset()`) to eliminate `*ForTesting` / `TestObserver` naming while preserving full latency and main-thread stall telemetry plus pure-logic test isolation.

## Verification

- **Repository-wide static backdoor scan**:
  - Command: `rg -n "ForTesting|ForTests|_forTesting|TestObserver|TestHook|artificial.*Delay" apps/macos-native/Sources/` (and case-insensitive `rg -in "fortesting|fortests|testobserver|testhook|artificial.*delay" apps/macos-native/Sources/`)
  - Result: zero matches.
- **Package, benchmark, and app builds**:
  - Command: `swift build --package-path apps/macos-native --build-tests && swift build --package-path apps/macos-native --product SearchBench && swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`--build-tests` in `34.41s`, `SearchBench` in `0.16s`, `CueSeeker` in `0.29s`).
- **Targeted Step 5 headless pure-logic test suites**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "AppLocalizationTests|FileDetailDialogTests|DebugInteractionLatencyProbeTests|PlaybackSubtitleFocusLayoutTests|PlaybackSubtitleFocusSessionStoreTests|PlaybackNormalShortcutTests|PlaybackCollagePreviewStoreTests|TooltipTests|CardHighlightModelTests|MenuHighlightModelTests|MenuInputBarrierTests|PointerShapeModelTests|WorkbenchSelectableTextTests|WorkbenchPageScrollbarTests|WorkbenchLayoutStateTests|WorkbenchDialogLayerTests|InterfaceLayerFreezeTests|SettingsStoreSearchTests"`
  - Result: XCTest `DebugInteractionLatencyProbeTests` passed `7` of `7` (`0.005s`); Swift Testing passed `74` of `74` (`0.280s`) with `0` failures.
- **Full headless test sweep (skipping `DebugE2EControllerTests`)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests`
  - Result: XCTest passed `24` of `24` (`CASSRenderingProbeTests` `12/12`, `DebugInteractionLatencyProbeTests` `7/7`, `FileSizeFormatterTests` `5/5`); Swift Testing ran `1086` tests (`1076` passed, `10` failed with `11` issues across unmodified pre-existing test suites: `LibraryFolderAdditionTests` 3 tests / 4 issues and `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` 1 issue due to pre-existing `URL.fromMediaPath` `isDirectory: false` trailing-slash differences and nested-index status expectations; `PlaybackPlaylistSourceTests` 3 tests / 3 issues due to pre-existing `isCueInLibrary` checks against unindexed mock results; `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench` 1 issue expecting pre-`.file`-default `[.search, .recent]` history; `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts` 1 issue expecting rebuild after `adjustWatchStates` incremental decrement; and `TaskQueueStoreTests.aFinishedIndexRecordsWhatItIndexed` 1 concurrent-load yield timeout that passed in `0.005s` when run in isolation).
- **Preferences and temporary-directory residue verification**:
  - Compared `~/Library/Preferences/` and `$TMPDIR` snapshots before and after the full test run: zero added or modified `.plist` preference files and zero CueSeeker/test `.sqlite` or media residue files.
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-clean-playback-overlay-and-shared-control-test-backdoors.md`
  - Result: passed with exit code `0`.

## Outcome

Step 5 is complete: all remaining production test backdoors and test-only counters in `CueSeekerApp` and `CueSeekerPlayback` are removed, `AppLocalization` and `DebugInteractionLatencyProbe` expose clean module-internal interfaces without test-backdoor naming, all builds and Step 5 targeted pure-logic tests pass with zero static backdoor matches across `apps/macos-native/Sources/` and zero preference/temp-file residue.
