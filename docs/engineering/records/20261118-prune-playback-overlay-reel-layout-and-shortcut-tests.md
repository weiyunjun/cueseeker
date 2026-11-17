# 2026-11-18 Step 4 Pruning of Playback Overlay, Subtitle Reel, Collage Preview, and Shortcut Routing UI Simulation Tests

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Simulated UI Window And Interaction Test Suite Pruning.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-Step-4 commit `21ab321`, requirement commit `2d5a8bc`)

## Scope

Execute Step 4 (P3) of the test-suite pruning requirement across the 16 targeted test files under `apps/macos-native/Tests/CueSeekerAppTests/`: remove pure playback-reel window hosting, `NSEvent` injection, scrollbar/scrubber thumbnail presentation, and layout/color/pixel-centering simulation suites, strip view hosting, `ForTesting` probes, accessibility focus-ring traversal, mock `MenuGate` clients, and controller repeat-routing UI permutations from the mixed suites, and retain deterministic pure-logic tests for clipboard payload rules, overlay session/cancellation lifecycle, Search/Excerpt shared projections, collage preview async generation, media-grid math, shortcut keymap/conflict rules, and controller thumbstick/repeat state machines. Production source files under `apps/macos-native/Sources/`, all unrelated test files, `docs/human/`, and the `--skip` lists in `docs/engineering/` remained untouched.

## Summary of Changes

1. **Whole-File Removals (3 files, `-2,360` lines)**:
   - `PlaybackReelCopyAndCommandPanelRoutingTests.swift` (`-925` lines): removed `CueSeekerWindow` / `CueSeekerHostingView` / `PlaybackSubtitleFocusReelContainerView` / `WorkbenchSelectableTextNSView` mounting, `RunLoop` polling, synthetic mouse/keyboard `NSEvent` injection, occlusion copy routing, and `ForTesting` reel selection probes.
   - `PlaybackProgressScrubberThumbnailTests.swift` (`-472` lines): removed progress-thumbnail visual metric tokens, window-edge clamping layout, scrubber hover hit-area UI state, and `NSHostingView` / `PointerHoverProbeView` / `RunLoop` frozen-hover simulation tests.
   - `PlaybackCueResultLayoutTests.swift` (`-963` lines): removed visual metric tokens, light/dark color hex/alpha tokens, checkbox `NSColor`/`NSImage` checks, pixel line-stacking and 3pt-gap checks, UTF-16 drag-selection rect checks, metadata layout rects, and `PlaybackVirtualReelContainerView` + `ForTesting` probe checks (`PlaybackCueMetadata.ordinalText` and time-range data remain covered in `PlaybackPlaylistSourceTests.swift`).

