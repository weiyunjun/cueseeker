# 2026-11-18 Step 4 Cleanup of Virtual Subtitle Table and Search Shell Test Backdoors

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Diagnostic Probes And Production Test Backdoor Cleanup.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-step commit `9102c97`)

## Scope

Execute Step 4 of the diagnostic probes and production test backdoor cleanup requirement across `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/`, `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/SubtitleTableExternalTextSelection.swift`, and the single caller line inside `apps/macos-native/Sources/CueSeekerApp/Shared/AppPointerShape.swift`. Step 5 playback overlay and shared general control backdoors (including `AppPointerShape.resetForTesting()` itself) and `docs/human/` remain untouched.

## Summary of Changes

1. **Removed the Virtual Subtitle Table Testing Extension**:
   - Deleted `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableCoordinator+Testing.swift` (`581` lines).

2. **Removed Production Test Backdoors and Test-Only Counters from Virtual Table and Search Shell Files**:
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableView.swift`: Removed `SubtitleTableActiveTextDragState.resetForTesting()`, the internal counter properties `measurementComputeCount`, `drawnRowCount`, and `textSelectionInvalidationCount`, and the `#if DEBUG` flag `didInvalidateForSystemColorsChangeForTesting`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/AppPointerShape.swift`: Removed only the `SubtitleTableActiveTextDragState.resetForTesting()` call inside `AppPointerShape.resetForTesting()`, leaving `AppPointerShape.resetForTesting()` for Step 5.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableCoordinator+Drawing.swift`: Removed the `drawnRowCount += 1` and `measurementComputeCount += 1` increments.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableCoordinator+SelectionAndInput.swift`: Removed the `#if DEBUG` assignment `didInvalidateForSystemColorsChangeForTesting = true` and both `textSelectionInvalidationCount += 1` increments.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableChromeAndHeaderViews.swift`: Removed `handleHeaderHoverForTesting(windowPoint:)`, `textInteractionOverlayForTesting()`, `selectionHeaderIsVisibleForTesting()`, `sequenceHeaderIsVisibleForTesting()`, `headerBackgroundColorForTesting()`, and `shouldRouteTextSelectionMouseDownForTesting(at:)`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableRowSelectionState.swift`: Removed `trackedIndexCountForTesting`.
   - `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/SubtitleTableExternalTextSelection.swift`: Removed `routeForTesting(_:)` and `startContextForTesting(atWindowPoint:)`.

## Verification

- **Static backdoor scan**:
  - Command: `rg -n "ForTesting" apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/ apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/`
  - Result: zero matches.
- **Package and test target build**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: exited `0` (`Build complete! (35.79s)`).
- **Main app and benchmark product builds**:
  - Command: `swift build --package-path apps/macos-native --product CueSeeker && swift build --package-path apps/macos-native --product SearchBench`
  - Result: exited `0` (`CueSeeker` in `0.28s`, `SearchBench` in `0.26s`).
- **Targeted headless pure-logic tests (zero window popups)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "SubtitleTableVirtualRowTests|TableSandboxRowSelectionStateTests"`
  - Result: XCTest ran `0` tests (`0` failures); Swift Testing passed `26` tests (`6` in `SubtitleTableVirtualRowTests`, `20` in `TableSandboxRowSelectionStateTests`) in `0.002s` with `0` failures.
- **Engineering documentation language check**:
  - Command: `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-clean-virtual-subtitle-table-test-backdoors.md`
  - Result: exited `0`.

## Outcome

Step 4 is complete: `SubtitleTableCoordinator+Testing.swift` and all `*ForTesting` hooks and test-only counters in `Shared/SubtitleTable/` and `Shared/WorkbenchSchemaSearch/` are removed, the builds and targeted headless pure-logic tests pass cleanly, and the Step 5 boundary (`AppPointerShape.resetForTesting()` and remaining playback/shared controls) stays intact.
