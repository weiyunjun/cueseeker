# 2026-11-18 Step 2 Retirement of Legacy Perf Probes, FTS Vocabulary Diagnostics, and Task Delay Flags

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Diagnostic Probes And Production Test Backdoor Cleanup.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
  - `docs/engineering/08_end_to_end_testing.md`
- **Branch / Baseline**: `main` (pre-step commit `7f5ddfc`)

## Scope

Execute Step 2 of the diagnostic probes and production test backdoor cleanup requirement, plus remove the leftover wrapper script from Step 1 (`scripts/playback_sync_local_diagnostics.sh`). Step 3-5 UI/layout/playback test backdoors (`*ForTesting` other than `probeSurfaceForTesting()`, `measurementCount`, overlay inspection helpers, `CUESEEKER_PERF_PLAYBACK` in `SFXVideoToolboxSupport.m`, and `DebugE2EControllerTests.swift`) and `docs/human/` remain untouched.

## Summary of Changes

1. **Removed Leftover Step 1 Wrapper Script (`1` file deleted)**:
   - Deleted `scripts/playback_sync_local_diagnostics.sh` (which invoked `scripts/playback_sync_diagnostics.sh` removed in Step 1).

2. **Retired Legacy `com.cueseeker.perf` Performance Probe Cluster**:
   - Deleted `apps/macos-native/Sources/CueSeekerApp/Diagnostics/LayoutPerformanceProbeView.swift`, `apps/macos-native/Sources/CueSeekerApp/Diagnostics/UIInvalidationProbe.swift`, `apps/macos-native/Sources/CueSeekerApp/Search/SearchPerformanceLogger.swift`, `apps/macos-native/Sources/CueSeekerCore/SearchDiagnostics.swift`, `apps/macos-native/Sources/CueSeekerPlayback/PlaybackPerformanceProbe.swift`, and `apps/macos-native/Sources/CueSeekerApp/Diagnostics/AppPerformanceProbe.swift`.
   - Consolidated the `200ms` active `CFRunLoopObserver` main-thread stall observer and `breadcrumb(_:)` into `apps/macos-native/Sources/CueSeekerApp/Diagnostics/DebugInteractionLatencyProbe.swift` and wired `AppDelegate.applicationDidFinishLaunching` to start `DebugInteractionLatencyProbe.startMainRunLoopObserver()`, eliminating `CUESEEKER_PERF*` flags, `com.cueseeker.perf` logging, watchdog timers, and `/usr/bin/sample` automation while preserving local `AppLogger` stall and latency telemetry.
   - Removed all call sites and probe-only parameter forwarding (`UIInvalidationProbe`, `SearchPerformanceLogger`, `SubtitleSearchDiagnostic*`, `SearchDatabase` `diagnostics:` sinks, `PlaybackPerformanceProbe`, `LayoutPerformanceProbe`, `SubtitleTableProbeSurface`, `probeSurface`, `probeScope`, `uiProbeScope`, and `SubtitleTableCoordinator+Testing.swift`'s `probeSurfaceForTesting()`), while preserving `DispatchTime` timing for `AppLogger.shared` `db_ms` / `elapsed_ms` entries in `SearchStore+Execution.swift`.
   - Slimmed `apps/macos-native/Sources/CueSeekerApp/Excerpt/ExcerptOpenPerformanceTracker.swift` to emit only `AppLogger.shared.info(.excerpt, "Excerpt list opened", ...)` without `com.cueseeker.perf` console logging, `lastReport` / `lastReportsByListID` caches, `onReportEmitted`, or `reset`.

3. **Cleaned Retired Settings `Developer` FTS Vocabulary Diagnostic Remnants**:
   - Deleted `apps/macos-native/Sources/CueSeekerCore/SearchDatabase+FTSDiagnostics.swift` and `SubtitleFTSVocabularyDiagnostics` / `SubtitleFTSVocabularyTermDiagnostic` in `SearchDatabaseModels.swift`.
   - Removed `SearchFTSVocabularyDiagnosticsStatus` (`AppTypes.swift`), `searchFTSVocabularyDiagnostics*` state and background task handling across `SettingsStore.swift`, `IndexingStore.swift`, `AppCoordinator.swift`, and `AppCoordinator+Indexing.swift`, orphaned `"status.search_diagnostics_loading"` keys across all three `Localizable.strings` files, and the `CUESEEKER_BENCH_FTS_VOCAB` / `includesFTSVocabularyDiagnostics` path in `apps/macos-native/Sources/SearchBench/main.swift` (keeping `--headless-cold` and standard benchmarks intact).

4. **Removed Temporary Task Delay Environment Variable**:
   - Removed `waitForDebugTaskDelay` (`CUESEEKER_DEBUG_TASK_DELAY_SECONDS`) from `AppCoordinator+Indexing.swift`, `AppCoordinator+LibraryRename.swift`, and `AppCoordinator+AnkiExport.swift`.
   - Removed `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` and `CUESEEKER_PERF` checks from `apps/macos-native/Sources/CNativePlayback/SFXVideoToolboxSupport.m` while preserving `CUESEEKER_PERF_PLAYBACK`.

5. **Cleaned Transferred Probe Tests and Updated Impacted Suites**:
   - Deleted `apps/macos-native/Tests/CueSeekerAppTests/DebugTaskDelayTests.swift` and `apps/macos-native/Tests/CueSeekerAppTests/ExcerptPerformanceTrackerTests.swift`.
   - Updated `SearchDatabaseTests.swift`, `DatabaseTestSupport.swift`, `SettingsStoreSearchTests.swift`, `ExcerptPresentationTests.swift`, `SearchStoreTests.swift`, `FileRouteNavigationTests.swift`, and `WorkbenchPageScrollbarTests.swift` to drop removed probe/FTS-diagnostic assertions and `uiProbeScope` / `settings:` arguments while keeping all underlying functional assertions intact.
   - Preserved `AppLoggerTests.swift`, `DebugInteractionLatencyProbeTests.swift`, and `DebugE2EControllerTests.swift`.

6. **Updated Engineering Documentation**:
   - Cleaned outdated `com.cueseeker.perf`, `CUESEEKER_PERF*`, `UIInvalidationProbe`, and automatic `/usr/bin/sample` capture guidance from `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`, and `docs/engineering/08_end_to_end_testing.md`, while preserving local daily `AppLogger` rules, `AppDiagnosticTelemetryCollectionMode`, `DebugE2EController`, and `SearchBench`.

## Verification

- **Package & test target build**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`Build complete! (15.22s)`).
- **Search benchmark product build**:
  - Command: `swift build --package-path apps/macos-native --product SearchBench`
  - Result: exited `0` (`Build of product 'SearchBench' complete! (0.36s)`).