2. **Pruned Headless Core Suites (13 files, `+444` / `-6,153` diff lines across these 13 files, net `-5,709` file lines)**:
   - `PlaybackSubtitleFocusLayoutTests.swift` (`3,570` -> `108` lines, net `-3,462`): removed `AppKit`/`SwiftUI`, all `PlaybackSubtitleFocusReelContainerView` / `NSWindow` / `NSHostingView` / `ImageRenderer` / `NSAppearance` / `NSEvent` / `ForTesting` / `UIInvalidationProbe` tests, visual metric tokens, timeline pixel-alignment checks, wheel-gesture state checks, scrollbar thumb geometry, and animation-curve checks; wrapped the 2 pure data-formatting tests (`playbackCueFooterFormatsCompleteAndPreviewLimitedCounts` and `playbackCurrentUsesDedicatedCuePathWithSharedPlainMetadata`) under `@Suite struct PlaybackSubtitleFocusLayoutTests`.
   - `PlaybackSubtitleFocusKeyboardActionTests.swift` (`2,275` -> `1,285` lines, net `-990`): removed `Carbon.HIToolbox`/`SwiftUI`, all 18 accessibility focus-ring (`Tab`/`Shift+Tab`/shoulders), controller timer-repeat (`GameControllerInputMonitor`), `PlaybackCueResultLayout` preview, card-grid arrow/scroll-anchor, and redundant UI shortcut-routing/menu-open permutation tests; expanded `subtitleFocusClipboardWritesPlainMarkdownCueLinkOnly` to cover CRLF/CR/Unicode line breaks, Markdown backslash escapes, and `Cue #42` empty-label fallback directly on `CueClipboard.copyDeepLink`, and grouped the 19 pure clipboard, `subtitleFocusDefaultCueText` fallback, overlay cue action (`C`/`X`/`S`/`Enter`), deferred-action settlement, Command Panel Search projection, and session-destruction tests under `@Suite(.serialized) struct PlaybackSubtitleFocusKeyboardActionTests`.
   - `PlaybackPlaylistReelAdapterTests.swift` (`538` -> `105` lines, net `-433`): removed `AppKit`/`NSApplication.shared`, `PlaybackVirtualReelContainerView` scrollbar-drag simulation, `CueSeekerMainWindow` non-text drag simulation, `NSBitmapImageRep` fade-frame drawing checks, and all `ForTesting` measurement/preparation probes; kept `playbackPlaylistReelAdapterUsesResidentDatasetImmediately`, `playbackPlaylistReelAdapterInvalidationPreservesItsSessionWindow`, and pure `setShowsCueGroup` revision/idempotency verification (`playbackPlaylistReelAdapterCueGroupToggleAdvancesRevisionWithoutChangingDataset`) under `@Suite @MainActor struct PlaybackPlaylistReelAdapterTests`.
   - `PlaybackMediaSelectionTests.swift` (`410` -> `240` lines, net `-170`): removed `AppKit`/`SwiftUI`, both `NSHostingView` + `NSWindow` + `NSScrollView` scroll-bridge tests, and `playbackMediaHoverAndRightClickDoNotMoveSelectionOrScroll` (`AppCursorVisibility.resetForTesting()` + card hover highlight simulation); grouped the 5 pure selection, adaptive-grid, 4-direction index math (`targetIndex`), and scroll-offset math (`targetScrollOffsetY`) tests under `@Suite @MainActor struct PlaybackMediaSelectionTests`.
   - `PlaybackCollagePreviewTests.swift` (`1,136` -> `894` lines, net `-242`): removed `AppKit`/`SwiftUI`, `playbackCollagePreviewPublicationStaysInsidePreviewBranch` (`NSHostingView` + `UIInvalidationProbe`), and the 3 `PlaybackCollagePreviewScrollContainerView` pointer-hover/click/`ForTesting` tests (`playbackCollagePreviewHoverEnlargesOnlyOnRealPointerMovement`, `playbackCollagePreviewClickJumpsToTheStripReleasedOn`, `playbackCollagePreviewUsesEqualColumnsAndTableScrollbar`); grouped the 10 pure `PlaybackCollagePreviewStore`, `PlaybackSubtitleFocusSessionStore` collage-action, and `PlaybackCollagePerformanceLogger` tests under `@Suite @MainActor struct PlaybackCollagePreviewTests`.
   - `PlaybackNormalShortcutTests.swift` (`538` -> `263` lines, net `-275`): removed all 5 mock `MenuGate.Client` menu-swallowing/freeze simulation tests (`openSpeedMenuOwnsArrowKeysInsteadOfVolume`, `openSelectedTextMenuOwnsArrowKeysInsteadOfVolume`, `openingCommandPanelFreezesTheMenusUnderneathIt`, `openSpeedMenuSpendsEveryKeyItDoesNotTake`, `openOverlayMenuSpendsTabAndTheFooterShortcuts`) and their `MenuGate` test helpers; grouped the 11 pure normal-playback shortcut dispatch, conflict suppression, rebinding vs. controller default, scrubbing gate, feedback copy, and Command Panel wheel-gate tests under `@Suite(.serialized) @MainActor struct PlaybackNormalShortcutTests`.
   - `PlaybackShortcutKeymapTests.swift` (`332` -> `271` lines, net `-61`): removed `shortcutFieldRightAlignsKeycapsAndUsesBorderlessHoverAndRecordingChrome` (`PlaybackShortcutField` SwiftUI view alignment/color/chrome assertions); grouped the 9 pure keymap mapping, conflict detection, key-recording exclusion, keycaps mapping, localization title, and `PlaybackShortcutStore` persistence tests under `@Suite struct PlaybackShortcutKeymapTests`.
   - `PlaybackLibraryOverlayTests.swift` (`467` -> `419` lines, net `-48`): removed `SwiftUI` import and `playbackPageProvidesPointerVisibilityToLibraryPlaylist` (`NSHostingView` + `NSWindow` + `Task.sleep`); grouped the 8 pure `PlaybackLibrarySessionStore` and `AppCoordinator` library-playlist session tests under `@Suite @MainActor struct PlaybackLibraryOverlayTests`.
   - `PlaybackSubtitleFocusSessionStoreTests.swift` (`927` -> `887` lines, net `-40`): removed `SwiftUI` import and `subtitleFocusOverlayCommitsKeyboardTargetQueuedBeforeMount` (`NSHostingView` + `RunLoop`); grouped the 26 pure `PlaybackSubtitleFocusSessionStore` and `PlaybackStore` lifecycle/batch/deferred-action tests under `@Suite @MainActor struct PlaybackSubtitleFocusSessionStoreTests` while keeping top-level `publishPlaybackOverlayInitialTestSnapshot` for `PlaybackLibraryOverlayTests.swift`.
   - `PlaybackSearchOverlayTests.swift` (`447` -> `450` lines, `+3`): verified zero views/windows/`NSEvent`/`ForTesting` dependencies and grouped all 6 shared `SearchStore` projection, facet filter, sort order, and Workbench sync tests under `@Suite struct PlaybackSearchOverlayTests`.
   - `PlaybackExcerptOverlayTests.swift` (`180` -> `183` lines, `+3`): verified zero views/windows/`NSEvent`/`ForTesting` dependencies and grouped both shared `ExcerptStore` live query and facet projection tests under `@Suite @MainActor struct PlaybackExcerptOverlayTests`.
   - `PlaybackMultiModuleOverlayIntegrationTests.swift` (`452` -> `455` lines, `+3`): verified zero views/windows/`NSEvent`/`ForTesting` dependencies and grouped both multi-module session preservation and cancellation tests under `@Suite @MainActor struct PlaybackMultiModuleOverlayIntegrationTests`.
   - `ControllerInputTests.swift` (`117` -> `120` lines, `+3`): verified zero views/windows/`NSEvent` dependencies, kept top-level `runControllerRepeatTimers` intact, and grouped all 4 thumbstick deadzone (`0.65`/`0.35`) and `GameControllerInputMonitor` repeat state-machine tests under `@Suite struct ControllerInputTests`.

