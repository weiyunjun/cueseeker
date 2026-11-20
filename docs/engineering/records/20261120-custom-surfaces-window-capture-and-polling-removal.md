# Custom Surfaces Window Capture Adoption and Physical Mouse Button Polling Removal (Step 1.2b)

- **Covering Requirement**: `docs/human/requirements/20261120-Engineering-Custom Surfaces Window Capture Adoption And Physical Mouse Button Polling Removal.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `@base-ui/react/scroll-area/root/ScrollAreaRoot.mjs` (lines 149-170), `ScrollAreaThumb.mjs`, `@base-ui/react/slider/root/SliderRoot.mjs`
- **Referenced Design Documents**: `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Text Selection Rules.md`
- **Branch / Baseline**: `main` (Step 1.2a baseline `22ffe96`, standalone requirement commit `970c648`)

## Outcome Summary

Removed all 25 non-window `NSEvent.pressedMouseButtons` reads across custom AppKit surfaces, SwiftUI button styles, and static text auto-scroll, replacing them with queries against the single window press-capture session owned by `CueSeekerWindow` / `PointerHoverSession`. Removed both private mouse event monitors (`PlaybackChromeVisibilityModel.pointerDragEventMonitor` and `PlaybackCollagePreview.pointerMonitor`) and duplicate focus/close observers, fixed pre-dispatch release timing for SwiftUI button press/hover transitions and trackpad three-finger drags, eliminated synchronous/asynchronous flicker on table outside-menu dismissal, and aligned scrollbar thumb release with `@base-ui/react`'s immediate scroll-lock reset.

### Implementation Changes

1. **Window pre-dispatch release sync, three-finger drag stability, and external surface press semantics (`PointerHover.swift`, `CueSeekerMainWindow.swift`, `MenuGate.swift`, `PointerHoverPressStateTests.swift`)**:
   - Added `PointerHoverSession.noteButtonReleasedPreDispatch(releasingMask:in:)`, `hasActivePrimaryButtonPress(in:)`, and `hasActiveExternalPress(in:)` (`PointerHoverPressState.blocksExternalSurfaceHover`), plus `pressOriginWindowPoint` and `hasDraggedAfterDismiss` (`>= 3pt` drag threshold) on `PointerHoverPressState` / `WindowPressContext`.
   - Updated `CueSeekerWindow.sendEvent` and `handleNestedTrackedEventIfNeeded` to clear `event.pressedButtonBit` pre-dispatch on `.leftMouseUp` / `.rightMouseUp` / `.otherMouseUp` before AppKit/SwiftUI dispatch, OR `event.pressedButtonBit` into window press masks, pass the synced mask into `MenuGate.routeWindowEvent` (removing the `MenuGate.swift` `NSEvent.pressedMouseButtons` check), restrict the post-dispatch missed-release fallback strictly to `.mouseMoved` (preventing trackpad three-finger drags with `NSEvent.pressedMouseButtons == 0` from prematurely ending), and clear `TooltipCenter.shared.dismissFromUserInteraction()` on `.consumedByDismiss` presses.
   - Escalated `.consumedByDismiss` presses into full hover blocking only after physical drag reaches `3pt`, notifying active AppKit hover observers via `CardHighlightModel.syncAllForPointerStateChange()` and `.cueSeekerScrollDebounceSettled` so stationary outside-menu clicks preserve landing hover/cursor while drags suppress hover across other rows/surfaces until release.

2. **Shared SwiftUI button press/hover sync and static text auto-scroll (`HoverEffectModifier.swift`, `PlaybackChromeIconButton.swift`, `PlaybackChromeView.swift`, `PlaybackCueQueueControlBar.swift`, `WorkbenchStaticTextSelectionCoordinator.swift`)**:
   - Replaced the five `NSEvent.pressedMouseButtons` reads across `PressableButtonStyle`, the three Playback Chrome button styles, and `WorkbenchStaticTextSelectionCoordinator.handleAutoScrollTimerTick()` with `PointerHoverSession.hasActivePrimaryButtonPress(...)`.
   - Extracted `View.syncButtonPressHover(_:isHovered:onPressChange:)` in `HoverEffectModifier.swift` to deduplicate all five identical `onChange(of: configuration.isPressed)` hover-sync blocks.

3. **Zero-flicker table menu dismissal and custom AppKit surface adoption (`SubtitleTableCoordinator+Menus.swift`, `SubtitleTableChromeAndHeaderViews.swift`, `SubtitleTableCoordinator+SelectionAndInput.swift`, `TableScrollbarPrimitive.swift`)**:
   - Changed `SubtitleTableCoordinator+Menus.swift` outside-left-click dismissal from `DispatchQueue.main.async` to synchronous `self.dismissMenu()`, updated `dismissMenu()` to refresh `headerView?.refreshHoverFromWindow()`, and changed `SubtitleTableView.Coordinator.isPointerFrozen` to read live `effectiveInterfaceLayers?.isFrozen(interfaceLayerContext.layer) ?? interfaceLayerContext.isFrozen`.
   - Replaced all 9 table/header and 3 scrollbar `NSEvent.pressedMouseButtons` checks with `PointerHoverSession.hasActiveExternalPress(in:)`, `hasActivePrimaryButtonPress(in:)`, and `pressState(in:)?.blocksAllHover`, and guarded `showCueStateTip(for:isSameRow:)` on `!PointerHoverSession.hasActivePress(in: window)` and `TooltipCenter.shared.hoveredTarget?.targetID == cueStateTooltipTargetID`.
   - Added `PointerHoverScrollState.clearScrollingForScrollbarThumb()` invoked on `TableScrollbarOverlayView` thumb drag begin/end/cancel (cancelling scroll debounce immediately without altering the `0.5pt` wheel-debounce displacement gate in `PointerDisplacementGate`), added `didSet` freeze-drag cancellation/unfreeze refresh on `TableScrollbarOverlayView.isInteractionFrozen`, and removed the redundant `didResignActive` / `didResignKey` / `willClose` observers covered by `.cueSeekerMousePressEnded`.

4. **Removal of private Player drag and Collage preview mouse monitors (`PlaybackChromeVisibilityModel.swift`, `AppDelegate.swift`, `PlaybackCollagePreview.swift`)**:
   - Removed `PlaybackChromeVisibilityModel.pointerDragEventMonitor` and its start/stop lifecycle methods, adding `notePointerDragged()` wired from `CueSeekerWindow.onPointerDragged` in `AppDelegate.createMainWindow` (covering both main window dispatch and nested AppKit tracking loops).
   - Removed `PlaybackCollagePreviewScrollContainerView.pointerMonitor`, `activePressWindow`, `windowOrAppDidResign`, manual `PointerHoverSession` press calls, redundant resign/close observers, and all `NSEvent.pressedMouseButtons` checks.
   - Moved `PlaybackSubtitleFocusMetrics.contentInset` inside `PlaybackCollagePreviewScrollContainerView.layout()` (keeping SwiftUI `.padding` only on `WorkbenchEmptyHint`) and routed pointer hover/clicks/wheel via standard `hitTest`, `scrollWheel`, `mouseMoved`, `mouseDown`, `mouseDragged`, `mouseUp`, `rightMouseDown`, and `otherMouseDown`, preserving interaction across `1.02x` enlarged `scaledRect` spillover rims while returning `nil` from `hitTest` on blank margins.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-custom-surfaces-window-capture-and-polling-removal.md`: passed.
