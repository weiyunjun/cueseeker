# Window Pointer And Scroll Single-Entry Pipeline And Exclusive Press Capture (Step 1.2a)

- **Covering Requirement**: `docs/human/requirements/20261120-Engineering-Window Pointer Scroll Single Entry Pipeline And Exclusive Press Capture.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Text Selection Rules.md`
- **Branch / Baseline**: `main` (Step 1.1 baseline `0338f43`, standalone requirement commit `3fcbbbf`, initial implementation `b970435`)

## Outcome Summary

Consolidated all window-level mouse and scroll-wheel routing into each `CueSeekerWindow` (`Main` and `Settings`), removed `MenuGate`'s mouse/wheel `NSEvent.addLocalMonitorForEvents` monitor (retaining only a temporary `.keyDown` monitor for Step 1.3), removed `AppDelegate.leftMouseDownMonitor` / `CueSeekerPointerEventRouter` / `.cueSeekerLeftMouseDown`, collapsed the duplicated library and workbench right-click local monitors into a single window-dispatched `WorkbenchCardRightClickMonitor`, and merged menu drag ownership and outside-dismiss consumption (`MenuDragKind` and `consumedByDismiss`) directly into `PointerHoverPressState`. Nested AppKit tracking loops (`window.nextEvent` / `trackEvents`) and post-dispatch `sendEvent` checks cleanly release press capture alongside `didResignActive` / `didResignKey` / `willClose`.

### Implementation Changes

1. **Window single-entry mouse and scroll-wheel pipeline (`CueSeekerMainWindow.swift`, `MenuGate.swift`, `AppDelegate.swift`)**:
   - Moved scroll-wheel banning/pass-through (`shouldConsumeScrollWheel`), left/right mouse-down menu adjudication (`handleMouseDown`), non-dismissing button gating (`shouldForwardNonDismissingButton`), and pointer-motion/tracking gating (`shouldForwardPointerTracking`) from `MenuGate`'s local monitor into `CueSeekerWindow.sendEvent(_:)` (`handleSendEventPreDispatch` / `handleSendEventPostDispatch`).
   - Reduced `MenuGate`'s temporary `NSEvent.addLocalMonitorForEvents` monitor to `[.keyDown]` (`routeKeyDown`) until Step 1.3, preserving independent-window and system-menu-bar non-interception while syncing `TooltipCenter.shared.dismissFromUserInteraction()` on all pre-`sendEvent` consumed mouse presses and scroll events.
   - Deleted `Notification.Name.cueSeekerLeftMouseDown`, `CueSeekerPointerEventRouter`, and `leftMouseDownMonitor` from `AppDelegate.swift`; replaced the `.cueSeekerLeftMouseDown` observer in `SubtitleTableView.swift` / `SubtitleTableCoordinator+SelectionAndInput.swift` with synchronous `clearExternalTextSelection()` invoked via `WorkbenchStaticTextSelectionCoordinator.clearRegisteredExternalTableTextSelection(in:)` on unconsumed window `.leftMouseDown`.

2. **Unified window right-click dispatch (`WorkbenchPopoverControls.swift`, `LibraryCardContextMenuHost.swift`, `WorkbenchFileView.swift`, `TaskPanel.swift`)**:
   - Deleted `LibraryCardRightClickEventDispatcher`, `LibraryCardRightClickMonitor`, and `WorkbenchCardRightClickEventDispatcher` (removing both `.rightMouseDown` local monitors and manual `menuGate.route(event)` workarounds).
   - Backed `WorkbenchCardRightClickMonitor` with weak registration (`NSHashTable.weakObjects()`) and layer-ranked, occlusion-aware `dispatchRightMouseDown(_:in:)` invoked synchronously from `CueSeekerWindow.sendEvent` after menu dismissal and focused/unfocused text-input checks, supporting one-click cross-card context-menu switching.

3. **Exclusive press capture, outside-dismiss blocking, and nested loop release (`PointerHover.swift`, `AppPointerShape.swift`, `CueSeekerMainWindow.swift`, `PointerHoverPressStateTests.swift`)**:
   - Replaced `MenuGate.ActiveDragKind`, `activeDragKind`, and `MenuGate`'s duplicate `lifecycleObserverTokens` with `PointerHoverPressState.MenuDragKind` (`menuItem`, `menuScrollbar`, `anchorControl`, `descriptionPopover`, `colorPicker`) and `consumedByDismiss` in `PointerHoverPressState` / `PointerHoverSession`, updating `AppPointerShape.surfaceShape` to check `keepsMenuArrowPointer` so color-picker / description-popover text edits retain `.iBeam` while menu items, menu scrollbars, anchor drags, and consumed-dismiss drags keep `.arrow`.
   - Updated `CueSeekerWindow.nextEvent(matching:until:inMode:dequeue:)` and `trackEvents(matching:timeout:mode:handler:)` to handle `isPressUpEvent` in addition to `isPressDragEvent` so AppKit modal tracking loops (including `#` hex `NSTextField` drag-out inside Settings color presets) neither mis-dismiss popovers on outside release nor leave press/drag state stuck.
   - Added pure-logic unit tests in `PointerHoverPressStateTests.swift` covering all `MenuDragKind` modes and `consumedByDismiss` hover/cursor boundaries.

4. **Acceptance regression fixes vs `b970435` (`CueSeekerMainWindow.swift`, `PointerHover.swift`, `PointerHoverPressStateTests.swift`, +29 / -12 in `CueSeekerApp`)**:
   - Deferred `beginWindowPress(for:)` in `CueSeekerWindow.handleSendEventPreDispatch(.rightMouseDown)` until after `WorkbenchCardRightClickMonitor.dispatchRightMouseDown(_:in:)` misses: when a card right-click opens its context menu, cleared keyboard/scroll hover suppression (`clearSuppressionForOverlayClose(recalculate: false)` and `settleScroll()` if scrolling) and re-evaluated `PointerHoverSession.evaluateWindow(self, atWindowPoint:)` synchronously so `PointerHoverSession` stays `.hovered` in sync with `CardHighlightModel.notePress` (including right-clicking from hover suppression or relaying straight from card 1 to card 2), avoiding stale highlight/hand cursor after outside dismiss.
   - Removed the redundant `consumedByDismiss` hover/cursor/hand-card lockouts in `PointerHoverPressState` and `PointerHoverSession` (`allowsHover`, `keepsMenuArrowPointer`, `shouldOverrideHandCardsDuringPress`, `hasActiveNonMenuDragPress`, and `blocksAllHover` in `beginPress`), kept `consumedByDismiss` strictly for blocking `super.sendEvent` / text selection / editable-text lock (`!consumedByDismiss`), and refreshed `AppPointerShape.pointerMoved(in: self, at: event.locationInWindow)` right after `.consumedByDismiss` dismisses a menu so pressing and holding left-click on card 2 keeps card 2 hovered with its hand cursor until dragged away or combined with secondary buttons.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/04_architecture_rules.md docs/engineering/records/20261120-window-pointer-scroll-single-entry-and-exclusive-press-capture.md`: passed.
- `swift build --package-path apps/macos-native`: passed.
- `swift test --package-path apps/macos-native --no-parallel --filter "PointerHoverPressStateTests|MenuPlacementTests"`: 16 tests passed across 2 suites (`MenuPlacementTests` 6 Swift Testing tests, `PointerHoverPressStateTests` 10 Swift Testing tests), 0 failures.
- `git diff --stat 0338f43..HEAD -- apps/macos-native/Sources/CueSeekerApp`: 13 files changed, 530 insertions(+), 638 deletions(-) (cumulative net -108 lines across `CueSeekerApp`).