## Verification

- **Headless full test-target build (after final test edit)**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: `Build complete! (20.12s)` with exit code `0` and zero warnings or errors in the 13 retained Step 4 files.
- **Sequential targeted headless pure-logic test execution (after final test edit, zero windows)**:
  - Executed `swift test --package-path apps/macos-native --no-parallel --filter <Suite>` individually for all 13 retained Step 4 suites (`107` of `107` tests passed):
    - `PlaybackPlaylistReelAdapterTests`: `3` of `3` passed (`0.055s`)
    - `PlaybackLibraryOverlayTests`: `8` of `8` passed (`0.175s`)
    - `PlaybackMediaSelectionTests`: `5` of `5` passed (`0.047s`)
    - `PlaybackSubtitleFocusLayoutTests`: `2` of `2` passed (`0.040s`)
    - `PlaybackSubtitleFocusKeyboardActionTests`: `19` of `19` passed (`1.226s`)
    - `PlaybackSubtitleFocusSessionStoreTests`: `26` of `26` passed (`0.072s`)
    - `PlaybackSearchOverlayTests`: `6` of `6` passed (`0.122s`)
    - `PlaybackExcerptOverlayTests`: `2` of `2` passed (`0.103s`)
    - `PlaybackMultiModuleOverlayIntegrationTests`: `2` of `2` passed (`0.094s`)
    - `PlaybackCollagePreviewTests`: `10` of `10` passed (`0.053s`)
    - `PlaybackNormalShortcutTests`: `11` of `11` passed (`0.178s`)
    - `PlaybackShortcutKeymapTests`: `9` of `9` passed (`0.056s`)
    - `ControllerInputTests`: `4` of `4` passed (`0.160s`)
  - Related core pure-logic check (`CueDeepLinkTests|SubtitleCollageTests|SubtitleFocusTests`): `20` of `20` passed (`CueDeepLinkTests`: `2/2`, `SubtitleCollageTests`: `8/8`, `SubtitleFocusTests`: `10/10`); running broader unfiltered playback suites also surfaced 4 pre-existing unrelated failures in untouched files (`PlaybackPlaylistSourceTests.swift` lines `290`, `397`, `459` and `PlaybackReturnContextTests.swift` line `63`).
- **Engineering doc language check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-prune-playback-overlay-reel-layout-and-shortcut-tests.md`.
- **Scope check**:
  - `git diff HEAD -- apps/macos-native/Sources/ docs/human/` returned `0` lines; only the 16 Step 4 test files (`444` insertions, `8,513` deletions across `13,749` -> `5,680` lines, net `-8,069` lines) and this implementation record were changed.

## Outcome

All Step 4 (P3) playback overlay, subtitle reel, scrubber thumbnail, collage preview view, `MenuGate` mock, accessibility focus-ring, and `NSEvent` UI simulation tests are removed or pruned down to deterministic headless pure-logic, session, data-projection, clipboard, collage-store, keymap, and controller state tests, and both the full test-target build and all 13 targeted Step 4 suites pass silently with zero window popups.
