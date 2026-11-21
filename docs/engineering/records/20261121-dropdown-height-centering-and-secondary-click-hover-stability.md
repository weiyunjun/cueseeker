# Dropdown Available Height Shrink, Checked Item Initial Centering, and Secondary Click Hover Stability (Step 2.1b)

- **Covering Requirement**: `docs/human/requirements/20261121-UI-Dropdown Available Height Shrink Checked Item Initial Centering And Inert Secondary Click Hover Stability.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `shadcn` `dropdown-menu.tsx` and `select.tsx`, `@base-ui/react` `constants.mjs` (`DROPDOWN_COLLISION_AVOIDANCE`), `useAnchorPositioning.mjs` (`flip` and `size` `--available-height`), `SelectPopup.mjs`, `useListNavigation.mjs`, and `useMenuItemCommonProps.mjs`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Tokens.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (Step 2.1 baseline `b5b9ee4`, standalone requirement commit `120f75c`, implementation on `main`)

## Outcome Summary

Closed the dropdown placement, checked radio-item initial scroll positioning, and secondary-click hover stability gaps on top of the Step 2.1 `.workbenchPopover` host without introducing new standalone subsystems or touching Step 2.2/2.3 surfaces.

## Implementation Changes

1. **Dropdown Vertical-Only Flip and Available-Height Shrink (`MenuPlacement.swift`, `WorkbenchPopoverControls.swift`, `SettingsSubtitleCategory.swift`, `SettingsLanguageCategory.swift`, `AnkiExportDialog.swift`)**:
   - Added `MenuPlacement.DropdownVerticalPlacement`, `dropdownVerticalPlacement(...)`, `dropdownFrame(...)`, and shared `alignedHorizontalOrigin(...)` in `MenuPlacement.swift`, keeping `.viewport` (`openingFrame(...)`) and `.belowAnchor(bottomInset:)` unchanged.
   - Added `WorkbenchPopoverBoundary.dropdown(edgeInset: WorkbenchControlMetrics.redesignSpacing2)` in `WorkbenchPopoverControls.swift`: first measures desired dimensions with `config.maximumHeight`, flips above only when below cannot fit while above can, and when neither vertical side fits whole picks the taller vertical side (`roomBelow >= roomAbove` prefers below), shrinks `layout.maximumHeight` to `min(config.maximumHeight, chosenRoom)`, and re-measures so overflowing menus reserve `MenuMetrics.scrollbarStrip` and virtualized lists slice to the shrunk height without ever overlapping the trigger or shifting beside the button.
   - Switched `SettingsSubtitleCategory` (`.font`), `SettingsLanguageCategory` (upgrading to `.excerptDestinationMenu` with `panelSize(maximumHeight:)` and `layout.maximumHeight`), and `AnkiExportDialog` (passing `layout.maximumHeight` into `AnkiCardItemMenuPopover`) to `boundary: .dropdown()`.

2. **Checked Radio Menu Item Initial Unanimated Vertical Centering (`WorkbenchScrollView.swift`, `WorkbenchPopoverControls.swift`, `SettingsSubtitleCategory.swift`, `SettingsLanguageCategory.swift`)**:
   - Added pure `WorkbenchScrollViewController.centeredVerticalOffset(rowMinY:rowMaxY:contentHeight:viewportHeight:)` and one-shot `requestInitialCenteredVerticalRange(minY:maxY:)` in `WorkbenchScrollView.swift`, applied synchronously without animation inside `WorkbenchScrollViewBridge.updatePresentation()` on the first layout pass where `contentHeight > viewportHeight && viewportHeight > 0` (blocking premature `(0, 0)` `onVerticalScrollChange` resets while pending and clearing the request after application so subsequent user scrolling is never pulled back).
   - Added `checkedPosition: Int? = nil` to `WorkbenchPopoverPanel` (supplied by `SettingsLanguageMenu`) to center the checked item without animation on open when overflowing and `highlight.revealPosition == nil`, while keeping `highlightedPosition == nil`.
   - Updated `SettingsSubtitleFontMenu` with `checkedPosition(...)`, shared `rowVerticalRange(...)`, `quantizedWindowStart(forOffsetY:fontsStartY:)`, and `initialQuantizedWindowStart(...)` so Frame 1 initializes the virtualized font slice around the centered checked font (`quantizedWindowStart`) and applies `requestInitialCenteredVerticalRange` without animation or default hover highlight.

3. **Zero-Flicker Hover Stability on Secondary/Middle Clicks (`PointerHover.swift`, `CueSeekerMainWindow.swift`)**:
   - Merged `.rightMouseDragged` with `.leftMouseDragged`, `.otherMouseDragged`, and `.mouseMoved` in `CueSeekerWindow.handleSendEventPreDispatch` so sub-`0.5pt` secondary-click micro-jitter goes through `PointerDisplacementGate` without prematurely waking menu or keyboard hover suppression.
   - Updated `PointerHoverSession.beginPress` and `PointerHoverPressState` so an independent secondary/middle press (`(resolvedMask & ~1) != 0 && (resolvedMask & 1) == 0`) keeps `blocksAllHover = true` (preserving existing secondary-click behavior on scrollbars, collage preview, tables, and arrow pointer shape) while retaining already-delivered hovered non-frozen non-tooltip sessions at the press point in `originSessionIDs`, allowing them in `allowsHover` until evicted by `handleSessionHoverEvaluation` on exit or cleared by `0b11` dual-button escalation (`updateExistingPressMask` / `blockAllHover`).

4. **Pure-Logic Unit Tests (`MenuPlacementTests.swift`, `PointerHoverPressStateTests.swift`)**:
   - Added `dropdownPrefersBelowFlipsAboveAndShrinksToLargerSideWithoutSideShift()` and `centeredVerticalOffsetAndFontMenuSliceClampAtEndsAndCenterInMiddle()` in `MenuPlacementTests.swift`.
   - Added `independentSecondaryPressPreservesHoveredOriginEvictsOnExitAndBlocksOthers()` in `PointerHoverPressStateTests.swift`.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261121-dropdown-height-centering-and-secondary-click-hover-stability.md`: passed.
- `swift build --package-path apps/macos-native`: passed with exit code 0.
- `swift test --package-path apps/macos-native --filter "MenuPlacementTests|PointerHoverPressStateTests|SettingsSubtitleColorTests|SettingsStorePlaybackTests"`: 35/35 Swift Testing tests passed with zero window popups.
