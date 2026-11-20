# Unified Topbar Step 1: Playback Topbar Height, Overlay Topbar Token, and Task Badge States

- **Covering Requirement**: `docs/human/requirements/20261120-UI-Unified Topbar Sidebar Slide Animation And Overlay Right Click Shielding.md` (Step 1 of 4)
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Tokens.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Components - Domain.md`, `docs/human/design/ui/UI Layouts - Playback.md`
- **Branch / Baseline**: `main` (baseline `f976828`, standalone requirement commit `8473082`)

## Outcome Summary

Completed Step 1 of 4 for the shared unified-topbar requirement without modifying Workbench topbar metrics, sidebar slide animations, card right-click shielding, `Settings`, or `docs/human/design/` files. Unified the playback and `Playback Overlay` topbar height token to `45px` aligned with the native window-controls band, introduced the layered `--color-playback-overlay-topbar-bg` token for `PlaybackOverlayTopBar`, and extended `WorkbenchIconButton`, `TaskEntryButton`, and `TopbarAppEntries` with optional tri-state `TaskCountBadge` hover/pressed background parameters wired in `PlaybackOverlayTopBar`. No new standalone modules, abstractions, or test backdoors were introduced.

### Implementation Steps

1. **Unified Playback & Overlay Topbar Height (`WorkbenchControlMetrics.swift`, `PlaybackTheme.swift`)**:
   - Updated `WorkbenchControlMetrics.redesignAppTopbarHeight` from `54` to `45` (matching `redesignWindowControlsBandHeight`), aligning the Player topbar (`L-07.1`), `Playback Overlay` topbar (`L-08.2`), `PlaybackVideoStage` tap rect (`PlaybackChromeMetrics.stageTapInteractiveRect`), `PlaybackPageView` error/feedback top inset, and `PlaybackChromeMoreMenu.bounds(stageSize:buttonFrame:)`.
   - Updated the `stageTapInteractiveRect` doc comment in `PlaybackTheme.swift` from `54px` to `45px`.
   - Left `WorkbenchControlMetrics.redesignWorkbenchTopbarHeight` and Workbench layout files untouched for Step 2.

2. **`Playback Overlay` Topbar Surface Token (`PlaybackTheme.swift`, `PlaybackSubtitleFocusOverlay.swift`)**:
   - Added `PlaybackTheme.overlayTopbarBackground` and `PlaybackTheme.overlayTopbarBackgroundNative` (`--color-playback-overlay-topbar-bg`: Light `#E8E9EC`, Dark `#0C0C0D`) using `subtitleFocusDynamicColor(light:dark:)`.
   - Updated `PlaybackOverlayTopBar` in `PlaybackSubtitleFocusOverlay.swift` from `PlaybackTheme.subtitleFocusOverlayBackground` to `PlaybackTheme.overlayTopbarBackground` while keeping the content region on `PlaybackTheme.subtitleFocusOverlayBackground` and preserving `PlaybackCommandPanel` presentation layering.

3. **Tri-State `TaskCountBadge` Linkage (`WorkbenchControls.swift`, `TaskEntryButton.swift`, `TopbarAppEntries.swift`, `PlaybackSubtitleFocusOverlay.swift`)**:
   - Added optional `countHoverBackground: Color? = nil` and `countPressedBackground: Color? = nil` parameters to `WorkbenchIconButton`, `TaskEntryButton`, and `TopbarAppEntries`, defaulting to `nil` so `WorkbenchButton` filter controls and `LiquidGlassVideoTopBar` preserve their existing static badge behavior.
   - Updated `WorkbenchIconButton` to compute `resolvedCountBackgroundColor` dynamically across `!isEnabled` (`countBackground.opacity(0.35)`), `isPressed` (`countPressedBackground ?? countBackground`), `isOpen || isHovered` (`countHoverBackground ?? countBackground`), and default (`countBackground`).
   - Wired `WorkbenchRedesignColors.overlaySurfaceKeycapBg`, `WorkbenchRedesignColors.overlaySurfaceKeycapHoverBg`, and `WorkbenchRedesignColors.overlaySurfaceKeycapPressedBg` into `TopbarAppEntries` inside `PlaybackOverlayTopBar`.

## Verification

- `swift build --package-path apps/macos-native`: passed (`Build complete! (13.68s)`).
- `swift test --package-path apps/macos-native --no-parallel --filter "PlaybackSubtitleFocusLayoutTests|PlaybackPresentationTransitionTests|PlaybackReturnContextTests|TaskQueueStoreTests"`: 50 of 51 tests passed (`PlaybackSubtitleFocusLayoutTests`: 3 passed; `PlaybackPresentationTransitionTests`: 9 passed; `TaskQueueStoreTests`: 37 passed; `PlaybackReturnContextTests`: 1 passed, 1 pre-existing failure).
  - Observed pre-existing failure in `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench()` (`PlaybackReturnContextTests.swift:63`): expects `app.workbenchLayout.route.history == [.search, .recent]`, while fresh `WorkbenchLayoutState` instances default their initial route to `.file` (`[.file, .recent]`) since commit `a5124244`. Left `PlaybackReturnContextTests.swift` untouched per Step 1 boundaries and testing rules.
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-ui-unified-topbar-step1-playback-topbar-and-task-badge-states.md`: passed.
