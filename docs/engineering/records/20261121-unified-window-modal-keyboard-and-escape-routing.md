# Unified Window Modal Keyboard Barrier and Escape / Controller Stack Routing (Step 1.3)

- **Covering Requirement**: `docs/human/requirements/20261120-Engineering-Unified Window Modal Keyboard Barrier And Escape Controller Stack Routing.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `@base-ui/react/floating-ui-react/hooks/useDismiss.mjs` (lines 71-107 `hasBlockingChild('__escapeKeyBubbles')` and lines 90-94, 147-161 `isComposingRef` / `compositionend` timing protection), `FloatingTree.mjs`, `@shadcn/ui` `dialog.tsx` / `alert-dialog.tsx` / `command.tsx`
- **Referenced Design Documents**: `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Accessibility Rules.md`, `docs/human/design/playback/Controller.md`
- **Branch / Baseline**: `main` (Step 1.2b baseline `b4b6bd3`, standalone requirement commit `3317798`)

## Outcome Summary

Replaced all remaining scattered keyboard and shortcut-recording monitors across CueSeeker with unified dual-window keyboard and key-equivalent barriers (`CueSeekerMainWindow` and Settings `CueSeekerWindow`), consolidated all 7 scattered key-handler `TooltipCenter.shared.dismissFromUserInteraction()` calls into the window dispatch boundary under the non-`Select` preservation rule, and added per-window IME composition-end `Esc` anti-penetration protection (`IMECompositionEscapeGuard` + `CueSeekerFieldEditor` + `WorkbenchTextAreaNativeTextView`) aligned with `@base-ui`'s `useDismiss` and `FloatingTree` barriers.

### Implementation Changes

1. **Eliminated all remaining `.keyDown` and shortcut-recording local monitors (`WindowKeyDownMonitor.swift`, `MenuGate.swift`, `AppDelegate.swift`, `SettingsShortcutsCategory.swift`, `ContentView.swift`, `SettingsView.swift`, `WorkbenchConfirmationDialog.swift`, `SchemaWorkbenchSearchShell.swift`)**:
   - Deleted `WindowKeyDownMonitor.swift` and removed all 5 mounts (`ContentView`, `SettingsView`, `SettingsShortcutsCategory`, `SchemaWorkbenchSearchToolbar`, and `WorkbenchConfirmationDialog` along with its dead `handleKey` fallback).
   - Removed `AppDelegate.keyDownMonitor` / `configurePlaybackKeyboardShortcuts()` and `MenuGate.eventMonitor` / `installMonitorIfNeeded()` / `removeMonitor()` / `routeKeyDown(_:)`, unifying blocking uncovered menu key dispatch through `MenuGate.handleKeyDown(keyCode:modifierFlags:isRepeat:)` and `hasBlockingOpenMenu`.
   - Removed `PlaybackShortcutRecorder.pressMonitor` and `PlaybackShortcutKeyEquivalentCatcher` from `SettingsShortcutsCategory.swift`, routing Settings shortcut recording through `SettingsWindow`'s `isPriorityKeyboardCaptureActive`, `onPerformKeyEquivalent`, `onKeyDown`, and `onPreDispatchMouseDown` hooks (plus stopping recording on `settingsWindowWillClose(_:)`). App menu `Cmd` shortcuts (`Cmd+,`, `Cmd+Q`, etc.) are blocked during recording, and clicks outside the recording `Shortcut Field` or leaving/closing Settings cancel recording unchanged.
   - Moved Table Batch Selection Mode single-key actions (`selectionActions`) and `Esc` exit into `AppCoordinator`'s unified Workbench keyboard routing via `WorkbenchAccessibilityCoordinator.onPerformSelectionShortcutKeyCode` and shared `resignWorkbenchInputOrSelectionOnSecondaryExit()`.

2. **Unified dual-window modal stack routing and custom `Cmd` playback key-equivalent dispatch (`CueSeekerMainWindow.swift`, `AppCoordinator+WorkbenchAccessibility.swift`, `AppCoordinator+SettingsAccessibility.swift`, `AppCoordinator+ControllerInput.swift`, `AppCoordinator+PlaybackInputRouter.swift`)**:
   - Main Window routes `.keyDown` strictly top-down: IME marked-text/cancellation guard -> uncovered blocking `MenuGate` menus -> `stackedDialog` (`Confirmation` / `TaskDetail`) -> `dialog` (`EditCover` / `ExcerptListEditor` / `Rename` / `RemoteFolder` / `FileDetail` / `Filter` / `AnkiExport` / `TaskPanel`) -> `Command Panel` -> `Playback Overlay` -> `Playback Stage` / `Workbench Page`. Extracted shared `handlePlaybackAccessibilityKeyDown(...)` in `AppCoordinator+PlaybackInputRouter.swift` to deduplicate all four playback accessibility call sites.
   - Main Window `performKeyEquivalent(with:)` invokes `handleMainWindowCommandKeyEquivalent(_:in:)` for custom `Cmd` playback bindings (when no dialog is open, no editable input is focused, no system/window key matches, and `Cmd+C` has no active text selection) ahead of disabled `Edit` menu items without system beep, and shields bare/Shift `Esc` from SwiftUI `.keyboardShortcut(.cancelAction)` so `Esc` always flows through `sendEvent`'s modal barrier.
   - Settings Window routes top-down: Shortcut Recording -> IME guard -> uncovered blocking `MenuGate` menu (`Language` / `Font` dropdowns) -> `Settings` Confirmation -> `Settings` Category Page / `Color Well` popover. Kept `AppCoordinator.handlePlaybackKeyDown(...)` intact for direct headless tests, and guarded `handlePlaybackControllerInput` against open dialogs.

3. **IME marked-text and composition-end `Esc` anti-penetration guard (`CueSeekerMainWindow.swift`, `WorkbenchNativeTextFields.swift`, `WorkbenchTextAreaInput.swift`)**:
   - Added pure-logic `IMECompositionEscapeGuard` alongside per-window `CueSeekerFieldEditor` (`fieldEditor(_:for:)` for `WorkbenchNativeSingleLineTextField`) and `WorkbenchTextAreaNativeTextView` `NSTextView.trackIMEComposition` hooks (`setMarkedText`, `unmarkText`, `insertText`) plus `doCommand(by: cancelOperation(_:))` protection.
   - Active marked text defers `.keyDown` to AppKit/TSM; `IMECompositionEscapeGuard` blocks same-beat `cancelOperation(_:)` / `onCancel` / `insertNewline(_:)` fallthrough (preserving focused inputs, `Color Well` popovers, and accessibility rings) and absorbs a single trailing synthetic cancellation `Esc` within `0.025s` while clearing immediately on text commits (`insertText`).

4. **Consolidated Tooltip dismissal/preservation and fixed Dialog non-`Select` hover rule (`WorkbenchAccessibility.swift`, `AppCoordinator+DialogAccessibility.swift`, `MenuGate.swift`, `CueSeekerMainWindow.swift`)**:
   - Removed all key-handler `TooltipCenter.shared.dismissFromUserInteraction()` calls from `WorkbenchAccessibility.swift`, `MenuGate.swift`, `AppCoordinator+SettingsAccessibility.swift`, `SettingsShortcutsCategory.swift`, `SchemaWorkbenchSearchShell.swift`, `WorkbenchConfirmationDialog.swift`, and `AppDelegate.swift`, centralizing Tooltip decisions in `CueSeekerWindow` via `AccessibilityKeyDownTooltipDecision`: visible tooltips are preserved only when `Tab`/`Shift+Tab` moves accessibility focus inside non-`Select` areas or when a non-repeat bare `Esc` clears an active accessibility focus ring; all other `.keyDown` and `performKeyEquivalent` keys dismiss tooltips at window exit.
   - Removed the stray `PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()` call from `moveDialogAccessibilityFocus` in `AppCoordinator+DialogAccessibility.swift` so Dialog `Tab`/`Shift+Tab` respects non-`Select` hover/tooltip preservation.

5. **Engineering docs and verification tests (`docs/engineering/04_architecture_rules.md`, `WorkbenchAccessibilityStateTests.swift`)**:
   - Updated `docs/engineering/04_architecture_rules.md` Section 7 to reflect the finalized unified window keyboard, key-equivalent, IME, and Tooltip architecture with zero residual key monitors.
   - Added pure-logic tests in `WorkbenchAccessibilityStateTests.swift` covering `IMECompositionEscapeGuard`, `AccessibilityKeyDownTooltipDecision`, and `MenuGate` blocking/coverage boundaries.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh` (all engineering docs): verified after edits.
- `rg -n "addLocalMonitorForEvents|addGlobalMonitorForEvents|WindowKeyDownMonitor|PlaybackShortcutKeyEquivalentCatcher" apps/macos-native/Sources/CueSeekerApp/`: only `PlaybackSubtitleFocusReel.swift:1262` (`matching: .scrollWheel`) remains.
- `swift build --package-path apps/macos-native`: passed after final code edits.
- `swift test --package-path apps/macos-native --filter "WorkbenchAccessibilityStateTests|PlaybackNormalShortcutTests|PlaybackSubtitleFocusKeyboardActionTests|ControllerInputTests|PlaybackShortcutKeymapTests|PointerHoverPressStateTests|MenuPlacementTests|SettingsSubtitleColorTests"`: 70/70 Swift Testing tests passed (0 failures, 0 skipped).
- `git diff --stat b4b6bd3..HEAD -- apps/macos-native/Sources/CueSeekerApp`: 18 files changed (`WindowKeyDownMonitor.swift` deleted; see commit stats for exact line counts).
