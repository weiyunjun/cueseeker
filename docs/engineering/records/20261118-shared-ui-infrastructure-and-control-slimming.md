# 2026-11-18 Step 1 Shared UI Infrastructure and Custom Control Slimming

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Shared UI Infrastructure And Custom Control Slimming.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Components - Controls.md`
- **Branch / Baseline**: `main` (requirement commit `2297d70`)

## Scope

Execute Step 1 (editable text fields and form control deduplication and slimming) within `apps/macos-native/Sources/CueSeekerApp/` while preserving Steps 2 through 4 untouched (`.subtitleTableTextSelection*Region` modifiers, `WorkbenchTextAreaScrollbarView`, and unrelated shared controls remain unchanged).

## Summary of Changes

1. **Removed Bidirectional Window-Tree Lookup in `WorkbenchSingleLineContainerOverlayView` and `CueSeekerWindow`**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchNativeTextFields.swift`: Replaced `findEnclosedTextField()`, `findTextField(in:within:)`, `enclosesField(_:)`, and custom multi-click/drag anchor tracking (`dragAnchorIndex`, `mouseDragged`) in `WorkbenchSingleLineContainerOverlayView` with `WorkbenchSingleLineFieldReference` holding weak references between `WorkbenchSingleLineContainerOverlayView` and `WorkbenchManagedSingleLineTextField`. Padding and container-edge `mouseDown` interactions now focus the enclosed field and forward a clamped `NSEvent` directly to `editor.mouseDown(with:)`, while `rightMouseDown` forwards to `focusOnRightMouseDown(atWindowPoint:)`. Preserved `trailingExclusionSize` hit-testing exclusion for `WorkbenchSearchField`'s inline clear button, `SettingsSubtitleColorField`'s `onPressRelease` popover open on release, and `FocusedTextInputCompanionSurface` inside `SettingsSubtitleColorPresetsPopover`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/CueSeekerMainWindow.swift`: Removed `findOverlay(enclosing:in:)` and updated `isPointInsideFocusedTextInput(at:)` to inspect `managedField.containerOverlay` directly via the weak link on `WorkbenchManagedSingleLineTextField`. Updated `handleRightMouseDownOnUnfocusedTextInput(with:)` and `hasFocusedTextInput` to match `any WorkbenchManagedSingleLineTextField`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchControls.swift`: Replaced `WeakTextFieldBox` in `WorkbenchSearchField` with `WorkbenchSingleLineFieldReference`, wired `fieldReference` into `WorkbenchSingleLineContainerOverlay`, and removed the unused static helper `WorkbenchSearchField.placeInsertionPointAtEnd(in:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Settings/SettingsSubtitleCategory.swift` and `apps/macos-native/Sources/CueSeekerApp/Export/AnkiExportDialog.swift`: Wired `WorkbenchSingleLineFieldReference` into `SettingsSubtitleColorField` and `AnkiExportDialog.locationRow`.

2. **Consolidated Single-Line Text Field, Secure Field, and Form Wrapper Duplication**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchNativeTextFields.swift`: Added in-place internal protocols and helpers (`WorkbenchAccessibilityTextInputHost`, `WorkbenchSingleLineEditableCell`, `WorkbenchManagedSingleLineTextField`, and `WorkbenchSingleLineInputSupport`) to unify intrinsic sizing, single-line cell configuration and selection behavior, placeholder and editor text-style application, external text synchronization with `hasMarkedText()` protection, single-click selection collapse, right-click caret placement, focus/blur editor reset, accessibility focus/unfocus, newline command filtering, and `sizeThatFits` across `WorkbenchNativeSingleLineTextField`, `WorkbenchNativeSecureTextField`, and `WorkbenchSecureSingleLineInput`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchFormControls.swift`: Consolidated `workbenchFormFieldChrome` and `workbenchDialogFormFieldChrome` into one `workbenchFormFieldChrome(hasError:isFocused:isEnabled:)` modifier, added `workbenchSingleLineFieldContainer(...)` and `WorkbenchDialogFormRow`, conformed `WorkbenchTextAreaContainerView` to `WorkbenchAccessibilityTextInputHost`, and extracted `WorkbenchAccessibilityCoordinator` helper methods (`isTextInputAccessibilityFocused`, `syncTextInputActive`, `bindTextInput`) to eliminate duplicated registration/chrome boilerplate across `WorkbenchFormTextField`, `WorkbenchFormTextArea`, `WorkbenchNumberField`, `WorkbenchDialogFormTextField`, `WorkbenchDialogFormPasswordField`, `SettingsSubtitleColorField`, and `AnkiExportDialog`.

