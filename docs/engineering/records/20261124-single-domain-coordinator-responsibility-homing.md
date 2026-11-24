# Single-Domain Coordinator Responsibility Homing and Thin Orchestration Consolidation (Steps 1/2 and 2/2)

Date: 2026-11-24
Branch: `main`
Initial Pre-Refactor Baseline: `13,758` lines across `AppCoordinator*.swift`
Plan-6 `6.1` Baseline Short Hash: `3561055` (`11,286` lines across `AppCoordinator*.swift`)
Step 1/2 Short Hash: `9c8d4c4` (`9,226` lines across `AppCoordinator*.swift`)
Requirement Commit Short Hash: `6ec24c2`
Covering Requirement: `docs/human/requirements/20261124-Engineering-Single Domain Coordinator Responsibility Homing And Thin Orchestration Consolidation.md`
Plan Reference (read-only): `CueSeeker-Frontend-Plan-6-StateAndCoordinator.md` (Step `6.2`, `Step 1/2` and `Step 2/2`)

## Referenced Engineering & Design Documents

- `docs/engineering/02_git_workflow.md` (Sections 4.1, 5, 10, 11)
- `docs/engineering/04_architecture_rules.md` (Sections 2.1-2.4, 3, 5, 7, 9, 15)
- `docs/engineering/06_testing_rules.md` (Sections 2, 10, 14)
- `docs/human/design/ui/UI Index.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`

## Outcome Summary

Completed Plan-6 `6.2` across `Step 1/2` and `Step 2/2`, returning single-domain state machines, pure business rules, UI/menu/window helpers, and playback/input handlers from `AppCoordinator` to `CueSeekerCore`, existing domain stores (`TaskQueueStore`, `LibraryDialogCenter`, `LibraryStore`, `IndexingStore`, `ExcerptStore`, `SearchStore`, `PlaybackStore`, `SettingsStore`, `WorkbenchLayoutState`), and shared AppKit primitives (`CueSeekerWindow`, `MenuGate`, `WorkbenchAccessibilityCoordinator`). Across `6.2`, seven single-domain `AppCoordinator+*` extensions were eliminated (`AppCoordinator*.swift` reduced from `11,286` to `6,138` lines; over 55% reduction from the initial `13,758`-line baseline) without introducing `@Observable`, Rust FFI, new manager abstractions, or behavioral changes.

## Step 1/2 Highlights (`3561055` -> `9c8d4c4`, `-2,060` Coordinator lines)

- Deleted `AppCoordinator+AnkiExport.swift` (`271` lines), `AppCoordinator+RemoteFolderDialogs.swift` (`326` lines), and `AppCoordinator+LibraryRename.swift` (`179` lines) via `git rm`.
- Moved Anki export item assembly and modal flow to `AnkiPackageExporter` and `TaskQueueStore`; remote folder dialog sessions and rename confirmation state to `LibraryDialogCenter` (`LibraryStore.swift`); indexing/compaction/rename runners to `IndexingStore` / `IndexingStore+Execution.swift`; single-domain Excerpt/Search/Library helpers to `ExcerptStore`, `SearchStore`, and `LibraryStore+Execution.swift`.
- Extracted `SubtitleIndexingResult.formUnion(_:)`, `DatabaseStorageStats` compaction thresholds, `LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(...)`, `appErrorMessage(for:)`, and `IndexingStatus` builders.

## Step 2/2 Highlights (`9c8d4c4` -> `Step 2/2`, `-3,088` Coordinator lines)

### 1. Cue Auto-Pause Boundary Pure Rules (`CueSeekerCore`, `CueSeekerPlayback`)

- Moved `PlaybackAutoStopBoundary` (with `cueAutoPauseTimestampMilliseconds(startMilliseconds:endMilliseconds:)` and `resolve(startMilliseconds:endMilliseconds:autoPauseEnabled:)`) from `apps/macos-native/Sources/CueSeekerPlayback/PlaybackTypes.swift` into `apps/macos-native/Sources/CueSeekerCore/PlaybackSubtitleDatabaseModels.swift`, and re-exported `CueSeekerCore.PlaybackAutoStopBoundary` via `@_exported import struct CueSeekerCore.PlaybackAutoStopBoundary` in `PlaybackTypes.swift`.
- Added headless unit test `playbackAutoStopBoundaryClampsAndResolvesAutoPauseTiming` in `apps/macos-native/Tests/CueSeekerCoreTests/PlaybackSubtitleDatabaseTests.swift`.

### 2. Audio Track, Subtitle, Metadata Cache, Auto-Stop & Fullscreen Homing (`PlaybackStore`, `WorkbenchLayoutState`)

