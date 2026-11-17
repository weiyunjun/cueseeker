# 2026-11-18 Step 1 Retirement of Legacy Standalone Playback and ASS CLI Probes

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Diagnostic Probes And Production Test Backdoor Cleanup.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
- **Branch / Baseline**: `main` (pre-requirement commit `2b60945`, requirement commit `a057408`)

## Scope

Execute Step 1 of the diagnostic probes and production test backdoor cleanup requirement: retire the four early standalone playback/ASS command-line probes and the accompanying sync diagnostic script, and remove their executable products and targets from `apps/macos-native/Package.swift`. All Step 2-5 targets, production source files (`CueSeekerApp`, `CueSeekerCore`, `CueSeekerPlayback`, `CNativePlayback`, `CASSRendering`, `CSMBClient`, `SearchBench`), test suites (including `apps/macos-native/Tests/CASSRenderingTests/CASSRenderingProbeTests.swift`), and `docs/human/` remained untouched.

## Summary of Changes

1. **Retired Legacy Standalone CLI Probe Sources and Diagnostic Script (`5` files removed, `-4,529` lines)**:
   - Removed `apps/macos-native/Sources/NativePlaybackProbe/main.m` (`2,918` lines).
   - Removed `apps/macos-native/Sources/NativePlayerSeekProbe/main.swift` (`854` lines).
   - Removed `apps/macos-native/Sources/ASSRenderingProbe/main.m` (`135` lines).
   - Removed `apps/macos-native/Sources/PlaybackSyncProbe/main.swift` (`451` lines).
   - Removed `scripts/playback_sync_diagnostics.sh` (`171` lines).

2. **Updated Swift Package Manifest (`apps/macos-native/Package.swift`, `-55` lines)**:
   - Removed `.executable` products and `.executableTarget` definitions for `NativePlaybackProbe`, `NativePlayerSeekProbe`, `ASSRenderingProbe`, and `PlaybackSyncProbe`.
   - Preserved `CueSeeker` (`CueSeekerApp`), `SearchBench`, all library targets (`CSMBClient`, `CueSeekerCore`, `CNativePlayback`, `CASSRendering`, `CueSeekerPlayback`), and all test targets (`CueSeekerCoreTests`, `CueSeekerPlaybackTests`, `CueSeekerAppTests`, `CASSRenderingTests`) untouched.

3. **Out-of-Scope Observation**:
   - `scripts/playback_sync_local_diagnostics.sh` was left untouched to stay strictly within the Step 1 explicit file list; it is an unreferenced local wrapper that invoked `scripts/playback_sync_diagnostics.sh`.

## Verification

- **Package & test target build**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`Build complete! (0.33s)`).
- **Search benchmark and main app product builds**:
  - Command: `swift build --package-path apps/macos-native --product SearchBench`
  - Result: exited `0` (`Build of product 'SearchBench' complete! (0.26s)`).
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`Build of product 'CueSeeker' complete! (0.17s)`).
- **Targeted headless pure-logic tests (after final package/source changes)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "CASSRenderingProbeTests|SearchQueryPlannerTests"`
  - Result: `CASSRenderingProbeTests` executed `12` tests with `0` failures (`0.038s`), and `SearchQueryPlannerTests` executed `7` tests with `0` failures (`0.002s`), with zero window popups.
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-retire-legacy-standalone-playback-and-ass-cli-probes.md`
  - Result: verified cleanly with exit code `0`.

## Outcome

Step 1 is complete: the four legacy standalone CLI probes and `scripts/playback_sync_diagnostics.sh` are removed, `apps/macos-native/Package.swift` exposes only `CueSeeker` and `SearchBench` as executables, `CASSRenderingProbeTests` and `SearchQueryPlannerTests` remain intact and pass, and both `CueSeeker` and `SearchBench` build cleanly.
