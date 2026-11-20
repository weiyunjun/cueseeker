# Unified Topbar Step 4: Overlay Sidebar Right-Click Shielding

- **Covering Requirement**: `docs/human/requirements/20261120-UI-Unified Topbar Sidebar Slide Animation And Overlay Right Click Shielding.md` (Step 4 of 4)
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (Step 3 commit `d8ed58c`, Step 2 commit `edda8e9`, Step 1 commit `1deb859`, standalone requirement commit `8473082`)

## Outcome Summary

Completed Step 4 of 4 for the shared unified-topbar requirement, adding local spatial occlusion checks to card right-click monitors and intercepting occluded right-click dispatch in the main window so right-clicking inside the compact-window overlay sidebar area no longer penetrates to underlying cards, search fields, or underlying controls. Preserved `MenuGate` right-click outside-dismissal modality, press/release cleanup pairing, and focus consistency, and left scroll wheel behavior, left-click behavior, Steps 1-3 topbar/sidebar layout and animations, `Settings`, and `docs/human/design/` untouched. No new modules, abstractions, synthetic UI harnesses, or test backdoors were introduced.

### Implementation Steps

1. **Card Right-Click Occlusion Filtering (`LibraryCardContextMenuHost.swift`, `WorkbenchPopoverControls.swift`)**:
   - Wired `interfaceLayers`, `layerContext.layer`, and `layerContext.sublayer` from `LibraryCardContextMenuTriggerModifier` into `LibraryCardRightClickMonitor` and its `MonitoringView` (`interfaceLayer` and `interfaceSublayer`).
   - Updated `LibraryCardRightClickMonitor.MonitoringView.handleRightMouseDown(_:)` to return `false` before visible-bounds matching, `MenuGate` routing, or `onRightClick` whenever `interfaceLayers?.isPointOccluded(event.locationInWindow, on: interfaceLayer, sublayer: interfaceSublayer) == true`, shielding `Recent`, `Library`, and `Excerpt` cards under the overlay sidebar.
   - Updated `WorkbenchCardRightClickMonitor.MonitoringView.handleRightMouseDown(_:)` in `WorkbenchPopoverControls.swift` alongside the existing `isCovered` check to also return `false` when `interfaceLayers.isPointOccluded(event.locationInWindow, on: interfaceLayer)` is `true`, shielding `File` cards under the overlay sidebar.

2. **Main Window Right-Click Interception & Boundary Verification (`CueSeekerMainWindow.swift`)**:
   - Updated the `.rightMouseDown` branch in `CueSeekerWindow.sendEvent(_:)` so when `isOccludedEvent(event)` is `true`, after clearing static text selection, clearing accessibility focus, resigning any focused text input (`if hasFocusedTextInput { _ = makeFirstResponder(nil) }`), and synchronizing `hasUserFocusedTextInput = hasFocusedTextInput`, it returns directly instead of breaking into `super.sendEvent(event)`.
   - Verified press-state and cursor-lock lifecycle pairing: `beginWindowPress(for: event)` still registers the right-button press context (`blocksAllHover = true`) before returning on `.rightMouseDown`, and the subsequent `.rightMouseUp` flows through `CueSeekerWindow.sendEvent(_:)` to `finishMouseButtonReleaseIfNeeded()`, releasing `PointerHoverSession.endPressIfNeeded(in: self, clearsHover: false)`, clearing any cursor-rect lock, and resyncing hover/pointer shape via `PointerHoverScrollState.shared.syncAfterMouseButtonReleased(atScreenLocation:)`.
   - Verified menu modality: when a right-click or dropdown menu is open in the uncovered right area, right-clicking inside the overlay sidebar causes occluded card monitors to return `false` before touching `menuGate.route(event)`, allowing `MenuGate`'s local event monitor to dismiss the open menu cleanly (`MenuOutsidePress.Decision.dismissAndForward`) before `CueSeekerWindow.sendEvent(_:)` blocks underlying dispatch.

## Verification

- `swift build --package-path apps/macos-native`: passed (`Build complete! (4.28s)`).
- `swift test --package-path apps/macos-native --no-parallel --filter "PointerHoverPressStateTests|MenuPlacementTests|WorkbenchLayoutStateTests|WorkbenchAccessibilityStateTests"`: 18 of 18 tests passed (`MenuPlacementTests`: 5 passed; `PointerHoverPressStateTests`: 6 passed; `WorkbenchAccessibilityStateTests`: 4 passed; `WorkbenchLayoutStateTests`: 3 passed).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-ui-unified-topbar-step4-overlay-sidebar-right-click-shielding.md`: passed.