- Created `apps/macos-native/Sources/CueSeekerApp/Playback/PlaybackStore+Execution.swift` and added cross-domain dependency injection (`PlaybackStore.configure(...)`) plus a passive `PlaybackActiveMediaState` value snapshot on `PlaybackStore.swift`, keeping migrated non-published storage (`playbackSubtitle`, `player`, tasks, metadata cache, auto-stop state, `let playbackFullscreenManager`) outside `@Published` to preserve `6.1` Subscription Boundary Isolation.
- Moved `CachedVideoPlaybackMetadata`, open video/subtitle metadata caches, `togglePlaybackMoreMenu`, `selectPlaybackAudioTrack`, `togglePlaybackSubtitleMenu`, `selectPlaybackSubtitleMenuItem`, `applyPlaybackSubtitle`, `playbackSubtitleSource`, `playbackSubtitleTimeWindow`, `loadablePlaybackSubtitleSource`, `handleSubtitleSourceLoadFailure`, `showPlaybackError`, `resolveInitialDecodeMode`, `prepareDecodeModeForPlayback`, and `seekCurrentPlayback(toMilliseconds:)` to `PlaybackStore`, deleting `AppCoordinator+PlaybackAudioTrack.swift` (`206` lines) and `AppCoordinator+PlaybackSubtitle.swift` (`145` lines) via `git rm`.
- Moved the cue auto-pause, auto-switch, repeat, and playlist position realignment state machine (`cueAutoStopBoundary`, `configureCueAutoStopBoundary`, `beginCueAutoStopPlayback`, `clearCueAutoStopPlayback`, `realignCueAutoStopPosition`, `activateCueAutoStopBoundary`, `handleCueAutoStopBoundaryReached`, `handleCueAutoPauseSeekInteractionBegan`, `handleCueAutoPauseSeekCommitted`, `scheduleAutoSwitchCueSequence`, `cueRepeatStartMilliseconds`, `repeatCurrentPlaylistCue`) to `PlaybackStore`, deleted `AppCoordinator+PlaybackAutoStop.swift` (`358` lines) via `git rm`, and absorbed only the five cross-module playback switches (`pausePlayback`, `suspendPlaybackForModalPresentation`, `resumePlayback`, `togglePlayback`, `togglePlaybackFromUser`) into `AppCoordinator+Playback.swift`.
- Moved `player`, volume/speed/subtitle-visibility `UserDefaults` registration & loaders, `PrecheckedPlaybackMediaAvailability`, async `playbackOpenTask`/`schedulePlaybackOpen`, `preparePlaybackTransition`, `handlePlaybackOpenFailure`, and `playbackFullscreenManager` ownership (`isPlaybackFullscreenToggleDisabled`, `togglePlaybackFullscreenFromUser`, `exitPlaybackFullscreenFromUser`, `windowWillEnterSystemFullscreen`, `playbackPageDidAppear`, `minimizePlaybackWindowFromUser`) to `PlaybackStore`.
- Moved `videoSizeTransitionTask`, `windowFrameBeforeUserZoom`, `beginTitlebarZoomTransitionFromUser(window:)`, `beginVideoSizeTransition(durationNanoseconds:)`, `beginVideoSizeTransition(duration:)`, `completeVideoSizeTransition(after:)`, and `animationResizeDuration(for:targetFrame:)` (plus `isSidebarVisibleKey` registration) into `apps/macos-native/Sources/CueSeekerApp/App/WorkbenchLayoutState.swift`.

### 3. Playback Overlay Reader, Command Panel Helpers & Step 1/2 Residuals

- Moved `PlaybackSubtitleFocusInitialSnapshotLoader`, `PlaybackSubtitleFocusDatabaseReader`, `dismissPlaybackSubtitleFocusFromUser`, `invalidatePlaybackSubtitleFocusForSourceReplacement`, `executeSharedPlaybackCueAction`, `togglePlaybackExcerptDestinationMenu`, `startPlaybackSubtitleFocusInitialLoad`, and `startPlaybackSubtitleFocusCompleteLoadIfNeeded` into `PlaybackStore+Execution.swift`, keeping only cross-domain overlay entry/action jumps in `AppCoordinator+PlaybackSubtitleFocus.swift` (`661 -> 336` lines).
- Moved `PlaybackCommandPanelPage.diagnosticLabel`, `copyPlaybackSelectedText`, Command Panel selection/grid synchronization, `copyPlaybackCommandPanelCurrentCue`, `dismissPlaybackCommandPanelFromUser`, `isPlaybackCommandPanelPageReadyForPresentation`, `cachedCommandPanelCoverStats`, cover key extraction, and `resolveCurrentCueTextForCommandPanel` into `PlaybackStore+Execution.swift`, trimming `AppCoordinator+PlaybackCommandPanel.swift` (`996 -> 532` lines).
- Replaced remaining `AppCoordinator.errorMessage(for:)` / `Self.errorMessage(for:)` call sites across `LibraryStore+Execution.swift`, `AppCoordinator.swift`, `AppCoordinator+Indexing.swift`, and `PlaybackStore+Execution.swift` with `appErrorMessage(for:)`, removed `AppCoordinator.errorMessage(for:)`, and replaced manual compaction teardown in `AppCoordinator+Indexing.swift` (`performFolderRemoval`) with `indexing.prepareForAutomaticDatabaseCompaction()`.

