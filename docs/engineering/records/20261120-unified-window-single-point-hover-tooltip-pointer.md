# Unified Window Single-Point Hit Test Hover, Tooltip, And Pointer Derivation (Step 1.1)

- **Covering Requirement**: `docs/human/requirements/20261120-Engineering-Unified Window Single Point Hit Test Hover Tooltip And Pointer Derivation.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Accessibility Rules.md`
- **Branch / Baseline**: `main` (initial baseline `a816d51`, standalone requirement commit `14e2f03`)

## Outcome Summary

Unified single-point hit testing, hover coordination, tooltip delay-group state, and pointer-shape derivation across both `CueSeekerMainWindow` and the independent `Settings` window (+1354 / -1051 lines across 17 production files, net +303 lines; +135 / -9 lines in 1 pure-logic test file; +49 / -42 lines in `docs/engineering/04_architecture_rules.md`). Removed all per-view `assumesMouseInside` / `NSTrackingArea` rebuilds, removed `PointerShapeModel.handCardsUnderPointer`, eliminated non-managed cursor-rect lock bypasses and Settings `fallbackInterfaceLayers`, removed `TooltipCenter`'s private `NSEvent.addLocalMonitorForEvents`, and left Step 1.2a (`MenuGate` press-capture refactor), Step 1.2b (`SubtitleTable` / `PlaybackCollagePreview` / `PlaybackChrome` internals), and Step 1.3 (`WindowKeyDownMonitor` / key routing) untouched.

### Implementation Steps

