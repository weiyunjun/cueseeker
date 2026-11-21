# Self-Contained Single-Level Menu and Popover Host and Settings/Dialog Migration (Step 2.1)

- **Covering Requirement**: `docs/human/requirements/20261121-Engineering-Self Contained Menu And Popover Host With Settings And Dialog Migration.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `shadcn` `dropdown-menu.tsx` and `popover.tsx`, `@base-ui/react` `MenuRoot.mjs`, `MenuPositioner.mjs`, `PopoverRoot.mjs`, `PopoverPositioner.mjs`, `usePositioner.mjs`, and `useAnchorPositioning.mjs` (inline trigger anchor measurement, outer container mounting, edge flip/clamp/shrink, and same-tick open state readiness adapted to native AppKit and SwiftUI)
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (Step 1 baseline `fe8cb9c`, standalone requirement commit `3147c30`)

## Outcome Summary

Implemented a generic self-contained single-level menu and popover host (`.workbenchPopover(item:owner:menuGate:configuration:content:)`) over existing `MenuPlacement`, `MenuAnchorProbe`, `MenuGate`, `MenuHighlightModel`, and `InterfaceLayerRegistry`, and migrated all four single-level Settings and dialog menus/popovers into it while deleting per-surface viewport probes, local coordinate pointer-move calculators, and manual `MenuGateClientView` wiring.

## Implementation Changes

1. **Generic Self-Contained Popover Host (`WorkbenchPopoverControls.swift`, `MenuPlacement.swift`, `MenuAnchorProbe.swift`, `InterfaceLayerRegistry.swift`, `MenuGate.swift`)**:
   - Added `WorkbenchPopoverBoundary` (`.viewport` and `.belowAnchor(bottomInset:)`), `WorkbenchPopoverLayout`, `WorkbenchPopoverConfiguration`, `View.workbenchPopover(...)`, `WorkbenchPopoverModifier`, `WorkbenchPopoverBridgeRepresentable`, `WorkbenchPopoverCoordinator`, and pass-through `MenuWheelSinkView` in `WorkbenchPopoverControls.swift`.
   - Rendered popover `MenuContent` directly as native SwiftUI views inside outer `.overlay(alignment: .topLeading)` with `.interfaceLayer(resolvedOwner)` and analytic `measureSize` fast path (falling back to cached offscreen `MenuHostingView` measurement via `InterfaceLayerHosting.bridgedMenuRootView` only for dynamic-height menus).
   - Initialized a fresh `MenuHighlightModel` synchronously from unwrapped active `Item` configuration before first frame and across direct trigger-to-trigger switches without relying on single-argument `.onChange` stale closures, and ordered `MenuGate.open(...)` ahead of closing any prior session during trigger switching.
   - Added `MenuAnchorHandle.attach(_:)`, `detach(_:)`, and `visibleContainerRect(fallbackSize:)` in `MenuAnchorProbe.swift` (resolving enclosing `NSClipView` bounds or host bounds, plus `NSWindow.didResizeNotification` and `NSClipView.boundsDidChangeNotification` tracking for resize and scroll following).
   - Added `MenuPlacement.belowAnchorContainer(in:anchor:gap:bottomInset:)` in `MenuPlacement.swift`.
   - Updated `InterfaceLayerRegistry.swift` comments and added `InterfaceLayerHosting.bridgedMenuRootView(_:layers:owner:workbenchAccessibility:)` without auto-closing covered menus (`UI Interaction Rules.md` section 2.3).
   - Updated `MenuGate.swift` to drop the `?? CueSeekerWindow.activeKeyWindow` fallback in `MenuGate.open` and defer `applyBarrier(to:)` onto `MenuGateClientView.ClientView.viewDidMoveToWindow()` when a window is not yet attached.

2. **Migrated Single-Level Settings and Dialog Call Sites (`SettingsLanguageCategory.swift`, `SettingsSubtitleCategory.swift`, `WorkbenchFileDetailDialog.swift`, `AnkiExportDialog.swift`)**:
   - `SettingsLanguageCategory.swift`: migrated the app language dropdown onto `.workbenchPopover` with analytic `SettingsLanguageMenu.panelSize`, removing `SettingsLanguageMenuState`, `SettingsLanguageMenuSurfaceHost`, `handleLanguageMenuPointerMove`, `SettingsLanguageMenu.position(atLocalPoint:)`, viewport probes, `.workbenchDropdownAnchor`, `.coordinateSpace`, and `MenuGateClientView`.
   - `SettingsSubtitleCategory.swift`: unified subtitle font dropdown and all four subtitle color well popovers (`SubtitlePopoverItem`) onto `.workbenchPopover` with analytic `measureSize` while syncing `settingsStore.activeSubtitleColorPopover` and guarding `syncHoverAfterScrollSettled` against `!layerContext.isCovered`; deleted `SettingsSubtitleViewportGeometry`, `SettingsSubtitleViewportProbe`, `SettingsSubtitleFontMenuSurfaceHost`, `SettingsSubtitleColorPopoverSurfaceHost`, `SettingsSubtitleFontMenuState`, `SettingsSubtitleColorPopoverState`, `handleFontMenuPointerMove`, and `SettingsSubtitleFontMenu.position(atLocalPoint:)`.
   - `WorkbenchFileDetailDialog.swift`: migrated the paired file switcher dropdown onto the outer dialog container via `.workbenchPopover` with `.belowAnchor(bottomInset: WorkbenchControlMetrics.redesignSpacing4)`, removing `FileDetailDialogLayoutMetrics`, `GeometryReader` layout probes, `onHeightChange`, `.coordinateSpace`, and `MenuGateClientView`.
   - `AnkiExportDialog.swift`: migrated Front/Back `+` field menus (`AnkiAddMenuItem`) onto the outer dialog container via `.workbenchPopover` (outside `WorkbenchScrollView`), removing `AnkiAddMenuState`, button `GeometryReader` probes, `.coordinateSpace`, `MenuGateClientView`, `measuredMenuSize(for:)`, and `activateHighlightedItem`.

3. **Pure-Logic Unit Tests (`MenuPlacementTests.swift`, `SettingsStorePlaybackTests.swift`)**:
   - Added `belowAnchorContainerLocksBelowTriggerAndShrinksAboveBottomInset()` in `MenuPlacementTests.swift` covering tall menus, height-shrunk menus bounded by `bottomInset`, and ultra-short container clamping.
   - Updated `SettingsStorePlaybackTests.swift` (`settingsLanguageMenuMatchesPopupWidthAndHeight`) to verify `SettingsLanguageMenu.panelSize` without calling removed `SettingsLanguageMenu.position(atLocalPoint:)`.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261121-self-contained-menu-and-popover-host.md`: passed.
