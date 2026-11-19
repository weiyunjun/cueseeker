# Unified Menu And Submenu Press-Drag Tracking (Step 3)

- **Covering Requirement**: `docs/human/requirements/20261119-UI-Unified Menu And Submenu Press Drag Tracking.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Design Rules.md`
- **Branch / Baseline**: `main` (Step 2 baseline `b25261c`, standalone requirement commit `7860b36`)

## Outcome Summary

Implemented unified press-and-drag tracking across application popup menus, dropdown menus, submenus, menu scrollbars, `Open`-state anchor controls, and the `coverSummaryDescriptionPopover` selectable-text popover without introducing new protocols or frameworks (+265 / -50 lines across 6 production files, net +215 lines; +106 lines across 1 pure-logic test file). Excluded Step 4 subtitle-table and playback-collage files, generic non-menu press rules, and `docs/human/` files were left untouched, and `settingsWindow` remains isolated from `AppPointerShape`.

### Implementation Steps

1. **Menu drag classification, routing, and lifecycle cleanup (`apps/macos-native/Sources/CueSeekerApp/Shared/MenuGate.swift`, +135 / -23)**:
   - Replaced `isTrackingMenuDrag: Bool` with `ActiveDragKind` (`.menuItem`, `.menuScrollbar`, `.anchorControl`, `.descriptionPopover`), `private var activeDragKind: ActiveDragKind?`, read-only `var isTrackingMenuItemDrag: Bool`, and `private var isTrackingActiveDrag: Bool`.
   - Classified `.leftMouseDown` hits on uncovered same-window clients in priority order: `.coverSummaryDescriptionPopover` -> `.descriptionPopover`, menu `TableScrollbarOverlayView` / `NSScroller` hit-test chain -> `.menuScrollbar`, remaining menu area -> `.menuItem`, and `isPointerOnAnchorControl` -> `.anchorControl`.
   - Cleared `activeDragKind` on `.rightMouseDown`, `.otherMouseDown`, secondary buttons already held, button release, `close(id:)`, and `NSApplication.didResignActiveNotification`, `NSWindow.didResignKeyNotification`, and `NSWindow.willCloseNotification` without clearing exposed-area hover when no mouse button is held.
   - Updated `MenuInputBarrier.passesPointerTracking` and `MenuInputBarrier.passesNonDismissingButton` to accept `isTrackingActiveDrag: Bool`.
   - Passed `NSEvent.mouseLocation` to `PointerHoverScrollState.shared.notePointerMoved(atScreenLocation:)` on `.leftMouseDragged`, restricted dragged `client.notePointer?(event)` callbacks and `PointerHoverSession.syncMenuSessionsPointerMoved(in:at:)` exclusively to `.menuItem` drags, and prevented `AppPointerShape.reset()` during `.descriptionPopover` drags.

2. **Press-state hover allowance for menu items (`apps/macos-native/Sources/CueSeekerApp/Shared/PointerHover.swift`, +61 / -9)**:
   - Added `var isMenuDrag = false` to `PointerHoverPressState`, updated `allowsHover(for:isTooltip:isFrozen:ignoresLayerFreeze:)` to return `true` when `isMenuDrag && ignoresLayerFreeze && !blocksAllHover` (independent of `originSessionIDs`), and reset `isMenuDrag = false` when `updatePressedButtonsMask` escalates `blocksAllHover`.
   - Extended `PointerHoverSession.beginPress` with `isMenuDrag: Bool = false` (suppressing `targetView`, `suppressesCardHandShape`, and `hasEditableTextPress` during menu drags) and updated `syncSessionsDuringPress` and `resolvePressFilteredValue` so menu item sessions (`!isFrozen && !isTooltip && ignoresLayerFreeze`) highlight continuously across menu items during drag while underlying non-menu targets remain blocked.
   - Updated `isWindowPointOccluded` to read `CueSeekerWindow` directly and added `syncMenuSessionsPointerMoved(in:at:)` and `hasActiveNonMenuDragPress(in:)`.

3. **Window-level interface layer access and Settings pointer isolation (`apps/macos-native/Sources/CueSeekerApp/Shared/CueSeekerMainWindow.swift`, +11 / -5; `apps/macos-native/Sources/CueSeekerApp/App/AppDelegate.swift`, +2 / -0)**:
   - Promoted `weak var interfaceLayers: InterfaceLayerRegistry?` from `CueSeekerMainWindow` to base class `CueSeekerWindow` and wired both `window.interfaceLayers = appState.interfaceLayers` and `settingsWindow.interfaceLayers = settingsInterfaceLayers` in `AppDelegate.swift` without connecting `settingsWindow` to `AppPointerShape`.
   - Updated `CueSeekerWindow.beginWindowPress` to forward `isMenuDrag: interfaceLayers?.menuGate.isTrackingMenuItemDrag == true`, kept `.arrow` cursor on non-`AppPointerShape` windows during `state?.isMenuDrag == true`, and guarded `endPressCursorRectsLockIfNeeded()` so an uncovered open menu (`interfaceLayers?.hasUncoveredOpenMenu == true`) restores `NSCursor.arrow.set()` on release instead of computing underlying text cursors.

4. **Settings dropdown scroll guard and submenu timing alignment (`apps/macos-native/Sources/CueSeekerApp/Settings/SettingsSubtitleCategory.swift`, +3 / -0; `apps/macos-native/Sources/CueSeekerApp/Shared/MenuSubmenu.swift`, +53 / -13)**:
   - Audited `SettingsLanguageCategory.swift` (no code changes needed) and guarded `SettingsSubtitleFontMenu.syncHoverAfterScrollSettled(itemStackWidth:)` with `PointerHoverSession.hasActiveNonMenuDragPress()` so scroll settling during `.menuScrollbar` or `.anchorControl` drags does not highlight font items.
   - Updated `MenuSubmenuState` so exiting the safe area or clearing `waitsForPointerMove` inside `parentMenuFrame` defers settlement via `pendingCrossingSettleTask` (`settlePendingCrossingIfNeeded()`) until after `PointerHoverSession` updates `hoveredItem`, cancels `pendingCrossingSettleTask` immediately on item hover entry, and forwards `highlight?.noteHover(isHovered, at: position)` reliably in `noteItemHover`.

5. **Pure-logic unit tests (`apps/macos-native/Tests/CueSeekerAppTests/PointerHoverPressStateTests.swift`, +106 / -0)**:
   - Added `menuDragAllowsIgnoresLayerFreezeAndEscalatesOnSecondaryButton`, `menuInputBarrierPassesOnlyActiveDragOutsideMenuAndAnchor`, and `submenuSafeAreaExitDefersSettleUntilAfterSessionSync`.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-unified-menu-and-submenu-press-drag-tracking.md`: passed.
- `swift build --package-path apps/macos-native`: passed.
- `swift test --package-path apps/macos-native --no-parallel --filter "MenuPlacementTests|PointerHoverPressStateTests"`: 11 tests passed (5 in `MenuPlacementTests`, 6 in `PointerHoverPressStateTests`), 0 failures.
