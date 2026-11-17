# 2026-11-18 Step 1 Pruning of Window, Hover, Menu, Tooltip, and Scrollbar UI Simulation Tests

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Simulated UI Window And Interaction Test Suite Pruning.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-requirement baseline `036d8c6`, requirement commit `2d5a8bc`)

## Scope

Execute Step 1 (P0) of the test-suite pruning requirement: inspect the 23 targeted test files under `apps/macos-native/Tests/CueSeekerAppTests/`, remove all window, focus, pointer-hover, layer-freeze, cursor-shape, menu-popover, tooltip/toast, scrollbar-drag, `NSWindow`/`NSHostingView`/`NSEvent` simulation, and `ForTesting` probe-counter tests while preserving purely headless persistence or Store data-isolation assertions where present, and synchronize the `--skip` list in `docs/engineering/02_git_workflow.md` and `docs/engineering/06_testing_rules.md`. Production source files under `apps/macos-native/Sources/`, unrelated test suites, and `docs/human/` remained untouched.

## Summary of Changes

1. **Whole-File Removals (20 files, `-8,085` lines)**:
   - Pointer hover, layer freeze, and cursor shape (6 files):
     - `PointerHoverGateTests.swift` (`-597`)
     - `PointerShapeModelTests.swift` (`-77`)
     - `CueSeekerPointerEventRouterTests.swift` (`-44`)
     - `InterfaceLayerFreezeTests.swift` (`-248`)
     - `CardHighlightModelTests.swift` (`-398`)
     - `MenuHighlightModelTests.swift` (`-375`)
   - Custom menus, tooltips, and toasts (9 files):
     - `MenuInputBarrierTests.swift` (`-261`)
     - `MenuPanelHeightTests.swift` (`-238`)
     - `MenuPlacementTests.swift` (`-208`)
     - `LibraryCardMenuPlacementTests.swift` (`-239`)
     - `FileCardMenuTests.swift` (`-346`)
     - `TaskCardMenuTests.swift` (`-664`)
     - `PlaybackMoreMenuTests.swift` (`-635`)
     - `TooltipTests.swift` (`-825`)
     - `ToastTests.swift` (`-271`)
   - Custom scrollbars, window focus isolation, and panel refresh-counter integration (5 files):
     - `WorkbenchScrollViewTests.swift` (`-352`)
     - `TableScrollbarPrimitiveTests.swift` (`-202`)
     - `PlaybackChromeVisibilityModelTests.swift` (`-412`)
     - `PlaybackPageFocusIsolationTests.swift` (`-226`)
     - `CueGroupRefreshScopeIntegrationTests.swift` (`-1,467`)

2. **Pruned Headless State Exceptions & Retained Store Invalidation Suite (3 files)**:
   - `WorkbenchPageScrollbarTests.swift` (`725` -> `152` lines, net `-573`): removed `AppKit`/`SwiftUI`, all 8 scrollbar/window/toolbar/`NSHostingView` layout tests, and view helpers; retained only `libraryAndExcerptOverviewStoresFilterSortPersistAndFreezeUntilReappearance` under `@Suite struct WorkbenchPageScrollbarTests`, covering headless `LibraryStore`/`ExcerptStore` overview search, sort order, `UserDefaults` persistence (`excerpt_overview_sort_order`), and mutation-reload freeze flags.
   - `WorkbenchLayoutStateTests.swift` (`416` -> `131` lines, net `-285`): removed `AppKit`/`SwiftUI`, compact-window sidebar width collapse tests, shell width constant checks, adaptive header frame geometry, UI label checks, and the `NSHostingView` shadow bitmap test; retained only `WorkbenchLayoutState` `UserDefaults` persistence, legacy `"library"` mode migration, session-only route fields, `route.objectWillChange` non-invalidation, and `goBack`/`goForward` history stack tests under `@Suite @MainActor struct WorkbenchLayoutStateTests`.
   - `WorkbenchInvalidationTests.swift` (`357` lines, unchanged): verified statically that all 8 tests contain zero `NSWindow`, `NSHostingView`, `NSEvent`, hover, cursor, menu, scrollbar, or `ForTesting` probe-counter assertions and exclusively verify Store reload deferral, Store hydration readiness, held route reconciliation, missing-library error state, folder-removal isolation, and SQLite auxiliary metadata invalidation.

3. **Engineering Documentation Skip-List Sync (`docs/engineering/02_git_workflow.md`, `docs/engineering/06_testing_rules.md`)**:
   - Removed `PointerHoverGateTests`, `CueGroupRefreshScopeIntegrationTests`, and `PlaybackPageFocusIsolationTests` from the legacy window-popping `--skip` list in both documents, leaving only the not-yet-pruned `DebugE2EControllerTests` and `WorkbenchInputControlsTests`.

## Verification

- **Headless full test-target build (after final edit)**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: `Build complete! (7.35s)` with exit code `0` and zero warnings in the retained files.
- **Targeted headless pure-logic test execution (after final edit, zero windows)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "WorkbenchPageScrollbarTests|WorkbenchLayoutStateTests|WorkbenchInvalidationTests|SearchQueryPlannerTests|LibraryRouteSnapshotReuseTests"`
  - Result: `22` of `22` tests passed in `0.262s` (`Workbench Invalidation Handling`: 8/8, `WorkbenchLayoutStateTests`: 3/3, `WorkbenchPageScrollbarTests`: 1/1, `SearchQueryPlannerTests`: 7/7, `LibraryRouteSnapshotReuseTests`: 3/3).
- **Engineering doc language check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/02_git_workflow.md docs/engineering/06_testing_rules.md docs/engineering/records/20261118-prune-window-hover-menu-tooltip-and-scrollbar-ui-tests.md`.
- **Scope check**:
  - `git status --short` and `git diff --stat` confirm `apps/macos-native/Sources/`, `docs/human/`, and all test files outside the 23-file Step 1 list are untouched, with a net reduction of `8,943` lines across the Step 1 test files (`+243` / `-9,186`).

## Outcome

All Step 1 (P0) UI and interaction simulation tests are removed or pruned down to purely headless Store/persistence state assertions, the engineering `--skip` lists are synchronized, and both the full test-target build and targeted headless pure-logic runs pass with zero window popups.