- `rg -n "SettingsSubtitleViewportGeometry|SettingsSubtitleViewportProbe|SettingsSubtitleFontMenuSurfaceHost|SettingsSubtitleColorPopoverSurfaceHost|SettingsLanguageMenuSurfaceHost|handleLanguageMenuPointerMove|handleFontMenuPointerMove|position\\(atLocalPoint:|SettingsLanguageMenuState|SettingsSubtitleFontMenuState|SettingsSubtitleColorPopoverState|AnkiAddMenuState|FileDetailDialogLayoutMetrics" apps/macos-native`: zero matches.
- `swift build --package-path apps/macos-native`: passed with exit code 0 and zero compiler warnings in edited files.
- `swift test --package-path apps/macos-native --no-parallel --filter "MenuPlacementTests|MenuOutsidePressTests|MenuHighlightModelTests|PointerHoverPressStateTests|SettingsSubtitleColorTests"`: 21/21 tests passed across `MenuPlacementTests`, `PointerHoverPressStateTests`, and `SettingsSubtitleColorTests`.
- `swift test --package-path apps/macos-native --no-parallel --filter "SettingsStorePlaybackTests|FileDetailDialogTests|WorkbenchAccessibilityStateTests|InterfaceLayer"`: 22/22 tests passed across `FileDetailDialogTests`, `SettingsStorePlaybackTests`, and `WorkbenchAccessibilityStateTests`.
