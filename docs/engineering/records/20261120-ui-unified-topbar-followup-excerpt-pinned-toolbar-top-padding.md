# Unified Topbar Follow-up: Excerpt Pinned Toolbar Top Padding

- **Covering Requirement**: `docs/human/requirements/20261120-UI-Unified Topbar Sidebar Slide Animation And Overlay Right Click Shielding.md` (Follow-up)
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (commit `7a22434`)

## Outcome Summary

Updated the `Excerpt` detail page chrome in `apps/macos-native/Sources/CueSeekerApp/Excerpt/WorkbenchExcerptTableView.swift` so that when `SchemaWorkbenchSearchToolbar` pins to the top of the viewport during vertical scroll, it retains `WorkbenchControlMetrics.redesignWorkbenchPageTopPadding` (`12px`, `--spacing-3`) of opaque `WorkbenchRedesignColors.bgSurface` top padding above the toolbar while preserving the `24px` (`redesignCoverSummaryToolbarGap`) unscrolled visual gap between `CoverSummaryCard` and the toolbar (`12px + 12px`). Left `WorkbenchControlMetrics.redesignCoverSummaryToolbarGap`, `SchemaWorkbenchStyle.pinnedToolbarHeight`, `SubtitleTableView.swift`, `SubtitleTableChromeAndHeaderViews.swift`, `docs/human/`, and all other pages untouched, without introducing new modules, abstractions, synthetic UI harnesses, or test backdoors.

### Implementation Steps

1. **Split Cover-to-Toolbar Gap in `WorkbenchExcerptTableView.swift`**:
   - In `excerptDetailPageChrome(for:)`, split `WorkbenchControlMetrics.redesignCoverSummaryToolbarGap` (`24px`) into `pinnedTopPadding = WorkbenchControlMetrics.redesignWorkbenchPageTopPadding` (`12px`) and `scrollableBottomPadding = max(0, WorkbenchControlMetrics.redesignCoverSummaryToolbarGap - pinnedTopPadding)` (`12px`).
   - Added `.padding(.top, pinnedTopPadding)` to `SchemaWorkbenchSearchToolbar` inside the `VStack(spacing: 0)` wrapped by `.background(WorkbenchRedesignColors.bgSurface)` so both default search mode and batch selection mode receive an opaque surface-colored `12px` top strip when pinned, cleanly obscuring scrolled-past cover summary and table rows behind it.
   - Replaced `WorkbenchControlMetrics.redesignCoverSummaryToolbarGap` with `scrollableBottomPadding` in `scrollableHeader`'s `.padding(.bottom, ...)` and `scrollableHeaderHeight`, preserving the exact `12px + 12px = 24px` unscrolled spacing and keeping `excerptEmptyHint`'s `topChromeHeight` unchanged.
   - Added `pinnedTopPadding` to `pinnedHeaderHeight` and `pinnedHeaderHeightForWidth` so `SubtitleTablePageScrollGeometry` keeps scroll pinning thresholds, sticky header positioning, and row scroll offsets synchronized.

## Verification

- `swift build --package-path apps/macos-native`: passed (`Build complete! (5.55s)`).
- `swift test --package-path apps/macos-native --no-parallel --filter "ExcerptLifecycleAndInvalidItemsTests|ExcerptPresentationTests|SubtitleTableCueGeometryTests"`: 33 of 33 tests passed (`ExcerptLifecycleAndInvalidItemsTests`: 14 passed; top-level tests in `ExcerptPresentationTests.swift`: 8 passed; `SubtitleTableCueGeometryTests`: 11 passed).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-ui-unified-topbar-followup-excerpt-pinned-toolbar-top-padding.md`: passed.
