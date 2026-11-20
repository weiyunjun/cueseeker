# Subtitle Color Picker Menu Popover And Swatch Refinement

- **Covering Requirement**: `docs/human/requirements/20261120-UI-Subtitle Color Picker Menu Popover And Swatch Refinement.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Accessibility Rules.md`, `docs/human/design/ui/UI Tokens.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (requirement commit `8591011`, pre-requirement baseline `104222f`)

## Outcome Summary

Refactored `Settings -> Subtitle` `C-02.3 Color Well` (`textColor`, `outlineColor`, `backgroundColor`, `shadowColor`) from an inline hex input plus non-modal preset strip into a borderless level-1 color swatch trigger button paired with a `MenuHostingView`-hosted, menu-modal lightweight color popover (`260x142`, `6x2` preset swatches plus bottom `#` hex input), centralized all new/updated color-well design tokens, added pure-logic 6-digit hex insertion/selection interception, and reused the existing Settings accessibility pipeline without introducing parallel focus state machines or modifying `docs/human/`.

### Implementation Steps

1. **Centralized Design Tokens (`WorkbenchControlMetrics.swift`, `WorkbenchRedesignTokens.swift`)**:
   - Added `--width-settings-color-trigger` (`52px`), `--width-settings-color-swatch-selected-ring` (`1.5px`), `--gap-settings-color-prefix` (`2px`), updated `--size-settings-color-preset-swatch` (`28px`), retained `--size-settings-color-swatch` (`18px`), and derived the `36px` preset slot size (`28 + 2 * (2 + 2)`) and `8px` outer slot radius (`--radius-control`).
   - Added dynamic Light/Dark colors `--color-settings-color-swatch-inner-stroke` (Light `#000000` alpha `0.12` / Dark `#FFFFFF` alpha `0.18`) and `--color-settings-color-swatch-selected-ring` (Light `#000000` alpha `0.22` / Dark `#FFFFFF` alpha `0.28`).
2. **Borderless Trigger, Reusable Swatch, Popover Hosting, And Placement (`SettingsSubtitleCategory.swift`, `MenuPlacement.swift`)**:
   - Extracted `SettingsSubtitleColorSwatch` (`4px` radius + `1px` inner contrast stroke) shared by the `52x30` level-1 trigger swatch, the `12` `28x28` preset swatches, and the `18x18` hex input preview swatch.
   - Added `SettingsSubtitleColorTrigger` (`52x30`, `4px` padding, `8px` radius, transparent Default, `--color-bg-hover` Hover/Open, `--color-bg-pressed` Pressed, zero scale, `PressableButtonStyle`, `onPointerHover`, and standard accessibility focus ring).
   - Added `prefersTrailingAlignment: Bool = false` to `MenuPlacement.openingFrame` and reused `SettingsSubtitleViewportGeometry` + `MenuAnchorProbe` so the `260x142` popover opens below and right-aligned (`4px` gap, `8px` viewport inset) and flips above when bottom room is insufficient.
   - Hosted `SettingsSubtitleColorPresetsPopover` inside `MenuHostingView` (`SettingsSubtitleColorPopoverSurfaceHost`) with explicit `workbenchAccessibility` injection and `FocusedTextInputCompanionSurface()`, guaranteeing first-click swatch selection across all columns (covering underlying `NumberField` native views) and synchronous draft/IME cleanup plus immediate input unfocus on preset selection.
   - Styled preset swatches inside full `36x36` hit-testable button labels (`4px` grid gaps, no hover/pressed fills or tooltips), drawing the `1.5px` neutral selected ring only when `isSelected && !isAccessibilityFocused` so the `2px` accent accessibility ring cleanly replaces it.
   - Removed the superseded `SettingsSubtitleOutsideClickMonitor` and manual hover-suppression state.
3. **Menu Modality And Shared Settings Accessibility (`MenuGate.swift`, `CueSeekerMainWindow.swift`, `WorkbenchAccessibility.swift`, `AppCoordinator+SettingsAccessibility.swift`, `AppCoordinator+WorkbenchAccessibility.swift`)**:
   - Added `MenuGate.Kind.colorPicker` (`takesWheel = false`) and `MenuGate.ActiveDragKind.colorPicker`, providing scroll locking, outside hover freeze, outside left-click dismiss-and-consume, outside right-click dismiss-and-forward, and mutual exclusion with the Subtitle Font menu and other color pickers, while passing key events to the Settings key chain / focused hex input and suppressing non-command keys when unfocused.
   - Extended `CueSeekerWindow.allowsFirstResponderDuringMenuModality` for `WorkbenchNativeSingleLineTextField` (and its field editor) opted in via `allowsMenuModalInteraction` when no dialog is open, and preserved I-beam release cursor over the color picker's hex input.
   - Added `.subtitleColorTrigger(id)` to `SettingsAccessibilityTarget`, isolated `currentSettingsAccessibilityTargets()` to the `12` presets plus `.subtitleColorField(id)` when a color popover is open, cleared initial focus ring on open, and routed keyboard/controller input through the existing Settings accessibility path whenever `.colorPicker` is the sole uncovered Settings menu.
4. **Pure-Logic 6-Digit Hex Edit Interception (`WorkbenchNativeTextFields.swift`, `WorkbenchFormControls.swift`, `SettingsSubtitleCategory.swift`)**:
   - Added `WorkbenchSingleLineEditResult`, optional `resolveTextEdit` interception in `textView(_:shouldChangeTextIn:replacementString:)`, and `replaceTextAndClearMarkedText(_:)` on `WorkbenchNativeSingleLineTextField`.
   - Implemented `SettingsSubtitleColorField.resolveHexEdit(current:affectedRange:replacement:)` to allow deletions, reject typing/pasting when `6` hex characters exist with an empty selection regardless of caret position, reject invalid-only replacements over active selections, strip `#` and truncate at newline or `.`, and cap insertions to `max(0, 6 - (currentLength - affectedRange.length))` while preserving unselected trailing characters.
5. **Targeted Headless Pure-Logic Unit Tests (`SettingsSubtitleColorTests.swift`, `MenuPlacementTests.swift`)**:
   - Added `SettingsSubtitleColorTests` covering 6-digit full interception, selection replacement capacity and trailing-character preservation, `#` stripping and newline/`.` truncation, 3-digit shorthand preset matching, panel geometry tokens, and Settings accessibility target isolation/cyclic wrapping.
   - Added a trailing-aligned below/above flip test to `MenuPlacementTests`.

## Verification

- `swift build --package-path apps/macos-native`: passed with zero errors and zero new warnings in all modified files (`Build complete! (8.01s)`).
- `swift test --package-path apps/macos-native --filter "SettingsSubtitleColorTests|MenuPlacementTests|WorkbenchAccessibilityStateTests|PointerHoverPressStateTests"`: 20 of 20 headless pure-logic tests passed in `0.083s` with zero window popups (`SettingsSubtitleColorTests`: 4 passed, `MenuPlacementTests`: 6 passed, `WorkbenchAccessibilityStateTests`: 4 passed, `PointerHoverPressStateTests`: 6 passed).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-ui-subtitle-color-picker-menu-popover-and-swatch-refinement.md`: passed.
- Visual and interactive end-to-end acceptance (Light/Dark rendering, trigger hover/pressed/open transitions, menu modality, first-click over underlying fields, IME handling, keyboard/controller navigation) is handed off to the user per `docs/engineering/06_testing_rules.md`.
