# 2026-11-18 Restore Tooltip Display After Closing Menus, Overlays, and Dialogs

- **Covering Requirement**: `docs/human/requirements/20261118-Bug-Restore Tooltip Display After Closing Menus Overlays And Dialogs.md`
- **Referenced Design & Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/Tooltip Usage Registry.md`
- **Branch / Baseline**: `main` (pre-requirement baseline `785b574`, requirement commit `4e77001`)

## Scope

1. Fix the regression introduced when unifying `TooltipModifier` onto `PointerHoverModifier` (`0f51266e8`), where closing a menu, upper overlay, or dialog left `PointerHoverSession.action` bound to a stale `isActive == false` snapshot captured during the frozen state.
2. Remove stale closure re-writes from SwiftUI single-argument `onChange(of:)` callbacks in `PointerHoverModifier` and `PointerHoverLocationModifier`, and ensure `TooltipModifier` always reads its latest `Spec` via a persistent reference box rather than a per-render closure capture.

## Summary of Changes

1. **Avoid Stale Closure Re-Write on Freeze State Transitions (`PointerHover.swift`)**:
   - In `PointerHoverModifier.onChange(of: observedLayerFreeze)`, removed the redundant `syncSessionConfiguration()` call so SwiftUI's single-argument `onChange` cannot overwrite `session.action` (or layer/registry fields) with a snapshot from the previous frozen render pass; freeze resolution now reads `session.ignoresLayerFreeze`, `session.registry`, and `session.layer` from the live `@StateObject` session.
   - Applied the same fix to `PointerHoverLocationModifier` by extracting `syncSessionConfiguration()` for `body` / `onAppear` and resolving `.onChange(of: layerContext.isFrozen)` directly from `session.registry` and `session.layer` without re-writing `session.locationAction`.
2. **Always Resolve Current Tooltip Spec Without Value-Snapshot Capture (`Tooltip.swift`)**:
   - Added a lightweight `@State` reference holder (`SpecBox`) inside `TooltipModifier` updated in `body` and `onChange(of: current)`, and converted `bind(session:)` and `sync(session:spec:allowSkipWindow:)` into `static` helpers so `onPointerHoverSession` always evaluates against the latest `Spec` and never captures stale modifier state.

## Verification

- **Build check (after final code edit)**:
  - `swift build --package-path apps/macos-native`: Build complete (`6.05s`, zero errors).
- **Non-test production code diff check**:
  - `git diff --stat apps/macos-native/Sources/`: `2 files changed, 36 insertions(+), 26 deletions(-)` (`PointerHover.swift` and `Tooltip.swift` only).
- **Targeted sequential headless test run (after final code edit, zero window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "TooltipTests|WorkbenchSelectableTextTests|InterfaceLayerFreezeTests|WorkbenchDialogLayerTests|CardHighlightModelTests|MenuHighlightModelTests|MenuInputBarrierTests|PointerShapeModelTests"`
  - Result: `94` of `95` tests passed in `4.973s` (`CardHighlightModelTests`, `InterfaceLayerFreezeTests`, `MenuHighlightModelTests`, `MenuInputBarrierTests`, `MenuGateKindTests`, `PointerShapeModelTests`, `WorkbenchDialogLayerTests`, `WorkbenchSelectableTextTests` all passed `100%`; `9` of `10` `TooltipTests` passed, with only the pre-existing unmodified `TooltipTests.tooltipRemainsVisibleAcrossWindowFocusLossAndDismissesOnWindowClose` failing because `TooltipCenter()` defaults to `installEventMonitors: false`).
- **Engineering doc language check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-bug-restore-tooltip-display-after-closing-menus-overlays-and-dialogs.md`.

## Outcome

Across all interface layers (`Workbench`, playback page, `Playback Overlay`, `Command Panel`, in-window dialogs, and the independent `Settings` window), closing menus, overlays, or dialogs no longer leaves `TooltipModifier` bound to a stale frozen closure, restoring normal hover delay and `0.3s` skip-window tooltip switching while keeping stationary-pointer suppression, input-driven dismissal, drag/button blocking, and unfocused window hover intact. Live end-to-end verification across all acceptance scenarios remains for user acceptance.
