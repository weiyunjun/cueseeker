# 2026-11-19 Table Header Selection Hover and Date Formatter Reuse

- **Covering Requirement**: `docs/human/requirements/20261119-Performance-Table Header Selection Hover And Date Formatter Reuse.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Components - Controls.md` (`C-06.2`, `C-06.3`)
  - `docs/human/design/ui/UI Layouts - Workbench.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
- **Branch / Baseline**: `main` (prior baseline `af43585`, requirement commit `c057df9`)

## Outcome Summary

Eliminated per-row `rowProvider` scans during table header hover evaluation, accessibility target discovery, and row index drawing, and replaced per-call `ISO8601DateFormatter` / `DateFormatter` allocations in table and excerpt list date formatting with lock-protected shared formatters without introducing standalone frameworks or extra abstractions.

### Implementation Steps

1. **Snapshot Precomputation and Display Index Mapping (`SubtitleTableRowModelStore.swift`)**:
   - Extended `TableSandboxRowsSnapshot` to store precomputed `selectableRowCount` and `hasSelectableRows` alongside `unavailableRows`, skipping dictionary allocation when `unavailableRows` is empty and keeping `displayIndex(forRow:)` O(1) (`index + 1`) within `0..<loadedReferenceCount`.
2. **Header Selection State and Table Coordination (`SubtitleTableRowSelectionState.swift`, `SubtitleTableView.swift`, `SubtitleTableCoordinator+Drawing.swift`)**:
   - Added an optional `selectableRowCount: Int? = nil` parameter to `TableSandboxRowSelectionState.headerState(rowCount:unselectableRows:selectableRowCount:)` so callers with precomputed counts skip iterating `unselectableRows`.
   - Added `hasSelectableRows` and `unselectableRows` to `SubtitleTableView.Selection`, plus `displayIndexProvider` on `SubtitleTableView`, `SubtitleTableView.Configuration`, and `SubtitleTableView.Coordinator`.
   - Updated `canToggleSelectionForRendering()` to resolve in O(1) from `selection.hasSelectableRows` (falling back to `selection.unselectableRows` checks without invoking `rowProvider`), updated `accessibilityTargets()` to check `selection.unselectableRows.contains(row)` instead of invoking `rowProvider(row)`, refreshed header state when `hasSelectableRows` changes, and updated `displayIndex(forRow:model:)` to consult `displayIndexProvider` before falling back.
3. **Search and Excerpt Workbench Wiring (`WorkbenchExcerptTableView.swift`, `WorkbenchSearchView.swift`)**:
   - Passed `displayIndexProvider`, `selectableRowCount`, `hasSelectableRows`, and `unselectableRows` into `SubtitleTableView` and `tableSummary` in both `WorkbenchExcerptTableView` and `WorkbenchSearchView`.
4. **Thread-Safe Date Formatter Reuse (`SubtitleTableRowModelStore.swift`, `WorkbenchExcerptTableView.swift`)**:
   - Added a `private enum SharedExcerptDateFormatters` guarded by `NSLock` with shared `ISO8601DateFormatter` and `en_US_POSIX` `DateFormatter` instances (`"yyyy-MM-dd HH:mm:ss"` and `"yyyy-MM-dd"`), updating `formatter.timeZone` only when changed.
   - Updated `tableSandboxExcerptDateAddedDisplayText(for:timeZone:)` (both `String` and `Date` overloads) and `excerptListCreatedDateDisplayText(for:timeZone:)` (via `tableSandboxExcerptDateOnlyDisplayText(for:timeZone:)`) while preserving existing `timeZone` support and non-ISO8601 fallback behavior.
5. **Pure-Logic Unit Tests (`TableSandboxRowModelStoreTests.swift`, `TableSandboxRowSelectionStateTests.swift`)**:
   - Added pure-logic tests covering `TableSandboxRowsSnapshot` selectable counts, `hasSelectableRows`, `displayIndex(forRow:)` on empty/available/mixed/all-unavailable snapshots, `headerState(rowCount:selectableRowCount:)`, timezone formatting and fallbacks, and concurrent multi-timezone formatting calls.

## Verification

- `swift build --package-path apps/macos-native`: passed (`9.31s`, zero warnings in modified files).
- `swift test --package-path apps/macos-native --no-parallel --filter "TableSandbox|SubtitleTableVirtualRow|ExcerptPresentation"`: passed (`46` Swift Testing tests in `0.549s`, `0` failures).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-table-header-selection-hover-and-date-formatter-reuse.md`: run before committing.
