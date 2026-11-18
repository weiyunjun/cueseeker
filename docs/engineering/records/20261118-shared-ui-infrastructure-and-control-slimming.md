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