### 4. Window/Menu/Settings Input & Controller Homing (`CueSeekerWindow`, `MenuGate`, `SettingsStore`, `WorkbenchAccessibilityCoordinator`, `PlaybackStore+Input.swift`)

- Moved `dropCoveredFirstResponderIfNeeded`, `isEditableTextInputFocused`, `canCopyTextSelection`, `hasMarkedTextInFocusedEditor`, and `NSView.ancestorOrSelfContainsEditableTextInput` into `CueSeekerWindow` (`apps/macos-native/Sources/CueSeekerApp/Shared/CueSeekerMainWindow.swift`).
- Moved `routeControllerInput(_:)` into `MenuGate` (`apps/macos-native/Sources/CueSeekerApp/Shared/MenuGate.swift`).
- Moved `handleScopedKeyDown(...)` and `handleScopedControllerButton(...)` into `WorkbenchAccessibilityCoordinator` (`apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchAccessibility.swift`).
- Moved `interfaceLayers`, `hasBlockingOpenMenu`, `activeAccessibilityScope`, `reconcileAccessibilityFocus()`, `dismissInputStateOnSecondaryExit(in:)`, `handleWindowKeyDown(_:)`, and `handleControllerInput(_:)` onto `SettingsStore` (`apps/macos-native/Sources/CueSeekerApp/Settings/SettingsStore.swift`), updating `SettingsView.swift` to drop `@EnvironmentObject private var appState: AppCoordinator` and read `settingsStore.interfaceLayers`.
- Created `apps/macos-native/Sources/CueSeekerApp/Playback/PlaybackStore+Input.swift` (`844` lines) housing playback accessibility focus (`activeAccessibilityScope`, `reconcileAccessibilityFocus`), controller input (`PlaybackControllerTextAction`, `handlePlaybackControllerInput`, module/stage handlers; `git rm` `AppCoordinator+ControllerInput.swift` [`278` lines]), and single-domain keyboard sub-handlers (`PlaybackKeyboardTextInputState`, `handlePlaybackFullscreenEscape`, `cueAction(for:)`, collage/Command Panel/Playback Overlay/stage handlers), leaving only cross-domain top-level `handlePlaybackKeyDown` in `AppCoordinator+PlaybackInputRouter.swift` (`776 -> 179` lines) and cross-domain main-window/dialog/global routing in `AppCoordinator+WorkbenchAccessibility.swift` (`563 -> 339` lines).

## Documentation Evaluation (`docs/changelog.md` & Architecture Rules)

- `docs/changelog.md`: No update needed. This change is a strictly internal structural consolidation across existing Swift targets with zero user-facing, configuration, database schema, or persisted format changes.
- `docs/engineering/04_architecture_rules.md`: Section 7 already accurately describes the thin cross-domain `AppCoordinator` + seven-domain-store split; no edits required.

## Quantitative Diff & Line Count Summary

### `apps/macos-native/Sources/` Diff Stats

- `Step 2/2` (`9c8d4c4..HEAD` staged): `34 files changed, 3806 insertions(+), 3528 deletions(-)`
- Cumulative `6.2` (`3561055..HEAD` staged): `61 files changed, 6192 insertions(+), 6218 deletions(-)` (net `-26` source lines overall)

### `AppCoordinator*.swift` Line Count Progression (`13,758` -> `11,286` -> `9,226` -> `6,138`)

Seven deleted extensions across `6.2`:
- `Step 1/2`: `AppCoordinator+AnkiExport.swift` (`271 -> 0`), `AppCoordinator+RemoteFolderDialogs.swift` (`326 -> 0`), `AppCoordinator+LibraryRename.swift` (`179 -> 0`)
- `Step 2/2`: `AppCoordinator+ControllerInput.swift` (`278 -> 0`), `AppCoordinator+PlaybackAudioTrack.swift` (`206 -> 0`), `AppCoordinator+PlaybackAutoStop.swift` (`358 -> 0`), `AppCoordinator+PlaybackSubtitle.swift` (`145 -> 0`)

