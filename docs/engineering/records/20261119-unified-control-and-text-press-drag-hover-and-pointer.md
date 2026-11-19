# 2026-11-19 Unified Control and Text Press Drag Hover and Pointer

- **Covering Requirement**: `docs/human/requirements/20261119-UI-Unified Control And Text Press Drag Hover And Pointer.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Index.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Text Selection Rules.md`
- **Branch / Baseline**: `main` (Step 1 commit `095ad48`, requirement commit `7a4e4e5`)

## Outcome Summary

Unified press-and-drag hover, `Pressed` feedback, clickable-link interaction, and pointer shape behavior across normal interactive controls, four underlined page links, and text drag selection in both the Main Window and the independent Settings Window (`Step 2 of 4`), leaving excluded popup menus, three custom-drawn surfaces, non-drag hover suppression, and `docs/human/` intact. Net production change across `14` Swift files is `+503` lines (`672` insertions, `169` deletions), keeping `PointerHover.swift` at `+259` net lines and `CueSeekerMainWindow.swift` at `+27` net lines.

### Implementation Steps

1. **Press-Session Tracking & Unified Filtering (`PointerHover.swift`, `Tooltip.swift`)**:
   - Added `PointerHoverPressState` and per-window `WindowPressContext` on `PointerHoverSession` (`beginPress`, `handleWindowMouseDragged`, `markTextSelectionActivated`, `endPressIfNeeded`, `resolvePressFilteredValue`, and shared `deliverEvaluatedHover` helper), recording pressed button masks, secondary-button full hover blocking, visible/non-occluded/non-frozen/non-tooltip origin session IDs, text-selection activation eviction, nested card-hand suppression, and originating `PointerShapeProviding` / editable text targets.
   - Added focus/close resign observers (`didResignActiveNotification`, `didResignKeyNotification`, `willCloseNotification`) in `PointerHoverScrollState` that finish hover/pressed cleanup only when a window has an active press, preserving exposed window hover and tooltips when switching windows or apps without holding mouse buttons.
   - Marked Tooltip hover sessions via `isTooltip: true` (`Tooltip.swift` and `WorkbenchSelectableTextNSView` truncation tooltips) so tooltips neither join origin press sets nor clear `suppressedTargetID` during stationary clicks.
   - Kept `tracksLocation` sessions (`PlaybackProgressScrubber`) active when originating from the scrubber and suppressed during unrelated drags.

2. **Shared Window Press/Drag Forwarding & Release Sync (`CueSeekerMainWindow.swift`)**:
   - Updated `CueSeekerWindow` (`sendEvent`, `nextEvent`, and `trackEvents`) to begin/sync mouse presses, forward drags into `PointerHoverScrollState.notePointerMoved(atScreenLocation: NSEvent.mouseLocation)` and `PointerHoverSession.handleWindowMouseDragged`, synchronize main-window and Settings-window press cursors cleanly, and settle releases via a single `finishMouseButtonReleaseIfNeeded()` path without unlocking stationary post-action hover suppression.

3. **Single-Owner Pointer Shape Coordination & Text Selection (`AppPointerShape.swift`, `PlaybackSubtitleFocusReelDocumentView.swift`, `WorkbenchStaticTextSelectionCoordinator.swift`)**:
   - Kept `AppPointerShape` strictly scoped to the Main Window via `manages(_:)`, exposed shared `pointerShapeTarget(in:atWindowPoint:)` / `pointerShape(for:atWindowPoint:)` / `isEditableTextTarget(_:)`, included `PlaybackSubtitleFocusReelDocumentView.isActivelyDraggingSelection` in `hasActiveTextDrag`, suppressed card `.grab` hand shapes during active text drags or nested `dots-three` presses, and confined active-press pointer queries to the press origin target.
   - Added active text-drag tracking and focus/unmount cleanup in `PlaybackSubtitleFocusReelDocumentView` plus `PointerHoverSession.markTextSelectionActivated(in:)` notifications and screen-location pointer move updates across `PlaybackSubtitleFocusReelDocumentView` and `WorkbenchStaticTextSelectionCoordinator`.

