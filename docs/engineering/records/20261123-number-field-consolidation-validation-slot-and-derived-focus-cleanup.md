# Number Field Draft Consolidation, Validation Slot Unification, and Derived Focus Cleanup (Step 2.7)

- **Covering Requirement**: `docs/human/requirements/20261123-Engineering-Number Field Draft Clamping Consolidation Validation Slot Unification And Derived Focus Cleanup.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `@base-ui/react` (`NumberFieldRoot.mjs`, `NumberFieldInput.mjs`, `FieldRoot.mjs`, `FieldControl.mjs`)
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Text Selection Rules.md`, `docs/human/design/ui/UI Accessibility Rules.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (Step 2.6 baseline `5ac0eea`; requirement commit `9a0b802`)

## Outcome Summary

Implemented Step 2.7 across `WorkbenchFormControls.swift`, `WorkbenchNativeTextFields.swift`, `WorkbenchTextAreaInput.swift`, `WorkbenchControls.swift`, Settings views, modal dialogs, and `AppCoordinator` helpers with zero `@FocusState` remaining under `apps/macos-native/Sources/` and a net reduction of production code across 16 modified source files, while preserving all 48 `§2.4` truth-table behaviors (`S-01 ~ S-21`, `F-01 ~ F-27`).

### Implementation Changes

1. **`WorkbenchNumberField` (`C-01.4`) consolidation and external value synchronization**:
   - Consolidated `WorkbenchNumberField` around `@Binding var value: Int`, `minimum: Int`, `maximum: Int`, `placeholder: String = ""`, `unit: String? = nil`, and `settingsInputKind: SettingsTextInputKind? = nil`, backed by pure value type `WorkbenchNumberField.DraftState` (`effectiveDraft(currentValue:isFocused:)`, `applyEdit(_:minimum:maximum:)`, `commit(currentValue:minimum:maximum:)`, `syncExternalValue(_:isFocused:)`), `filterIntegerDraft(_:)`, and `normalizeIntegerDraft(_:maximum:)`.
   - Preserved IME marked-text isolation during candidate composition, ASCII `0-9` filtering stopping at the first `.` or newline, immediate clamping above `maximum` (and integer overflow), live write-back within `[minimum, maximum]` without clobbering typed leading zeros while focused, retention of empty or `< minimum` drafts during typing, `onSubmit: nil` (`F-27`), and canonical normalization / clamping / empty restoration on `onEditingEnded` and `onDisappear`.
   - Synced external `value` mutations immediately in both unfocused and focused states (only ignoring the field's own typing echo), and scoped `unfocusAllTextInputs(in: .settings, inWindow: ...)` to `interfaceLayers?.window` / `settingsInterfaceLayers.window` before `restoreDefaultSubtitleStyle()` so `Restore Defaults` resets invalid focused drafts cleanly without affecting the main window (`F-22`).
   - Deleted external draft/focus state (`gapDraft`, `isGapFieldFocused`, `normalizeGapDraft`, `applyGapDraftChange`, `commitGapDraft`, `syncGapDraftFromStore`, and `.onAppear/.onDisappear/.onChange` glue) from `SettingsPlayCategory.swift` and deleted the duplicate `SettingsSubtitleNumberField` struct from `SettingsSubtitleCategory.swift`.

2. **`SettingsSubtitleColorField` (`C-02.3`) single-focus cleanup**:
   - Removed `@FocusState private var isFocused: Bool`, `.onChange(of: isFocused)`, `.onChange(of: draft)`, and `focus:` bridging in `SettingsSubtitleColorField` (`SettingsSubtitleCategory.swift`), retaining a single native focus state (`isNativeFocused`), `onEditingEnded: commitDraft`, `.onDisappear` fallback commit/unregistration, and all existing pure static hex helpers (`presetHexColors`, `normalizeDraft`, `resolveHexEdit`, `parseRGB`, `hexString`, `hexMatchesColor`), while preserving `F-06`, `F-07`, `F-26`, and `F-27`.

3. **Validation slot unification, `AnkiExportDialog` row folding, and full `@FocusState` removal**:
   - Unified `WorkbenchValidationMessage` with `reservesLine: Bool = true`, `expandsToMaxWidth: Bool = true`, and `minWidth: CGFloat? = nil`; switched `SettingsShortcutsCategory.swift` to `reservesLine: false, expandsToMaxWidth: false, minWidth: SettingsShortcutsMetrics.fieldWidth` while preserving its leftward width behavior and vertical alignment guide.
   - Generalized `WorkbenchDialogFormRow` and `WorkbenchDialogFormTextField<TrailingAccessory: View>` with an optional `trailingAccessory` builder (plus convenience `EmptyView` initializer), replacing `AnkiExportDialog.locationRow` and routing `AnkiExportDialog.clearInputFocus()` through `workbenchAccessibility?.unfocusAllTextInputs(in: .dialog, inWindow: ...)`.
   - Removed all `@FocusState` properties and derived focus `.onChange` glue across all 9 remaining callers (`LibraryRenameDialog.swift`, `ExcerptListEditor.swift` including `focusFirstErrorIfNeeded()`, `WebDAVFolderDialog.swift`, `SMBFolderDialog.swift`, `FTPFolderDialog.swift`, `NFSFolderDialog.swift`, `AnkiExportDialog.swift`, `SettingsPlayCategory.swift`, and `SettingsSubtitleCategory.swift`).
   - Removed `FocusState<Bool>.Binding`, `wantsFocusFromSwiftUI`, `needsPendingFocusSync`, `syncSwiftUIFocus`, `lastObservedSwiftUIFocus`, `getFocus`, and `setFocus` bridging across `WorkbenchFormControls.swift` (including `extension WorkbenchAccessibilityCoordinator`), `WorkbenchNativeTextFields.swift`, `WorkbenchTextAreaInput.swift`, and `WorkbenchControls.swift`, while retaining `AutofocusState` on `WorkbenchNativeSingleLineTextField` and registering owner-token `.onDisappear` `unregisterTextInput` cleanup on form controls.
   - Added `AppCoordinator.remoteDialogValidationTextInput(forValidationMessageKey:)` and wired validation error focus routing (`workbenchAccessibility.focusTextInput(.dialog(invalidInputKind))`) in `AppCoordinator+RemoteFolderDialogs.swift` for `.invalid_address` and `.invalid_port`.

## Verification

- `rg -n "@FocusState|FocusState<" apps/macos-native/Sources/`: 0 matches.
- `swift build --package-path apps/macos-native`: succeeded with 0 errors (`Build complete!`).
- `swift test --package-path apps/macos-native --filter "SingleLineInputSupportTests|SettingsSubtitleColorTests|SettingsStorePlaybackTests|WorkbenchAccessibilityStateTests|WorkbenchNumberFieldTests|ExcerptListEditorTests|WebDAVFolderDialogTests|SMBFolderDialogTests|FTPNFSFolderDialogTests|AnkiPackageExporterTests"`: 55 Swift Testing tests passed (`Test run with 55 tests passed`), 0 failures, 0 skipped.
- `./scripts/verify_engineering_doc_lang.sh`: exited cleanly with code 0 across `docs/engineering/`.
