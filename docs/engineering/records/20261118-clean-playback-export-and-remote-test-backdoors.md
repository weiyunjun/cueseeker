# 2026-11-18 Step 3 Cleanup of Playback, Subtitle Overlay, Export, and Remote Protocol Test Backdoors

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Diagnostic Probes And Production Test Backdoor Cleanup.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-step commit `29eaaf7`)

## Scope

Execute Step 3 of the diagnostic probes and production test backdoor cleanup requirement across `CASSRendering`, `CNativePlayback`, `CueSeekerCore`, `CueSeekerPlayback`, `CueSeekerApp/Export`, `AppCoordinator` remote folder wiring, and their corresponding test suites. Step 4 virtual table backdoors, Step 5 playback overlay and shared control backdoors, `PlaybackSubtitleFirstFrameTelemetry` formal logging and existing observer hooks (`setTestObserver`, `setPresentationCommitTestObserver`), `PlaybackPlayer`'s unit-test hardware mixer auto-mute safeguard, and `docs/human/` remain untouched.

## Summary of Changes

1. **Removed Playback, Subtitle Overlay, Renderer, Font, Database, and Telemetry Backdoors**:
   - `apps/macos-native/Sources/CueSeekerPlayback/SourceFaithfulASSSubtitleOverlayView.swift`: Removed `ASSIndexedPartialLoadDiagnostics` (artificial load/render delay switches, scoped path filter, chunk/session counters, and `resetForTesting`), `ValidatedASSOffsetIndexMemoryCache.clear()`, `waitForArtificialDelayIfNeeded`, the `onChunkRead` diagnostics closure, and all `*ForTesting` overlay counters/properties (`rendererLoadCountForTesting`, `rendererInPlaceResizeCountForTesting`, `rendererRenderDispatchCountForTesting`, `rendererRenderCompletionCountForTesting`, `layerClearCountForTesting`, `isRenderInFlightForTesting`, `pendingTimestampMillisecondsForTesting`, `rendererWorkerIdentityForTesting`).
   - `apps/macos-native/Sources/CueSeekerPlayback/SRTSubtitleOverlayView.swift`: Removed `artificialLoadDelaySecondsForTesting`, `artificialLoadDelayPathSubstringForTesting`, `sourceLoadCountForTesting`, `layoutBuildCountForTesting`, and the artificial sleep delay in the subtitle load task.
   - `apps/macos-native/Sources/CueSeekerPlayback/PlaybackPlayer.swift`: Removed `hasPendingManualSubtitleSwitchForTesting`, `assEngineInitializationCountForTesting`, `resetASSEnginePoolForTesting`, `nativeAudioMainMixerOutputVolumeForTesting`, `hasDisplayedSubtitleImageForTesting`, `assOverlayViewForTesting`, and `srtOverlayViewForTesting`, while keeping the automatic unit-test mixer mute protection intact.
   - `apps/macos-native/Sources/CASSRendering/include/SFXASSRenderer.h` and `apps/macos-native/Sources/CASSRendering/SFXASSRenderer.m`: Removed `gSFXASSEngineInitCountForTesting`, `engineInitializationCountForTesting`, and `resetFontEnvironmentPoolForTesting`.
   - `apps/macos-native/Sources/CueSeekerPlayback/ASSFontAliasResolver.swift`: Removed `snapshotScanCount`, `tableBuildCount`, `resetForTesting`, `snapshotScanCountForTesting`, and `tableBuildCountForTesting`.
   - `apps/macos-native/Sources/CNativePlayback/include/SFXNativePlaybackPlayer.h` and `apps/macos-native/Sources/CNativePlayback/SFXNativePlaybackPlayer.m`: Removed `requestAudioOutputRecoveryForTesting`.
   - `apps/macos-native/Sources/CueSeekerCore/PlaybackSubtitleDatabase.swift`: Removed `openedDatabaseConnectionCountForTesting` and its backing `openedConnectionCount` / `currentOpenedConnectionCount` probe tracking in `ConnectionBox`.
   - `apps/macos-native/Sources/CueSeekerPlayback/PlaybackSubtitleFirstFrameTelemetry.swift`: Removed `resetForTesting` while preserving formal first-frame telemetry logging.