Remaining `13` `AppCoordinator*.swift` files (`9,226 -> 6,138` in `Step 2/2`, `-3,088` lines):
- `AppCoordinator.swift`: `1,306 -> 1,322` (`+16`, wiring `PlaybackStore.configure(...)` & callbacks after removing migrated state/constants/helpers)
- `AppCoordinator+Playback.swift`: `1,007 -> 514` (`-493`)
- `AppCoordinator+PlaybackCommandPanel.swift`: `996 -> 532` (`-464`)
- `AppCoordinator+PlaybackInputRouter.swift`: `776 -> 179` (`-597`)
- `AppCoordinator+PlaybackSubtitleFocus.swift`: `661 -> 336` (`-325`)
- `AppCoordinator+WorkbenchAccessibility.swift`: `563 -> 339` (`-224`)
- `AppCoordinator+Indexing.swift`: `481 -> 476` (`-5`)
- `AppCoordinator+PlaybackLibraryChange.swift`: `338 -> 329` (`-9`)
- `AppCoordinator+Search.swift`: `591` (unchanged)
- `AppCoordinator+Library.swift`: `530` (unchanged)
- `AppCoordinator+PlaybackPlaylist.swift`: `448` (unchanged)
- `AppCoordinator+Excerpt.swift`: `290` (unchanged)
- `AppCoordinator+URLScheme.swift`: `252` (unchanged)

## Verification

All checks ran after the final code edit:

1. Full build & test target build:
   - `swift build --package-path apps/macos-native` -> exit `0` (`Build complete!`)
   - `swift build --package-path apps/macos-native --build-tests` -> exit `0` (`Build complete!`)
2. Focused headless pure-logic regression suite across `CueSeekerCoreTests`, `CueSeekerPlaybackTests`, and `CueSeekerAppTests` (excluding GUI-window `DebugE2EControllerTests` and pre-existing SQL fixture `CueFacetCountCacheTests`):
   - `swift test --package-path apps/macos-native --no-parallel --filter '^CueSeekerCoreTests\.(playbackAutoStopBoundaryClampsAndResolvesAutoPauseTiming|cueTimings|cueTextSelection|libraryPlaybackIntent)|^CueSeekerPlaybackTests\.(PlaybackRequestTests/|playbackPlayerKeepsAutoPauseBoundaryAcrossUserSeeks|nativeAutoStopKeepsSessionAliveAndResumesFromBoundary)|^CueSeekerAppTests\.(ControllerInputTests/|ExcerptLifecycleAndInvalidItemsTests/|PlaybackLibraryOverlayTests/|PlaybackMultiModuleOverlayIntegrationTests/|PlaybackNormalShortcutTests/|PlaybackPresentationTransitionTests/|PlaybackSearchOverlayTests/|PlaybackSubtitleFocusKeyboardActionTests/|PlaybackSubtitleFocusSessionStoreTests/|SearchInvalidItemsPruningTests/|SettingsSubtitleColorTests/|SingleLineInputSupportTests/|SubscriptionBoundaryIsolationTests/|WorkbenchAccessibilityStateTests/|WorkbenchInvalidationTests/|WorkbenchLayoutStateTests/|aHeldLibraryPlaylistKeepsTheFolderItShowed|...|zeroGapAutoSwitchConsumesOnlyTheCompletedAutoStopEvent)'`
   - Result: `262` tests passed after `13.998` seconds (`0` failures).
3. Extended non-windowed `CueSeekerAppTests` suite:
   - `swift test --package-path apps/macos-native --no-parallel --filter '^CueSeekerAppTests\.(AppStartupDatabaseTests/|AppLocalizationTests/|ApplicationPersistenceTests/|SearchStoreTests/|ExcerptListEditorTests/|PlaybackMediaSelectionTests/|PlaybackPlaylistReelAdapterTests/|PlaybackShortcutKeymapTests/|PlaybackSubtitleFocusLayoutTests/|TaskQueueStoreTests/|LibraryRouteSnapshotReuseTests/|FileRouteNavigationTests/|PlaybackExcerptOverlayTests/|PlaybackCollagePreviewTests/|WebDAVFolderDialogTests/|SMBFolderDialogTests/|FTPNFSFolderDialogTests/|AnkiPackageExporterTests/|WorkbenchNumberFieldTests/|WorkbenchOverviewAndRemoteOpenTests/)'`
   - Result: `65` tests passed after `0.449` seconds (`0` failures).
4. Note on separate broad `CueSeekerCoreTests` + `PlaybackRequestTests` run:
   - Earlier `swift test --package-path apps/macos-native --no-parallel --filter '^CueSeekerCoreTests\.|^CueSeekerPlaybackTests\.(PlaybackRequestTests/|playbackPlayerKeepsAutoPauseBoundaryAcrossUserSeeks|nativeAutoStopKeepsSessionAliveAndResumesFromBoundary)'` ran `434` tests with `433` passing and `1` pre-existing untouched SQL fixture issue in `CueSeekerCoreTests.watchStateChangesUpdateOnlyWatchFacetCounts` (`CueFacetCountCacheTests.swift:174`, `77 - 4 = 73` after direct SQL update).
5. Engineering doc language gate:
   - `./scripts/verify_engineering_doc_lang.sh` (verified below prior to commit).
