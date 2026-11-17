# 2026-11-18 Align Tooltip Anchor After Control Position Translation

- **Covering Requirement**: `docs/human/requirements/20261118-Bug-Align Tooltip Anchor After Control Position Translation.md`
- **Referenced Design & Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Components - Domain.md` (`C-08.6`)
  - `docs/human/design/ui/UI Layouts - Workbench.md` (`L-01.1`, `L-01.2`)
- **Branch / Baseline**: `main` (requirement baseline `6e18efc`)

## Scope

1. Keep `Tooltip` anchors synchronized when hovered controls or truncated selectable text translate in window coordinates (including pure-translation layout animations such as toggling the `Sidebar` in the `Workbench` topbar) without introducing parallel anchor-resolution callbacks in `Tooltip.swift` or `WorkbenchSelectableText.swift`.
2. Re-evaluate active pointer hover on position/size changes across all hovered sessions (not only `showsHand`), clearing hover highlights and pending tooltips immediately when a control slides out from under a stationary pointer while preserving the 300ms scroll lock and stationary-pointer suppression rules.
3. Re-evaluate hovered `Cue` state icon tooltips in `SubtitleTableView` when table layout width changes.

## Summary of Changes

1. **Active Hover Window-Rect Sync & Translation Bounds Dispatch (`PointerHover.swift` + `AppPointerShape.swift`)**:
   - Added `activeHoverSessions` tracking, `hasActiveHover`, `lastSyncedWindowRect`, `currentVisibleWindowRect()`, and `scheduleBoundsChangedSyncIfNeeded()` on `PointerHoverSession`, updating `activeHoverSessions` in `syncScrollListener()`, `unregisterScrollListener()`, `handleViewDisappeared()`, and `deinit`.
   - Updated `PointerHoverProbeView` to schedule a coalesced `@MainActor` bounds sync on both `setFrameSize(_:)` and `setFrameOrigin(_:)` changes, guarded strictly by `hasActiveHover` so unhovered controls do not enqueue async tasks during window resizes.
   - Added `PointerHoverSession.syncActiveHoverWindowRectsIfNeeded()` at the start of `AppPointerShape.followPointerOwnership()` (before `isPointerOverOwnWindow()`, covering both the main window and the independent `Settings` window). It returns in `O(1)` when `activeHoverSessions` is empty and, when an active hover session's visible window rect changes, coalesces one `@MainActor` pass that runs `handleProbeBoundsChanged()` (now enabled for all `hasActiveHover` sessions rather than only `showsHand`) followed by `onBoundsChanged?()` when still hovered.
   - Reused `currentVisibleWindowRect()` inside `probeLocalPointIfInside(_:)` to keep visible hit-rect evaluation consistent without duplicating geometry logic.
2. **Table Cue State Indicator Re-evaluation (`SubtitleTableView.swift`)**:
   - In `Coordinator.resizeDocument(preserving:)`, when `(rowMeasurementLayoutChanged || oldSize.width != nextSize.width)` and `hoveredCueStateRow != nil`, reused `reevaluateHoverFromCurrentPointer()` to refresh the tooltip anchor or clear stale state-icon hover.
3. **Pure-Logic Unit Test (`TooltipTests.swift`)**:
   - Added `tooltipCenterActivatesAtUpdatedAnchorAfterTranslationDuringHoverDelay()` to verify that `TooltipCenter.updateAnchor(targetID:anchorRect:)` updates the pending target during the hover delay and activates at the translated anchor coordinates without prematurely showing or resetting.

## Verification

- **Production code diff check**:
  - `git diff --stat apps/macos-native/Sources/`: `3 files changed, 75 insertions(+), 19 deletions(-)` (`AppPointerShape.swift`, `PointerHover.swift`, `SubtitleTableView.swift`; `+56` net lines).
- **Build check (after final `Sources/` edit)**:
  - `swift build --package-path apps/macos-native`: Build complete (`10.44s`, zero errors).
- **Targeted sequential headless test runs (after final edit, zero window popups)**:
  - Command 1: `swift test --package-path apps/macos-native --no-parallel --filter "TooltipTests|WorkbenchSelectableTextTests|InterfaceLayerFreezeTests|WorkbenchDialogLayerTests|CardHighlightModelTests|MenuHighlightModelTests|MenuInputBarrierTests|PointerShapeModelTests"`
    - Result: `95` of `96` tests passed in `5.567s` (`CardHighlightModelTests`, `InterfaceLayerFreezeTests`, `MenuHighlightModelTests`, `MenuInputBarrierTests`, `MenuGateKindTests`, `PointerShapeModelTests`, `WorkbenchDialogLayerTests`, `WorkbenchSelectableTextTests` all passed `100%`; `10` of `11` `TooltipTests` passed, including the new `tooltipCenterActivatesAtUpdatedAnchorAfterTranslationDuringHoverDelay()`, with only the pre-existing unmodified `TooltipTests.tooltipRemainsVisibleAcrossWindowFocusLossAndDismissesOnWindowClose` failing because `TooltipCenter()` defaults to `installEventMonitors: false`).
  - Command 2: `swift test --package-path apps/macos-native --no-parallel --filter "SubtitleTableCueGeometryTests|SubtitleTableRowHeightCacheTests|SubtitleTableTextSelectionStateTests"`
    - Result: `28` of `28` tests passed in `0.060s`.
- **Engineering doc language check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-bug-align-tooltip-anchor-after-control-position-translation.md`.

## Outcome

All controls using `TooltipModifier` (`Tooltip.swift`), truncated selectable text (`WorkbenchSelectableText`), and subtitle table cue-state icons now synchronize their active hover state and `Tooltip` anchors when translating or resizing in either the main window or the `Settings` window, while keeping unhovered layout updates `O(1)` and preserving existing hover delay, skip-window, scroll-lock, and stationary-pointer suppression behavior. End-to-end visual and motion verification across the acceptance scenarios remains for user acceptance.