2. **Stripped Probe Counters and Backdoor Assertions from Retained Media and Index Tests**:
   - Updated `PlaybackVerticalSyncAndIndexedASSTests.swift`, `CASSRenderingProbeTests.swift`, `NativePlaybackMediaTimelineTests.swift`, `ASSEventOffsetIndexTests.swift`, and `PlaybackStoreTests.swift` to remove assertions and resets targeting the removed counters, pool reset hooks, `PlaybackPlayer.nativeAudioMainMixerOutputVolumeForTesting`, and `requestAudioOutputRecoveryForTesting` (including removing `nativePlaybackRebuildsAudioOutputAndContinuesInCurrentSession` which exclusively tested `requestAudioOutputRecoveryForTesting`).
   - Preserved all pure-logic and rendering checks for ASS partial/fallback rendering, SSA and custom event-column ordering, font warmup concurrency, pixel output, `ASSEventOffsetIndex` decompression guards, logical player volume (`100` / `75`), and read-only SQLite invariants.

3. **De-Backdoored Exporter Helpers and Remote Protocol Clients**:
   - `apps/macos-native/Sources/CueSeekerApp/Export/AnkiPackageExporter.swift` and `AnkiPackageExporterTests.swift`: Removed `_noteTypeForTesting`, `_cardTemplatesForTesting`, and `_textHTMLForTesting`; changed `noteType(for:)`, `cardTemplates(options:)`, and `textHTML(for:)` from `private` to `internal` and updated tests to call them directly.
   - `apps/macos-native/Sources/CueSeekerPlayback/SubtitleScreenshotExporter.swift` and `SubtitleScreenshotExporterTests.swift`: Removed `_videoFrameArgumentsForTesting`, `_renderSRTFrameForTesting`, `_selectedASSRenderScriptForTesting`, and `_composeCollageForTesting`; promoted `videoFrameArguments(videoPath:timestampMilliseconds:supportsSkipInternalSubtitles:containerProbe:)`, `renderSRTFrame`, `selectedASSRenderScript`, `SubtitleBand`, and `RenderedSubtitleFrame` to `internal`, and updated tests to call the internal helpers and `composeCollage(_:)` directly.
   - `apps/macos-native/Sources/CueSeekerCore/{SMBSupport.swift,NFSSupport.swift,FTPSupport.swift,WebDAVSupport.swift}`: Removed `setCustomResolverForTesting`, `setCustomBackendForTesting`, and `setCustomHTTPHandlerForTesting` (plus now-unused `customBackendsByHost` and `HostRoutingFTPBackend` / `HostRoutingNFSBackend`), making `customResolver`, `customBackend`, and `customHTTPHandler` immutable `let` dependencies passed via defaulted initializer parameters.
   - Added defaulted `webdavClient`, `smbClient`, `ftpClient`, and `nfsClient` initializer parameters to `SubtitleIndexer` and `AppCoordinator` (`AppCoordinator.swift`, `AppCoordinator+RemoteFolderDialogs.swift`, `AppCoordinator+Indexing.swift`, `AppCoordinator+LibraryRename.swift`), and updated `SMBSupportTests.swift`, `FTPNFSSupportTests.swift`, `WebDAVSupportTests.swift`, `SMBFolderDialogTests.swift`, `FTPNFSFolderDialogTests.swift`, and `WebDAVFolderDialogTests.swift` to construct isolated client/resolver instances instead of mutating `.shared` singletons.

## Verification

- **Package & test target build**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`Build complete! (54.61s)`).
- **Main app & benchmark product builds**:
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`Build of product 'CueSeeker' complete! (0.30s)`).
  - Command: `swift build --package-path apps/macos-native --product SearchBench`
  - Result: exited `0` (`Build of product 'SearchBench' complete! (0.41s)`).
- **Targeted headless pure-logic tests (zero window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "PlaybackVerticalSyncAndIndexedASSTests|CASSRenderingProbeTests|NativePlaybackMediaTimelineTests|ASSEventOffsetIndexTests|PlaybackStoreTests|SubtitleScreenshotExporterTests|AnkiPackageExporterTests|SMBSupportTests|FTPNFSSupportTests|WebDAVSupportTests|SMBFolderDialogTests|FTPNFSFolderDialogTests|WebDAVFolderDialogTests"`
  - Result: XCTest `CASSRenderingProbeTests` executed `12` tests with `0` failures (`0.048s`), and Swift Testing executed `90` tests across the 12 targeted suites with `0` failures (`28.710s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-clean-playback-export-and-remote-test-backdoors.md`
  - Result: verified cleanly with exit code `0`.

## Outcome

Step 3 is complete: all specified playback, subtitle overlay, ASS renderer, font resolver, subtitle database, telemetry reset, exporter wrapper, and mutable remote-protocol test backdoors are removed from production modules, pure-logic test entry points use regular `internal` visibility and initializer parameters, and all builds and targeted headless tests pass cleanly.
