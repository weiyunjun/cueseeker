# 2026-11-18 Step 5 Pruning of Playback Telemetry, Style Rendering, and Layer-Sync Simulation Tests

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Simulated UI Window And Interaction Test Suite Pruning.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-Step-5 commit `5bfa9e2`, requirement commit `2d5a8bc`)

## Scope

Execute Step 5 (P4) of the test-suite pruning requirement across the 5 targeted test files under `apps/macos-native/Tests/CueSeekerPlaybackTests/` and complete final testing-rule alignment in `docs/engineering/06_testing_rules.md`. Production source files under `apps/macos-native/Sources/`, the remaining 6 core media/cover/screenshot files in `CueSeekerPlaybackTests`, `CueSeekerCoreTests`, `CueSeekerAppTests`, `CASSRenderingTests`, `DebugE2EControllerTests`, and `docs/human/` remained untouched.

## Summary of Changes

1. **Whole-File Removal (1 file, `-1,014` lines)**:
   - `PlaybackSubtitleFirstFrameTelemetryTests.swift` (`-1,014` lines): removed all 9 subtitle first-frame telemetry latency, lag-warning threshold escalation, `AppLogLevel` release gating, and artificial-load-delay timeout monitoring tests along with `TelemetryRecorder`.

2. **Pruned Headless Core Media and Pure-Logic Suites (3 files modified, 1 file verified unchanged; `+166` / `-2,530` diff lines, net `-2,364` file lines across these 4 files)**:
   - `SRTSubtitleStyleRenderingTests.swift` (`512` -> `24` lines, net `-488`): removed `AppKit`, `CoreText`, `CueSeekerCore`, all 11 SRT visual line-height, margin alignment/centering, collision spacing, synthetic italic/bold/underline, outline/shadow/blur `CGImage` pixel rendering, and balanced line-wrapping/letter-spacing tests plus pixel-inspection helpers; kept `@Suite struct SRTSubtitleStyleRenderingTests` with `srtStyleRoundTripsThroughJSONAndMapsLegacyOpaqueBoxToBackgroundBox` verifying pure `Codable` JSON round-trip and legacy `"opaqueBox"` -> `.backgroundBox` decoding compatibility (`1` test).
   - `PlaybackRequestTests.swift` (`1,391` -> `868` lines, net `-523`): replaced `AppKit` with `CoreGraphics`, removed all 8 `PlaybackRenderContainerView`, `SRTSubtitleOverlayView`, and `SourceFaithfulASSSubtitleOverlayView` subview/layer mounting and `ForTesting` load/layout/resize/worker-identity probe tests, removed `srtRendererScalesAndStacksWithoutExtraCueGap`, `srtRendererMeasuresOptInRealFilePerformance`, and unused helpers (`minimalASSPlaybackScript`, `playbackTestCueGroup`, `elapsedMilliseconds`), restored the missing `@Test` attribute on `playbackSubtitleTimeWindowDetectsOverlappingCues`, and grouped all `33` retained pure-logic tests under `@Suite struct PlaybackRequestTests` covering `PlaybackDecodeMode` raw values, `SourceFaithfulASSSubtitleLayout` coordinate transforms, `ASSFontAlias*` resolution/rewriting/intent/environment cache rules, `PlaybackRequest` validation and window clamping, `PlaybackSubtitleRenderTimeGate`, `PlaybackSubtitleTrack` cue queries, `SRTSubtitleRenderer` cancellation, and `PlaybackPlayer` decode-mode/speed clamping.
   - `PlaybackVerticalSyncAndIndexedASSTests.swift` (`2,756` -> `1,403` lines, net `-1,353`): converted `extension PlaybackSubtitleFirstFrameTelemetryTests` to `@Suite(.serialized) struct PlaybackVerticalSyncAndIndexedASSTests`, removed all 7 tests using `artificialLoadDelaySecondsForTesting` / `artificialRenderDelaySecondsForTesting` / `hasDisplayedSubtitleImageForTesting` / `hasPendingManualSubtitleSwitchForTesting` / overlay `ForTesting` render-completion and layer-clear counters (`firstFrameVerticalSyncPresentsVideoAndSubtitleTogetherAndHoldsPreviousSubtitleAcrossTransitions`, `playingManualSubtitleSwitchWithAnimatedASSPresentsWithoutStarvationOrBlankFlashAndKeepsOldFormatLive`, `crossResolutionNewVideoOpenAvoidsStalePreviousVideoSizeAndResizesASSSessionInPlace`, and the 4 `animatedASSSubtitleOverlay*` / `e2ePlaybackPlayer*` micro-offset telemetry tests), removed `MicroOffsetTelemetrySpy` and `PlaybackSubtitleFirstFrameTelemetry.resetForTesting()` cleanup calls, pruned `directSubtitleReadFailureReleasesImmediatelyWithErrorWhilePostVideoReadyTimeoutReleasesSilentlyAndRecovers` down to `directSubtitleReadFailureReportsErrorWithoutBlockingVideoCommit` (verifying missing ASS, `chmod 000` unreadable SRT, and corrupt UTF-16BE ASS error reporting without blocking video presentation), and retained all `8` core silent (`player.setVolume(0)`) media/ASS-indexing/font-warmup tests covering `2ms` Repeat timestamp alignment without backward stepping, large ASS time-window partial slicing, memory index reuse, modification invalidation fallback, remote WebDAV cached slicing, strictly zero DB writes during playback, single-flight font warmup deduplication, non-default SSA/ASS `[Events] Format:` column order across windows, rapid consecutive episode opens, empty `[Fonts]` vs. embedded `[Fonts]` pool isolation, and font-environment invalidation pool rebuild.
   - `NativePlaybackPresentationTransitionTests.swift` (`516` lines, unchanged): verified all `4` tests set `player.volume = 0` with zero duplication and zero window/UI dependencies, covering generation-gated frame retention across resolutions, rapid-seek generation supersession, `2ms` alignment with IEEE-754 timestamp roundtrips, and `24000/1001` fps Matroska open/seek alignment.