- `swift build --package-path apps/macos-native`: passed (6.55s).
- `swift test --package-path apps/macos-native --no-parallel --filter "PointerHoverPressStateTests|PlaybackCollagePreviewTests|WorkbenchPageScrollbarTests|TableSandboxRowSelectionStateTests|MenuPlacementTests|DebugInteractionLatencyProbeTests"`: 55 tests passed with 0 failures (`DebugInteractionLatencyProbeTests`: 7 XCTest cases; Swift Testing: 48 tests across `MenuPlacementTests` 6, `PlaybackCollagePreviewTests` 10, `PointerHoverPressStateTests` 10, `TableSandboxRowSelectionStateTests` 21, `WorkbenchPageScrollbarTests` 1).
- `grep -rn "pressedMouseButtons" apps/macos-native/Sources/CueSeekerApp/`: only 4 occurrences remain inside `CueSeekerMainWindow.swift` (0 in all other files).
- `grep -rn "addLocalMonitorForEvents" apps/macos-native/Sources/CueSeekerApp/`: both `PlaybackChromeVisibilityModel` and `PlaybackCollagePreview` monitors removed; only Step 1.3 keyboard/shortcut monitors and `PlaybackSubtitleFocusReel`'s `.scrollWheel` monitor remain.
- `git diff --stat 22ffe96 -- apps/macos-native/Sources/CueSeekerApp`: 15 files changed, 313 insertions(+), 368 deletions(-) (net -55 lines across `CueSeekerApp`).