1. **Per-window isomorphic `AppPointerShape` controller & single `.activeAlways` root tracking (`apps/macos-native/Sources/CueSeekerApp/Shared/AppPointerShape.swift`, +452 / -268; `apps/macos-native/Sources/CueSeekerApp/App/AppDelegate.swift`, +11 / -1)**:
   - Replaced single-window static state and `PointerShapeModel.handCardsUnderPointer` with `AppPointerShape.WindowController` attached to both `CueSeekerMainWindow` (`preservesNativeIBeamDuringHoverSuppression: false`) and the independent `Settings` `CueSeekerWindow` (`preservesNativeIBeamDuringHoverSuppression: true`), deriving `.arrow`, `.grab`, or `.iBeam` strictly from single-point hit testing (`surfaceShape(in:at:)`), modal-menu I-beam rules, active hand cards/sessions, and active text drags.
   - Installed a single `.activeAlways` root `NSTrackingArea` in `CueSeekerHostingView` when `window?.contentView === self`, forwarding `mouseEntered` / `mouseMoved` / `mouseExited` to `CueSeekerWindow` without per-view tracking area churn.
   - Separated exposed-window ownership (`NSWindow.windowNumber(at:belowWindowWithWindowNumber: 0) == window.windowNumber`, clearing covered windows' stale hover and tooltips) from active cursor ownership (`NSApp.isActive && isExposedOwner`, yielding OS cursor control on `Cmd+Tab` while keeping exposed visual hover and tooltips intact).
   - Updated `rectCursor(for:)`, `reset(in:)`, `reevaluate(in:)`, and `restate(in:)` call sites across `MenuGate.swift`, `SettingsAboutCategory.swift`, `WorkbenchNativeTextFields.swift`, `WorkbenchSelectableText.swift`, `SubtitleTableChromeAndHeaderViews.swift`, and `PlaybackSubtitleFocusReelDocumentView.swift`, and removed the parallel drag-cursor-lock mechanism from `WorkbenchStaticTextSelectionCoordinator.swift` (-105 / +38 lines).

2. **Physical displacement filtering, two-phase single-point hover evaluation, and unified card hover lookup (`apps/macos-native/Sources/CueSeekerApp/Shared/PointerHover.swift`, +409 / -283; `apps/macos-native/Sources/CueSeekerApp/Shared/CardHighlightModel.swift`, +43 / -148; `apps/macos-native/Sources/CueSeekerApp/Shared/CueSeekerMainWindow.swift`, +73 / -67)**:
   - Extracted `PointerDisplacementGate` (`wakeMovementThreshold = 0.5`) and recorded `scrollWakeOriginScreenLocation` in `PointerHoverScrollState.noteScrolled()` so zero-delta scroll-reflow pseudo-moves keep the `300ms` scroll lock intact while physical pointer movement (`>= 0.5pt`) breaks trackpad momentum/scroll suppression immediately.
   - Replaced `PointerHoverProbeView`'s `assumesMouseInside` / `NSTrackingArea` lifecycle with pure geometric layout/visibility hooks (`viewDidMoveToWindow`, `viewDidHide`, `viewDidUnhide`, `setFrameSize`, `setFrameOrigin`) triggering coalesced `evaluateWindow(...)` checks.
   - Implemented two-phase Leave-then-Enter `PointerHoverSession.evaluateWindow(...)` and `evaluateExposedWindows(...)`, clearing all sessions no longer owning the single pointer coordinate before delivering entries and reading card `.grab` status directly via `CardHighlightModel.hasActiveHandCard(in:)` instead of string-set registration.
   - Consolidated `CueSeekerWindow.sendEvent(_:)` and removed `CueSeekerMainWindow`'s duplicate `sendEvent(_:)` override plus `lockCursorRectsForPressIfNeeded` / `endPressCursorRectsLockIfNeeded` bypasses.

3. **Window-driven `TooltipDelayGroupState` & Settings `interfaceLayers` unification (`apps/macos-native/Sources/CueSeekerApp/Shared/Tooltip.swift`, +271 / -148; `apps/macos-native/Sources/CueSeekerApp/Settings/SettingsView.swift`, +1 / -2; `SettingsSubtitleCategory.swift`, +3 / -8; `SettingsLanguageCategory.swift`, +2 / -7)**:
   - Extracted `TooltipHoveredTarget` and `TooltipDelayGroupState` (`FloatingDelayGroup`-aligned shared `isInstantPhase` skip window and `pointerMoveGeneration` wake suppression), removed `TooltipCenter`'s `NSEvent.addLocalMonitorForEvents` monitor and `willClose` observer, and drove show, instant switch, and dismissal directly from `CueSeekerWindow.sendEvent`, `AppDelegate.keyDownMonitor`, `PointerHoverScrollState.noteScrolled()`, and exposed-window checks.
   - Deleted `ownedInterfaceLayers` and `fallbackInterfaceLayers` from `SettingsView`, `SettingsSubtitleCategory`, and `SettingsLanguageCategory` so Settings views share `appState.settingsInterfaceLayers`.

4. **Pure-logic tests & engineering rules sync (`apps/macos-native/Tests/CueSeekerAppTests/PointerHoverPressStateTests.swift`, +135 / -9; `docs/engineering/04_architecture_rules.md`, +49 / -42)**:
   - Replaced the obsolete `handCardsUnderPointer` unit test with pure-logic tests covering single-point `PointerShapeModel` (Main vs Settings suppression, menu modality, text drag), `PointerDisplacementGate`, `PointerHoverScrollState` scroll lock break on `>= 0.5pt` movement, and `TooltipDelayGroupState` skip-window transitions.
   - Synced Section 7 of `docs/engineering/04_architecture_rules.md` to match the single-point window-unified architecture.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/04_architecture_rules.md docs/engineering/records/20261120-unified-window-single-point-hover-tooltip-pointer.md`: passed.
- `swift build --package-path apps/macos-native`: passed.
- `swift test --package-path apps/macos-native --no-parallel --filter "PointerHoverPressStateTests|MenuPlacementTests|WorkbenchAccessibilityStateTests|WorkbenchInvalidationTests"`: 27 tests passed across 4 suites (`MenuPlacementTests` 6, `PointerHoverPressStateTests` 9, `WorkbenchAccessibilityStateTests` 4, `Workbench Invalidation Handling` 8), 0 failures.