4. **Hyperlink Semantics & Lightweight Control Adjustments (`WorkbenchSelectableText.swift`, `SettingsAboutCategory.swift`, `HoverEffectModifier.swift`, `WorkbenchControls.swift`, `LibraryCoverViews.swift`, `WorkbenchFileView.swift`, `TaskPanel.swift`, `PlaybackVolumeControl.swift`)**:
   - Prevented `WorkbenchSelectableTextNSView` with `onTap != nil` from initiating direct text selection on press-drag while preserving participation in external static text flows and gating `onTap()` on release inside `tapContainsWindowPoint` / visible clipped `layoutBounds`.
   - Unified the `Settings -> About` `GitHub Repository` text and external-link icon hotspot in `SettingsAboutCategory` with `SettingsLinkHotspotBox` / `SettingsLinkHotspotAnchor` and removed the `2pt` drag cancellation threshold in `SettingsPointerCursorAreaNSView`.
   - Added on-demand `.cueSeekerMousePressEnded` observation while `isPressed` in `PressableButtonStyle`, exposed `onPressChange` on `WorkbenchIconButton` to keep pressed `dots-three` buttons mounted and hit-testable across drag-out/drag-in in `LibraryCoverMoreButton`, `WorkbenchFileCard`, and `TaskPanel`, and decoupled `PlaybackVolumeControl` mute button press tracking from outer `$isHovered` while keeping the slider expanded during `timeline.isDraggingVolume`.

5. **Pure-Logic Unit Tests (`PointerHoverPressStateTests.swift`)**:
   - Added headless unit tests verifying origin filtering, tooltip/frozen handling, secondary-button escalation, text-selection origin eviction on container exit without flash-back, and `PointerShapeModel.pointerMoved(..., overridesHandCards:)`.

## Verification

- `swift build --package-path apps/macos-native`: passed (`0` errors; zero new warnings across modified lines; pre-existing Swift 6 concurrency, duplicate `-rpath`, and backward trailing-closure warnings outside the diff unchanged).
- `swift test --package-path apps/macos-native --no-parallel --filter "PlaybackSubtitleFocusLayoutTests|SubtitleTextLayoutTests|PointerHoverPressStateTests"`: `8` tests passed (`PlaybackSubtitleFocusLayoutTests`: `3`, `PointerHoverPressStateTests`: `3`, `SubtitleTextLayoutTests`: `2`), `0` failures in `0.091s`.
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-unified-control-and-text-press-drag-hover-and-pointer.md`: verified English documentation compliance prior to commit.

## Follow-up Fix: Keep `...` Press Tracking Alive Across Card Exit and Re-Entry (Baseline `b16bfac`)

Fixed the verified Step 2 regression across the `3` targeted production Swift files (`35` insertions, `15` deletions, net `+20` lines) without touching excluded files or `docs/human/`:

1. **Root Cause**:
   - `LibraryCoverMoreButton` (`LibraryCoverViews.swift`), `WorkbenchFileCard` (`WorkbenchFileView.swift`), and `TaskCurrentCard` / `TaskHistoryCard` (`TaskPanel.swift`) previously assigned `isPressingMoreButton = pressed` directly inside `WorkbenchIconButton.onPressChange`. Dragging out of the `...` button inside the card flipped SwiftUI `Button` `isPressed` to `false`, clearing `isPressingMoreButton` early so subsequent exit from the outer card unmounted the button (`LibraryCoverMoreButton`) or disabled hit-testing (`WorkbenchFileCard` / `TaskPanel`), preventing `Pressed` recovery and menu opening upon dragging back in.

2. **Fix Applied**:
   - Updated `onPressChange` in all `4` callsites (`LibraryCoverMoreButton`, `WorkbenchFileCard`, `TaskCurrentCard`, `TaskHistoryCard`) to latch only on press (`if $0 { isPressingMoreButton = true }`).
   - Attached an on-demand conditional `.background` observer (`if isPressingMoreButton`) listening to `.cueSeekerMousePressEnded` plus `.onDisappear { ... }` cleanup so idle cards hold zero notification subscriptions while keeping pressed `...` buttons mounted and hit-testable until `mouseUp` (after `super.sendEvent` dispatches `action()`) or focus/close interruption settles the press.

### Follow-up Verification

- `swift build --package-path apps/macos-native`: passed (`0` errors in `5.44s`; pre-existing Swift 6 concurrency and linker duplicate-rpath warnings outside the diff unchanged).
- `swift test --package-path apps/macos-native --no-parallel --filter "PointerHoverPressStateTests|PlaybackSubtitleFocusLayoutTests|SubtitleTextLayoutTests"`: `8` tests passed (`PointerHoverPressStateTests`: `3`, `PlaybackSubtitleFocusLayoutTests`: `3`, `SubtitleTextLayoutTests`: `2`), `0` failures in `0.173s`.
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-unified-control-and-text-press-drag-hover-and-pointer.md`: verified English documentation compliance prior to commit.
