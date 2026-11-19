# 2026-11-19 Intercept Table Selection Click Before Exact Results Ready

- **Covering Requirement**: `docs/human/requirements/20261119-Bug-Intercept Table Selection Click Before Exact Results Ready.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Components - Controls.md`
  - `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (prior baseline `e0fdfa6`, requirement commit `b2961a4`)

## Outcome Summary

Unified the `canEnterSelectionMode` readiness guard across all table selection click handlers (`toggleRowSelection(_:)`, `shiftSelectRow(_:)`, and `toggleAllRowSelection()`) in both `WorkbenchSearchView` and `WorkbenchExcerptTableView`, preventing premature selection or batch-selection mode entry while exact results are still loading without altering `#` header or row `#` hover rendering in `SubtitleTableView`.

### Implementation Steps

1. **Shared Selection-Click Gating Helper (`SchemaWorkbenchSearchShell.swift`)**:
   - Added `schemaWorkbenchApplyRowSelectionClick(canEnterSelectionMode:rowSelection:isSelectionMode:rowCount:mutate:)` next to `schemaWorkbenchCanEnterSelectionMode(hasExactResultSet:selectableRowCount:)`.
   - When `canEnterSelectionMode` is `false`, the helper returns `false` without mutating `rowSelection` or `isSelectionMode`. When `true`, it runs the selection mutation and synchronizes `isSelectionMode` with `rowSelection.selectedCount(rowCount:)`.
2. **Search and Excerpt Table Wiring (`WorkbenchSearchView.swift`, `WorkbenchExcerptTableView.swift`)**:
   - Routed `toggleRowSelection(_:)`, `shiftSelectRow(_:)`, and `toggleAllRowSelection()` in both views through a local `applySelectionClick` helper backed by `schemaWorkbenchApplyRowSelectionClick(...)`, returning early before updating `workbenchAccessibility.isTableInSelectionMode` or persisting selection when `canEnterSelectionMode` is `false`.
   - Verified `SubtitleTableView` hover rendering (`canToggleSelectionForRendering()`, header `#`, and row `#` checkbox drawing) remains untouched, and confirmed accessibility activations of `.tableHeaderCheckbox` and `.tableRowCheckbox` (`activateAccessibilityTarget(_:)` -> `toggleAllRowSelection()` / `toggleRowCheckboxFromMouse(row:)`) flow through the same gated callbacks.
3. **Pure-Logic Unit Tests (`SchemaWorkbenchCountSummaryTests.swift`)**:
   - Added `schemaWorkbenchApplyRowSelectionClickInterceptsWhenNotReady()` and `schemaWorkbenchApplyRowSelectionClickUpdatesSelectionAndModeWhenReady()` covering unready interception (`toggle`, `shiftClick`, `toggleAll`) and ready-state selection/mode transitions without synthetic windows or production test hooks.

## Verification

- `swift build --package-path apps/macos-native`: passed (`4.28s`, zero warnings in modified files).
- `swift test --package-path apps/macos-native --no-parallel --filter "TableSandbox|SchemaWorkbench"`: passed (`39` Swift Testing tests in `0.073s`, `0` failures).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-intercept-table-selection-click-before-exact-results-ready.md`: verified below before commit.
