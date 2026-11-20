# Unified Window Modal Keyboard Barrier and Escape / Controller Stack Routing (Step 1.3)

- **Covering Requirement**: `docs/human/requirements/20261120-Engineering-Unified Window Modal Keyboard Barrier And Escape Controller Stack Routing.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `@base-ui/react/floating-ui-react/hooks/useDismiss.mjs` (lines 71-107 `hasBlockingChild('__escapeKeyBubbles')` and lines 90-94, 147-161 composition `Escape` isolation adapted to native synchronous AppKit dispatch), `FloatingTree.mjs`, `@shadcn/ui` `dialog.tsx` / `alert-dialog.tsx` / `command.tsx`
- **Referenced Design Documents**: `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Accessibility Rules.md`, `docs/human/design/playback/Controller.md`
- **Branch / Baseline**: `main` (Step 1.2b baseline `b4b6bd3`, standalone requirement commit `3317798`, initial implementation `e3ea75a`, simplified review pass on `main`)

## Outcome Summary

Replaced all remaining scattered keyboard and shortcut-recording monitors across CueSeeker with unified dual-window keyboard and key-equivalent barriers (`CueSeekerMainWindow` and Settings `CueSeekerWindow`), consolidated all 7 scattered key-handler `TooltipCenter.shared.dismissFromUserInteraction()` calls into the window dispatch boundary under the non-`Select` preservation rule, and simplified the review pass by removing web-style IME wrappers, per-keystroke accessibility table traversals, shortcut-recorder closure glue, and double-layered window forwarding wrappers.

### Implementation Changes

1. **Eliminated all remaining `.keyDown` and shortcut-recording local monitors (`WindowKeyDownMonitor.swift`, `MenuGate.swift`, `AppDelegate.swift`, `SettingsShortcutsCategory.swift`, `SettingsStore.swift`, `SettingsView.swift`, `ContentView.swift`, `WorkbenchConfirmationDialog.swift`, `SchemaWorkbenchSearchShell.swift`)**:
   - Deleted `WindowKeyDownMonitor.swift` and removed all 5 mounts (`ContentView`, `SettingsView`, `SettingsShortcutsCategory`, `SchemaWorkbenchSearchToolbar`, and `WorkbenchConfirmationDialog` along with its dead `handleKey` fallback).
   - Removed `AppDelegate.keyDownMonitor` / `configurePlaybackKeyboardShortcuts()` and `MenuGate.eventMonitor` / `installMonitorIfNeeded()` / `removeMonitor()` / `routeKeyDown(_:)`, simplifying `MenuGate.hasBlockingOpenMenu` and `MenuInputBarrier.passesKey(isShortcut:)` (removing the dead `isFromAnotherWindow` parameter).
   - Removed `PlaybackShortcutRecorder.pressMonitor` and `PlaybackShortcutKeyEquivalentCatcher`, moving `PlaybackShortcutRecorder` ownership directly onto `SettingsStore.shortcutRecorder` (`isShortcutRecording` computed from `shortcutRecorder.isRecording`). Deleted the 3 forwarding closures (`onShortcutRecorderKeyDown`, `onShortcutRecorderMouseDown`, `onStopShortcutRecording`), `.onAppear`/`.onChange` glue in `SettingsShortcutsCategory`, and `CueSeekerWindow.isPriorityKeyboardCaptureActive`. `PlaybackShortcutRecorder.start(...)` clears window `firstResponder`, settings focus, and `activeSubtitleColorPopover`; `AppDelegate` routes `onPreDispatchMouseDown`, `onPerformKeyEquivalent`, and `settingsWindowWillClose` directly to `settings.shortcutRecorder`.
   - Moved Table Batch Selection Mode single-key actions (`selectionActions`) and `Esc` exit into `AppCoordinator`'s unified Workbench keyboard routing via `WorkbenchAccessibilityCoordinator.onPerformSelectionShortcutKeyCode` and shared `resignWorkbenchInputOrSelectionOnSecondaryExit()`.

2. **Flattened single-layer dual-window modal stack routing and eliminated per-keystroke reconcile overhead (`CueSeekerMainWindow.swift`, `AppCoordinator+WorkbenchAccessibility.swift`, `AppCoordinator+SettingsAccessibility.swift`, `AppCoordinator+DialogAccessibility.swift`, `AppCoordinator+ControllerInput.swift`, `AppCoordinator+PlaybackInputRouter.swift`)**:
   - Flattened `handleMainWindowKeyDown(_:in:)` and `handleSettingsWindowKeyDown(_:)` into single-layer top-down routers (deleting redundant forwarding wrappers `handleDialogKeyDown`, `handleWorkbenchPageKeyDown`, `handleSettingsDialogKeyDown`, `handleSettingsWindowKeyEquivalent`, `handleSettingsPageKeyDown`, `handleSettingsDialogControllerInput`, `handlePlaybackMenuKeyDown`, and `keyDownOutcome`).
   - Eliminated unconditional per-keystroke `reconcile*` calls during typing (which previously traversed all virtual `SubtitleTableView` rows on every keystroke in Search) and removed duplicate inner/outer `reconcile*` calls across Dialog, Settings Dialog, Playback, and Controller input. Focus reconciliation now runs once ahead of `wasAccessibilityActive` lookup only on bare non-repeat `Esc` (`keyCode == 53`), using `reconcilesAccessibilityFocus: !isBareEsc` on `handlePlaybackKeyDown`.
   - Preserved `CueSeekerMainWindow`'s `performKeyEquivalent(with:)` custom `⌘` playback dispatch (`handleMainWindowCommandKeyEquivalent(_:in:)`) and bare/Shift `Esc` shielding from SwiftUI `.keyboardShortcut(.cancelAction)`, and guarded `handlePlaybackControllerInput` against open dialogs.

3. **Synchronous AppKit IME marked-text protection (`CueSeekerMainWindow.swift`, `WorkbenchNativeTextFields.swift`, `WorkbenchTextAreaInput.swift`)**:
   - Removed the browser-style `IMECompositionEscapeGuard`, `CueSeekerFieldEditor`, `customFieldEditor`, `fieldEditor(_:for:)`, `NSTextView.trackIMEComposition`, and `WorkbenchTextAreaNativeTextView` `setMarkedText`/`unmarkText`/`insertText` overrides in favor of a single synchronous window flag `CueSeekerWindow.isDispatchingMarkedTextKeyDown` scoped around `super.sendEvent(_:)` when `event.type == .keyDown && hasUncoveredMarkedText()`.
   - When active marked text is present, `CueSeekerWindow.sendEvent(_:)` forwards directly to TSM while `WorkbenchSingleLineInputSupport.handleCommand` and `WorkbenchTextAreaNativeTextView.doCommand(by:)` check `isDispatchingMarkedTextKeyDown` to block same-beat `cancelOperation(_:)` / `onCancel` / `insertNewline(_:)` / `moveUp(_:)` / `moveDown(_:)` fallthrough after `unmarkText()`.

4. **Consolidated Tooltip dismissal/preservation and fixed Dialog non-`Select` hover rule (`WorkbenchAccessibility.swift`, `AppCoordinator+DialogAccessibility.swift`, `MenuGate.swift`, `CueSeekerMainWindow.swift`)**:
   - Centralized Tooltip dismissal at `CueSeekerWindow` dispatch exit via `AccessibilityKeyDownTooltipDecision`: visible tooltips are preserved only when `Tab`/`Shift+Tab` moves accessibility focus inside non-`Select` areas or when a non-repeat bare `Esc` strictly clears an active accessibility focus ring; all other `.keyDown` and `performKeyEquivalent` keys dismiss tooltips.
   - Removed the stray `PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()` call from `moveDialogAccessibilityFocus`.

5. **Engineering docs and verification tests (`docs/engineering/04_architecture_rules.md`, `WorkbenchAccessibilityStateTests.swift`)**:
   - Updated `docs/engineering/04_architecture_rules.md` Section 7 to reflect the synchronous IME guard, direct `SettingsStore.shortcutRecorder` ownership, single-layer modal keyboard routing, and bare-`Esc` reconcile discipline.
   - Removed obsolete `IMECompositionEscapeGuard` tests from `WorkbenchAccessibilityStateTests.swift` and retained concise pure-logic coverage for `AccessibilityKeyDownTooltipDecision`, `MenuGate` / `MenuInputBarrier.passesKey(isShortcut:)`, and accessibility/modal `Esc` peeling.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh` (all engineering docs): verified after edits.
- `rg -n "addLocalMonitorForEvents|addGlobalMonitorForEvents|WindowKeyDownMonitor|PlaybackShortcutKeyEquivalentCatcher|IMECompositionEscapeGuard|CueSeekerFieldEditor" apps/macos-native/`: only `PlaybackSubtitleFocusReel.swift:1262` (`matching: .scrollWheel`) remains.
- `swift build --package-path apps/macos-native`: passed after final code edits.
- `swift test --package-path apps/macos-native --filter "WorkbenchAccessibilityStateTests|PlaybackNormalShortcutTests|PlaybackSubtitleFocusKeyboardActionTests|ControllerInputTests|PlaybackShortcutKeymapTests|PointerHoverPressStateTests|MenuPlacementTests|SettingsSubtitleColorTests|PlaybackLibraryOverlayTests"`: all filtered headless pure-logic suites passed with 0 failures and 0 skipped.
- `git diff --stat b4b6bd3..HEAD -- apps/macos-native/Sources/CueSeekerApp`: verified net reduction well below the `-110` line cumulative threshold relative to `b4b6bd3`.
