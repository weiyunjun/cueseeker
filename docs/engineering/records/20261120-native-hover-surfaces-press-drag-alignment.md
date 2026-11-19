# Native Hover Surfaces Press-Drag Alignment (Step 4)

- **Covering Requirement**: `docs/human/requirements/20261119-UI-Native Hover Surfaces Press Drag Alignment.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Text Selection Rules.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Components - Controls.md`
- **Branch / Baseline**: `main` (Step 3 baseline `6ca8514`, standalone requirement commit `a4358db`)

## Outcome Summary

Aligned press-drag hover, pointer shapes, standard link versus text selection coexistence, `Open`-state anchor tracking, external-press suppression, and focus-loss cleanup across the three native AppKit custom-drawn hover surfaces (`SubtitleTableView`, `TableScrollbarOverlayView`, and `PlaybackCollagePreviewScrollContainerView`) via in-place edits to 7 existing production files without adding standalone protocols, managers, or frameworks, and without modifying `PointerHover.swift`, `MenuGate.swift`, `AppPointerShape.swift`, `CueSeekerMainWindow.swift`, or `docs/human/`. Also isolated global suppression state in `PointerHoverPressStateTests.submenuSafeAreaExitDefersSettleUntilAfterSessionSync()` so all 70 tests across the targeted headless pure-logic suite pass deterministically in the same process.

### Implementation Steps

1. **Subtitle table header `#` checkbox keep-alive, select-mode header press-drag, and external-press blocking (`SubtitleTableMenuAndCheckboxViews.swift`, `SubtitleTableChromeAndHeaderViews.swift`)**:
   - Added `onPressChange: ((Bool) -> Void)? = nil` to `WorkbenchCheckboxButton` backed by a lightweight `WorkbenchCheckboxButtonStyle` forwarding `configuration.isPressed`.
   - Tracked `hasActiveIndexCheckboxPress` and `isSelectModeHeaderPressed` (`hasActivePress`) in `SubtitleVirtualTableHeaderView`: exiting the normal-mode `#` checkbox while pressed clears `isHeaderHovered` and redraws `#` while keeping `indexHeaderHost.isHidden = false`, preserving `indexHeaderHost.rootView`, and toggling `alphaValue` instead of destroying the SwiftUI gesture; dragging back in restores hover and supports release toggle.
   - Added `mouseDragged`, `mouseUp`, `rightMouseDown`, and `otherMouseDown` handling on `SubtitleVirtualTableHeaderView` for select-mode header press-drag tracking and non-menu secondary-button hover cleanup, blocked external/non-left/table-press hover in `updateHoverState`, and skipped `claimTableFirstResponder` on `SubtitleVirtualTableDocumentView.mouseDown` when clicking the `Open`-state row-action anchor.

2. **Subtitle table `Open`-state `...` anchor, nested `PendingRowSelectionTarget` tracking, pointer locking, and text-selection activation (`SubtitleTableCoordinator+Menus.swift`, `SubtitleTableView.swift`, `SubtitleTableCoordinator+SelectionAndInput.swift`)**:
   - Added `isWindowPointInsideRowActionAnchor(_:)` in `SubtitleTableCoordinator+Menus.swift` and wired `isPointerOnAnchorControl` in `openMenuGateSession()`.
   - Replaced `PendingDirectTextAction.play` with `PendingRowSelectionTarget.cueTextLink(row:)` and added `.rowIndexBlank(row:)`, `.cueStateIndicator(row:)`, and `.openMenuRowActionAnchor(row:)`, ensuring direct presses on valid `Cues` text rectangles never create `PendingTextInteraction`, preserve row highlight when moving off the text rectangle within the same row while dropping underline and returning `.arrow`, clear row highlight when exiting the row, restore hierarchically on re-entry, and only jump to playback when released inside the original `Cues` text rectangle.
   - Included unavailable rows in `.selectionModeRow` press-drag tracking without enabling selection, handled `.openMenuRowActionAnchor` before `guard !isMenuOpen` in `handleMouseDown`/`handleMouseUp`, updated `headerPointerShape` and `pointerShape` to lock `.arrow` during non-link/external presses and `.iBeam` on active text selection drag, cleared non-frozen hover on `.cueSeekerMousePressEnded` / secondary-button drags / text-selection activation (`didDrag && selectionHasBegun`, including external projected drag and multi-click drag expansion), and blocked `allowsBodyHoverUpdate()` during active presses.

3. **Custom scrollbar press-drag and focus-loss alignment (`TableScrollbarPrimitive.swift`)**:
   - Guarded `mouseMoved`, `mouseUp`, and `handleFocusNotification` (`recomputeHoveredAxis`) against external active presses (`NSEvent.pressedMouseButtons` and `PointerHoverSession.hasActivePress`), cursor hidden, hover suppression, window ownership, and occlusion.
   - Cleared `hoveredAxis` on non-dragging `mouseDragged`, `rightMouseDown`, and `otherMouseDown`, handled `.cueSeekerMousePressEnded` (`clearsHover == true` cancels drag and clears hover; `clearsHover == false` cancels stale drag), and limited resign/close cleanup strictly to active `draggingAxis != nil` so unfocused exposed scrollbar hover stays intact when no button is held.

4. **`Playback Collage` preview press-drag, cross-window release, and focus-loss alignment (`PlaybackCollagePreview.swift`)**:
   - Passed `layerContext` into `PlaybackCollagePreviewScrollContainerView` for occlusion checking via `isPointOccluded(_:)`, cleared `pressedSegmentIndex` only (keeping frozen hover) when `isInteractionEnabled` becomes `false`, and added `.rightMouseDown` / `.otherMouseDown` handling to the local monitor.
   - Enforced `pressedSegmentIndex` single-group hover tracking and external-press blocking in `pointerMoved` and `focusDidChange`, synced `PointerHoverSession.beginPress` when consuming `.leftMouseDown`, cleared `pressedSegmentIndex` and ended press cleanly on both same-window and cross-window `.leftMouseUp` with immediate post-release hover recalculation (`PointerHoverSession.endPressIfNeeded` and `PointerHoverScrollState.shared.syncAfterMouseButtonReleased`), and observed `.cueSeekerMousePressEnded` plus resign/close notifications guarded by `pressedSegmentIndex != nil`.

5. **Pure-logic test isolation (`PointerHoverPressStateTests.swift`)**:
   - Reset `PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)` around `submenuSafeAreaExitDefersSettleUntilAfterSessionSync()` so prior suites in the same test run do not leave keyboard suppression active.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-native-hover-surfaces-press-drag-alignment.md`: passed.
- `swift build --package-path apps/macos-native`: passed.
- `swift test --package-path apps/macos-native --no-parallel --filter "PlaybackCollagePreviewTests|WorkbenchPageScrollbarTests|SubtitleTableCueGeometryTests|SubtitleTableVirtualRowTests|SubtitleTableClipboardTests|TableSandboxRowSelectionStateTests|PointerHoverPressStateTests|SubtitleTextLayoutTests"`: 70 tests passed, 0 failures.