- **Targeted headless pure-logic tests (zero window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "AppLoggerTests|DebugInteractionLatencyProbeTests|SearchDatabaseTests|SettingsStoreSearchTests|ExcerptPresentationTests"`
  - Result: XCTest `DebugInteractionLatencyProbeTests` executed `7` tests (`0` failures), and Swift Testing ran `82` tests with `0` failures (`1.513s`).
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "WorkbenchPageScrollbarTests|FileRouteNavigationTests|SearchStoreTests|AppLocalizationTests|SearchQueryPlannerTests"`
  - Result: Swift Testing ran `59` tests with `0` failures (`1.236s`).
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "TableSandboxRowModelStoreTests"`
  - Result: Swift Testing ran `10` tests with `0` failures (`0.045s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/04_architecture_rules.md docs/engineering/06_testing_rules.md docs/engineering/08_end_to_end_testing.md docs/engineering/records/20261118-retire-legacy-perf-probes-and-fts-diagnostics.md`
  - Result: verified cleanly with exit code `0`.

## Outcome

Step 2 is complete: the legacy `com.cueseeker.perf` probe cluster, `CUESEEKER_PERF*` / `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` switches, retired FTS vocabulary diagnostics, `scripts/playback_sync_local_diagnostics.sh`, and transferred probe tests are removed, engineering docs reflect the current `AppLogger` + `DebugInteractionLatencyProbe` + `DebugE2EController` + `SearchBench` workflow, and all builds and targeted headless tests pass cleanly.