3. **Converged Autofocus State Flags and Eliminated Timer Polling**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchNativeTextFields.swift`: Replaced the split autofocus/retry booleans and `Timer.scheduledTimer` polling loops (`hasPerformedInitialAutofocus`, `didUserInteractSinceAutofocus`, `isRetryingAutofocus`, `autofocusRetryCount`, `isSchedulingSwiftUIFocus`, `isRetryingSwiftUIFocus`) with a single `AutofocusState` state machine (`.inactive`, `.pending`, `.appliedUninteracted`, `.completed`), `didAcceptIntentionalFocus`, and one coalesced `RunLoop.main.perform(inModes: [.common])` sync path via `scheduleFocusSyncIfNeeded()`. Exposed `preservesInitialAutofocusSelection` and `preservesFocusOnWindowBecomeKey` for `WorkbenchSingleLineTextInput.updateNSView` and `CueSeekerWindow.shouldPreserveCurrentFocusOnBecomeKey`.

## Verification

- **Static check on modified scope and removed symbols**:
  - Command: `rg -n "ForTesting|Timer\.scheduledTimer|findOverlay|findTextField|findEnclosedTextField|enclosesField|placeInsertionPointAtEnd" apps/macos-native/Sources`
  - Result: exited `1` (zero matches).
- **Package, test, and app builds**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`32.86s`, zero warnings or errors in modified files).
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`0.29s`).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "SettingsStore|WorkbenchAccessibilityStateTests|WebDAVFolderDialogTests|SMBFolderDialogTests|FTPNFSFolderDialogTests|ExcerptListEditorTests|AnkiPackageExporterTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `62` of `62` tests (`0.929s`).
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "PointerShapeModelTests|SearchStoreTests|PlaybackNormalShortcutTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `44` of `44` tests (`1.352s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-shared-ui-infrastructure-and-control-slimming.md`
  - Result: exited `0`.

## Outcome

Step 1 is complete: `WorkbenchSingleLineContainerOverlayView` and `CueSeekerWindow` no longer walk the window view hierarchy or reimplement multi-click/drag selection, single-line plain and secure fields plus all five form wrappers and caller call sites share unified helpers, and autofocus polling timers are converged to deterministic run-loop mount/layout syncing. All builds and targeted pure-logic tests pass with zero warnings in modified files.

---

# 2026-11-18 Step 2 Read-Only Text Flow Selection and Cross-Region Drag-Entry Consolidation

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Shared UI Infrastructure And Custom Control Slimming.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Text Selection Rules.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
- **Branch / Baseline**: `main` (after Step 1 commit `3a4c231`)

## Scope

Execute Step 2 (read-only static text flow selection and external drag-entry consolidation) within `apps/macos-native/Sources/CueSeekerApp/` while preserving `SubtitleTableExternalTextSelectionTarget`, virtual table internals, composite business page layouts/filtering/sticky geometry, and Steps 3 and 4 untouched.

## Summary of Changes

1. **Merged External Drag-to-Select Flows and Removed Deprecated Transparent Region Markers**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchStaticTextSelectionCoordinator.swift`: Added `registerExternalSelectionTarget(_:hostView:)`, `unregisterExternalSelectionTarget(_:)`, `cancelExternalSelection(for:)`, and active external table drag session tracking (`activeExternalTableDragSession`) so `SubtitleTableExternalTextSelectionTarget` plugs directly into `CueSeekerWindow` and `WorkbenchStaticTextSelectionCoordinator`'s single external mouse-down, drag-entry threshold, originating control cancellation (`NSControl` / `NSSwitch` and `PressableButtonStyle`), and mouse-up routing via shared `externalDragDisposition(for:type:hadArmedControl:)`. Added cleanup on window resign-key and close notifications.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/SubtitleTableExternalTextSelection.swift`: Preserved `SubtitleTableExternalTextSelectionTarget` unchanged; removed `SubtitleTableExternalTextSelectionSession`, `subtitleTableExternalTextSelectionSession` environment key, `SubtitleTableExternalTextSelectionStartContext`, `SubtitleTableExternalTextSelectionStartPolicy`, `SubtitleTableExternalTextSelectionEventMonitor`, `SubtitleTableTextSelectionInteractiveView`, `SubtitleTableTextSelectionInteraction`, `SubtitleTableTextSelectionInteractiveRegionView`, `SubtitleTableTextSelectionInteractiveRegion`, `.subtitleTableTextSelectionInteractiveRegion`, `.subtitleTableTextSelectionNonInteractiveRegion`, and obsolete interactive-region hit-testing helpers (`isInteractive`, `containsInteractiveRegion`, `topmostSemanticInteraction`). Retained and slimmed `cueSeekerNativeDragRegion(isActive:)` via `CueSeekerNativeDragRegionView` and `CueSeekerNativeDragRegion` reading `interfaceLayerContext` and `isPlayerUIVisible`, with `containsActiveNativeDragRegion(atWindowPoint:in:)` used by `SubtitleTableTextSelectionHitTesting.ownsDragOrTextInputGesture`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableView.swift` and `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/SchemaWorkbenchSearchShell.swift`: Replaced `SubtitleTableExternalTextSelectionSession` binding/unbinding/cancellation in `SubtitleTableView` with `WorkbenchStaticTextSelectionCoordinator.shared` registration and cancellation, and removed the standalone `SubtitleTableExternalTextSelectionEventMonitor`, session state, and start-policy boilerplate from `SchemaWorkbenchSearchShell` while keeping shell layout and toolbar structure untouched.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableChromeAndHeaderViews.swift`: Replaced `SubtitleTableTextSelectionHitTesting.containsInteractiveRegion` in `SubtitleVirtualTableHeaderView.shouldRouteTextSelectionMouseDown(at:excluding:)` with direct checks against `indexHeaderHost`, `enclosingEnabledControl(of:)`, and `ownsDragOrTextInputGesture(...)`.
   - Removed all 29 obsolete `.subtitleTableTextSelection*Region` modifiers and `SubtitleTableTextSelectionInteractiveView` conformances across `AnkiExportDialog.swift`, `ContentView.swift`, `ExcerptListEditor.swift`, `TitlebarBackgroundView.swift`, `TaskPanel.swift`, `SettingsSubtitleCategory.swift`, `CoverSummaryCard.swift`, `SubtitleTableMenuAndCheckboxViews.swift`, `RemoteFolderDialogSharedViews.swift`, `WorkbenchFileDetailDialog.swift`, `LibraryEditCoverDialog.swift`, `LibraryRenameDialog.swift`, `CueFacetFilterPanel.swift`, `WorkbenchControls.swift`, `WorkbenchConfirmationDialog.swift`, `WorkbenchPopoverControls.swift`, `WorkbenchDialogHeader.swift`, and `WorkbenchSelectableText.swift`, while keeping the 4 `cueSeekerNativeDragRegion` call sites intact.