3. **Engineering Testing Rules Final Alignment (`docs/engineering/06_testing_rules.md`, `+10` / `-6` lines)**:
   - Updated Section 18 (`Source-faithful ASS Rendering Pipeline Coverage`) to specify that single-path ASS playback routing is verified via pure-logic source/settings tests and manual end-to-end acceptance rather than overlay view-mounting tests.
   - Updated Section 19 (`Cue-Centric Table And Playback Multi-Module Overlay Coverage`) to remove the obsolete mandate requiring probe tests with view-layer measurement, draw, owner-update, and anchor-correction counters, aligning it with pure-logic anchor/height-cache unit tests and human end-to-end acceptance (using default-off diagnostic probes only when investigating regressions).

## Five-Step Requirement Completion Summary

Across Steps 1–5 (`2d5a8bc` through this commit) under `docs/human/requirements/20261118-Engineering-Simulated UI Window And Interaction Test Suite Pruning.md`:

- **Total test files inspected**: `76` files (`44` whole files removed via `git rm`, `30` files pruned and grouped into headless pure-logic/media suites, `2` files verified pure/unchanged).
- **Net test code reduction (Steps 1–5)**: `74` modified or deleted test files with `1,885` insertions and `40,786` deletions (`-38,901` net test lines).
- **Engineering rule sync**: removed retired window-popping suites from `--skip` lists in `docs/engineering/02_git_workflow.md` and `docs/engineering/06_testing_rules.md` (leaving only `DebugE2EControllerTests`) and aligned Section 18–19 testing expectations with pure-logic unit boundaries and manual E2E acceptance.

## Verification

- **Headless full test-target build (after final test edit)**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: `Build complete! (7.11s)` with exit code `0` and zero warnings in any retained Swift test files.
- **Full `CueSeekerPlaybackTests` silent headless execution (after final test edit)**:
  - Command: `swift test --package-path apps/macos-native --filter CueSeekerPlaybackTests`
  - Result: `100` of `100` tests passed in `9.515s` with zero windows and zero audible output.
- **Sequential Step 5 retained-suite check (after final test edit)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "SRTSubtitleStyleRenderingTests|PlaybackRequestTests|PlaybackVerticalSyncAndIndexedASSTests|NativePlaybackPresentationTransitionTests"`
  - Result: `46` of `46` tests passed in `10.347s` (`NativePlaybackPresentationTransitionTests`: `4/4`, `PlaybackRequestTests`: `33/33`, `PlaybackVerticalSyncAndIndexedASSTests`: `8/8`, `SRTSubtitleStyleRenderingTests`: `1/1`).
- **Core regression check (`CueSeekerCoreTests`)**:
  - Command 1: `swift test --package-path apps/macos-native --no-parallel --filter "ASSEventOffsetIndexTests|ASSParserTests|SRTParserTests|PlaybackSubtitleDatabaseTests|SubtitleIndexerTests"` -> `73` of `73` tests passed in `1.601s`.
  - Command 2: `swift test --package-path apps/macos-native --no-parallel --filter "SearchDatabaseTests|ExcerptDatabaseTests|SubtitleTextDecoderTests|CueDeepLinkTests|VideoMatcherTests"` -> `95` of `95` tests passed in `1.367s`.
  - Full `CueSeekerCoreTests` run (`--filter CueSeekerCoreTests`): `425` of `426` passed in `5.842s`, with `1` pre-existing unrelated failure at `CueFacetCountCacheTests.swift:174` (`watchStateChangesUpdateOnlyWatchFacetCounts`).
- **Engineering doc language check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/06_testing_rules.md docs/engineering/records/20261118-prune-playback-telemetry-style-rendering-and-layer-sync-tests.md`.
- **Scope check**:
  - `git status --short` and `git diff --stat HEAD -- apps/macos-native/Sources/ apps/macos-native/Tests/CueSeekerCoreTests/ apps/macos-native/Tests/CASSRenderingTests/ apps/macos-native/Tests/CueSeekerAppTests/ docs/human/` confirm zero unintended changes outside the Step 5 scope; Step 5 test files changed by `+166` / `-3,544` lines (net `-3,378` lines across `6,189` -> `2,811` lines).

## Outcome

Step 5 (P4) and the five-step UI/interaction simulation test pruning effort are complete: telemetry, visual SRT pixel-rendering, view/CALayer mounting, and artificial-delay layer-sync tests are pruned, core media timeline, ASS indexed partial-loading, font warmup, and `2ms` seek alignment coverage remains intact and passes silently, `docs/engineering/06_testing_rules.md` is aligned, and all targeted verification checks pass.