2. **Removed Dead Selection Helpers, Consolidated Pointer-Shape Hit Lookup, and Decoupled Viewport Occlusion Clipping**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchSelectableText.swift` and `WorkbenchStaticTextSelectionCoordinator.swift`: Removed zero-caller `WorkbenchSelectableTextNSView.selectAllText()`, `WorkbenchStaticTextSelectionCoordinator.beginSingleNodeInteraction(in:)`, and `WorkbenchStaticTextSelectionCoordinator.copyActiveSelection(to:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/AppPointerShape.swift` and `WorkbenchStaticTextSelectionCoordinator.swift`: Extracted `AppPointerShape.resolvedViewPointerShape(in:atWindowPoint:)`, shared by `AppPointerShape.surfaceShape(at:)` and `WorkbenchStaticTextSelectionCoordinator.unlockDragCursorIfNeeded`, replacing the duplicated `nonManagedWindowPointerShape(in:atWindowPoint:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchSelectableText.swift`, `WorkbenchStaticTextSelectionCoordinator.swift`, and `SubtitleTableChromeAndHeaderViews.swift`: Added the lightweight `WorkbenchSelectableTextClipViewport` protocol and conformed `SubtitleTablePageChromeViewportView` to it, decoupling `clippedVisibleWindowRect(for:)`, `resolveScrollableViewport(for:)`, and `enclosingClipViewportChild(for:)` from hardcoded `SubtitleTablePageChromeViewportView`, `SubtitleTablePageChromeHostingView`, and `SubtitleVirtualTableHeaderView` class checks.

## Verification

- **Static check on removed symbols and decoupled viewport references**:
  - Command: `rg -n "subtitleTableTextSelection|SubtitleTableTextSelectionInteractive|SubtitleTableExternalTextSelectionSession|SubtitleTableExternalTextSelectionEventMonitor|SubtitleTableExternalTextSelectionStart|containsInteractiveRegion|selectAllText|beginSingleNodeInteraction|nonManagedWindowPointerShape|WorkbenchStaticTextSelectionCoordinator.*copyActiveSelection" apps/macos-native`
  - Result: exited `1` (zero matches).
  - Command: `rg -n "SubtitleTablePageChromeViewportView|SubtitleTablePageChromeHostingView|SubtitleVirtualTableHeaderView" apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls`
  - Result: exited `1` (zero matches).
- **Package, test, and app builds**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`6.84s`, zero warnings or errors in modified files).
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`0.19s`).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "SubtitleTableClipboardTests|SubtitleTableCueGeometryTests|SubtitleTextLayoutTests|WorkbenchAccessibilityStateTests|FileDetailDialogTests|SearchStoreTests|ExcerptPresentationTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `75` of `75` tests (`1.557s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-shared-ui-infrastructure-and-control-slimming.md`
  - Result: exited `0`.

## Outcome

Step 2 is complete: `SubtitleTableExternalTextSelectionTarget` now routes through `CueSeekerWindow` and `WorkbenchStaticTextSelectionCoordinator` with `SubtitleTableExternalTextSelectionEventMonitor` and all 29 obsolete `.subtitleTableTextSelection*Region` / `SubtitleTableTextSelectionInteractiveView` sites removed, only the 4 `cueSeekerNativeDragRegion` sites retained, dead selection/copy wrappers removed, pointer-shape view-tree lookup unified in `AppPointerShape`, and `WorkbenchSelectableTextNSView` / coordinator viewport clipping decoupled via `WorkbenchSelectableTextClipViewport`. All builds and targeted pure-logic tests pass with zero warnings in modified files.


---

# 2026-11-18 Step 3 Global Pointer Hover, Cursor Shape, Freeze State, and Tooltip Consolidation

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Shared UI Infrastructure And Custom Control Slimming.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/Tooltip Usage Registry.md`
- **Branch / Baseline**: `main` (after Step 2 commit `6c5927a`)

## Scope

Execute Step 3 (global pointer hover, pointer shape, occlusion/freeze synchronization, and tooltip dead-code cleanup) within `apps/macos-native/Sources/CueSeekerApp/Shared/` while preserving Step 4 (`TableScrollbarPrimitive` and menu helper files) and unrelated module business logic untouched.

## Summary of Changes

1. **Unified Hover Delivery Gate, Session Flow, and View Modifiers in `PointerHover.swift`**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/PointerHover.swift`: Merged `PointerHoverGate` and `PointerHoverLocationGate` into a single `PointerHoverGate` over `PointerHoverValue` (`.outside`, `.hovered`, `.located(CGPoint)`), preserving `deliveredIsHovered` for existing callers (`Tooltip.swift`, `WorkbenchSelectableText.swift`).
   - Unified the duplicated `tracksLocation` branches in `PointerHoverSession` (`setFrozen(_:)`, `report(_:atWindowPoint:)`, `handleStateChanged(atWindowPoint:)`, `clearHoverForInterfaceSwitch()`, `handleViewDisappeared()`, and `PointerHoverProbeView.mouseExited(with:)`) into shared execution paths, and merged `PointerHoverModifier` and `PointerHoverLocationModifier` into one `PointerHoverModifier`.
   - Removed the redundant `isCursorHidden` property and `activeHoverListeners` dictionary (`setActiveHoverListener`, `notifyActiveHoverListeners`) from `PointerHoverScrollState`, routing active session updates directly through `PointerHoverSession` and eliminating duplicate recalculation passes during overlay close, scroll settle, and pointer movement.

2. **Converged Duplicate Suppression Origin Coordinates, Broadcasts, and Dead Tooltip Helpers**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/PointerHover.swift`: Added `wakeOriginScreenLocation`, monotonic `pointerMoveGeneration`, `capturePointerMoveCheckpoint()`, and `isHoverBlocked` on `PointerHoverScrollState` as the single global authority for the `0.5pt` pointer-wake threshold, scroll debounce (`300ms`), and cursor visibility checks.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/Tooltip.swift` and `CueSeekerMainWindow.swift`: Removed zero-caller dead helpers `TooltipShortcut.resolvedText(keymap:)` and `PlaybackShortcutKey.tooltipDisplayText`, removed `TooltipCenter.suppressedOriginScreenLocation` and unused test-injection closures, and switched `TooltipCenter` to `PointerHoverScrollState.shared.capturePointerMoveCheckpoint()` / `pointerMoveGeneration` with `notePointerMoved()`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/CardHighlightModel.swift`: Removed the duplicated `isSuppressedByKeyboard` stored field (reading `PointerHoverScrollState.shared.isSuppressedByKeyboardOrController` directly), extracted `syncCardPointerShape(_:id:baseShowsHand:followsPointer:)` and `syncForPointerStateChange()`, and consolidated the six static hover/freeze broadcasts into `syncAllForPointerStateChange(clearsFrozenHover:)` and `syncFrozenStates(in:)`, keeping `broadcastWorkbenchAccessibilitySelectedCardChanged(_:)` intact.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/MenuHighlightModel.swift`: Replaced `suppressedOriginScreenLocation` and duplicated global suppression flags with `isSuppressedByKeyboard` computed from `PointerHoverScrollState.shared.isSuppressedByKeyboardOrController` plus `initialHoverCheckpoint` (for hover-opened submenus only), collapsed static broadcasts into `syncAllForPointerMove(wasGloballySuppressed:)`, `clearInitialHoverCheckpoints()`, and `syncAllForPointerStateChange()`, and delegated `syncHoverAfterScrollSettled(positionUnderPointer:)` to `updatePointerHover(position:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/InterfaceLayerRegistry.swift`: Extracted `syncHoverFreezeStates()` to unify the five duplicated `PointerHoverSession.syncFrozenStates(in:)` and `CardHighlightModel` freeze-sync sequences across `setOpen(_:_:)`, `registerOpenMenu(ownedBy:)`, and `menuDidClose(ownedBy:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/AppCursorVisibility.swift`, `AppPointerShape.swift`, and `HoverEffectModifier.swift`: Routed `AppCursorVisibility.setHidden(_:)` solely through `PointerHoverScrollState.shared.noteCursorHiddenChanged(_:)`; replaced `pointerLocationOutside` with `isPointerOutsideOwnWindow`, delegated `reclaimAfterRealMovement()` to `reevaluate()`, and removed `noteScrollSettled()` in `AppPointerShape`; extracted `clearHoverIfBlockedOrPressed()` using `isHoverBlocked` in `PressableButtonStyle`.

## Verification

- **Static check on removed symbols**:
  - Command: `rg -n "PointerHoverLocationGate|PointerHoverLocationModifier|resolvedText\(keymap:|tooltipDisplayText|suppressedOriginScreenLocation|broadcastSelectionMovedByKeyboardOrController|broadcastClearKeyboardSuppression|broadcastPointerMoved|broadcastScrollSettled|broadcastCursorHiddenChanged|broadcastLayerFrozenChanged|setActiveHoverListener" apps/macos-native`
  - Result: exited `1` (zero matches).
- **Package, test, and app builds**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`28.98s`, zero warnings or errors in modified files).
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`0.30s`).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "WorkbenchAccessibilityStateTests|WorkbenchInvalidationTests|PlaybackSubtitleFocusSessionStoreTests|PlaybackShortcutKeymapTests|PlaybackPresentationTransitionTests|DebugInteractionLatencyProbeTests"`
  - Result: XCTest passed `7` of `7` (`0.004s`); Swift Testing passed `56` of `56` tests (`2.296s`).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-shared-ui-infrastructure-and-control-slimming.md`
  - Result: exited `0`.

## Outcome

Step 3 is complete: `PointerHover.swift` consolidates its boolean and location gates, session delivery flow, and SwiftUI modifiers; `PointerHoverScrollState` and `InterfaceLayerRegistry` act as the single sources of truth for pointer-wake coordinates, scroll debounce, cursor visibility, and layer freeze synchronization; duplicate suppression ledgers and static broadcasts in `CardHighlightModel`, `MenuHighlightModel`, and `TooltipCenter` as well as unused tooltip shortcut text helpers are removed. All builds, static checks, targeted pure-logic tests, and engineering doc language checks pass.

---

# 2026-11-18 Step 4 Overlay Scrollbar Bridge Deduplication and Popup Menu Consolidation

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Shared UI Infrastructure And Custom Control Slimming.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Components - Controls.md` (`C-04 Menus`, `C-07 Scrollbars`)
  - `docs/human/design/ui/UI Interaction Rules.md` (Section 3 menu modality, Section 4 hover and selection)
  - `docs/human/design/ui/UI Design Rules.md` (Section 4.1 scrollbar channel reservation)
- **Branch / Baseline**: `main` (after Step 3 commit `705298d`)

## Scope

Execute Step 4 (overlay `NSScrollView` scrollbar bridge deduplication and popup menu fragment consolidation) within `apps/macos-native/Sources/CueSeekerApp/Shared/` while keeping `MenuAnchorProbe.swift`, `MenuPlacement.swift`, `MenuSubmenu.swift`, virtual table layout/selection internals, and `WorkbenchScrollViewController` public/internal query and scroll callbacks intact.

## Summary of Changes

1. **Unified `NSScrollView` Overlay Scrollbar Helpers and Removed Dead Scrollbar Branches**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/TableScrollbarPrimitive.swift`: Removed the unreferenced `TableScrollbarAppearanceMode.fixedDark` enum case and `TableScrollbarOverlayView.showsInteractiveThumb` stored property, simplifying `draw(_:)`, `resolvedThumbColor(isInteractive:)`, and `drawThumb(axis:geometry:)`. Added `NSScrollView` helpers (`scrollbarVerticalOffset()`, `scrollbarVerticalOffset(visibleRect:documentView:)`, `setScrollbarVerticalOffset(_:)`, `scrollbarPresentation(axes:)`, `applyScrollbarDrag(_:)`, supporting both flipped and non-flipped `documentView`s) and `TableScrollbarOverlayView.bindScrollView(_:axes:beforeDrag:afterDrag:)` for shared viewport ratio calculation, drag write-back (`scroll(to:)` + `reflectScrolledClipView(_:)`), and freeze-aware wheel forwarding.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchScrollView.swift`: Replaced duplicated `presentation()`, `axisPresentation(...)`, `verticalOffset(...)`, and `handleDrag(_:)` inside `WorkbenchScrollViewBridge` with `TableScrollbarOverlayView.bindScrollView(...)` and the shared `NSScrollView` helpers; preserved `WorkbenchScrollViewController` (`queryPointerInDocument`, `currentOffsetY`, `currentViewportHeight`, `revealVerticalRange`, `scrollToTop`, `onVerticalScrollChange`) and fixed the unused `overlayView` binding warning in `activateIfReady()`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchTextAreaInput.swift`: Simplified `WorkbenchTextAreaScrollbarView` to bind through `bindScrollView(_:axes:beforeDrag:)` on `.vertical`, preserving text-view focusing on `mouseDown`, `rightMouseDown`, and drag start while deleting duplicated presentation and drag math.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableChromeAndHeaderViews.swift`: Deleted the redundant `SubtitleTableScrollbarMetrics` struct and simplified `SubtitleTableScrollbarOverlayView` to delegate viewport calculation, drag write-back, and wheel forwarding via `bindScrollView`, preserving `WorkbenchPageScrollbar` cross-axis reserve calculation and `scrollMetricsDidChange()` calls without touching virtual table layout or text selection internals.

2. **Consolidated Popup Menu Fragments and Removed Dead Menu Window Reader**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/MenuGate.swift`: Merged `MenuOutsidePress` (excluding the zero-caller `MenuHostWindowReader` dead code, which was deleted) and `MenuInputBarrier` directly into `MenuGate.swift`, removing `MenuOutsidePress.swift` and `MenuInputBarrier.swift`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchPopoverControls.swift`: Merged `MenuMetrics`, `MenuItemStack`, `MenuHeightCap`, and `MenuHostingView` directly into `WorkbenchPopoverControls.swift`, removing `MenuMetrics.swift` and `MenuHostingView.swift`.
   - Preserved `MenuAnchorProbe.swift`, `MenuPlacement.swift`, and `MenuSubmenu.swift` as clean, separate files.

## Verification

- **Static check on removed symbols and files**:
  - Command: `rg -n "fixedDark|showsInteractiveThumb|MenuHostWindowReader|SubtitleTableScrollbarMetrics" apps/macos-native`
  - Result: exited `1` (zero matches).
- **Package, test, and app builds**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`5.46s`, zero warnings or errors in modified files).
  - Command: `swift build --package-path apps/macos-native --product CueSeeker`
  - Result: exited `0` (`0.28s`).
- **Targeted headless pure-logic tests (no window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "WorkbenchPageScrollbarTests|PlaybackMediaSelectionTests|SubtitleTableRowActionMenuTests|WorkbenchAccessibilityStateTests|SettingsStorePlaybackTests"`
  - Result: XCTest `0` of `0`; Swift Testing passed `21` of `21` tests (`0.110s`, zero tests matched `SubtitleTableRowActionMenuTests`, which is not a test suite in the current repository).
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-shared-ui-infrastructure-and-control-slimming.md`
  - Result: exited `0`.

## Outcome

Step 4 and the full four-step shared UI infrastructure and custom control slimming requirement (`docs/human/requirements/20261118-Engineering-Shared UI Infrastructure And Custom Control Slimming.md`) are complete. All three `NSScrollView` overlay scrollbar bridges (`WorkbenchScrollViewBridge`, `WorkbenchTextAreaScrollbarView`, and `SubtitleTableScrollbarOverlayView`) share one flipped/non-flipped helper path in `TableScrollbarPrimitive.swift`, dead scrollbar/menu symbols (`fixedDark`, `showsInteractiveThumb`, `SubtitleTableScrollbarMetrics`, `MenuHostWindowReader`) are deleted, and the four single-purpose menu fragment files (`MenuOutsidePress.swift`, `MenuInputBarrier.swift`, `MenuMetrics.swift`, `MenuHostingView.swift`) are consolidated into `MenuGate.swift` and `WorkbenchPopoverControls.swift`. All builds, static checks, targeted pure-logic tests, and engineering documentation checks pass; end-to-end UI behavior remains ready for human acceptance.
