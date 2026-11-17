# 2026-11-18 Step 3 Pruning of Virtual Subtitle Table Window, Event, and Probe Simulation Tests

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Simulated UI Window And Interaction Test Suite Pruning.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-Step-3 commit `dc45360`, requirement commit `2d5a8bc`)

## Scope

Execute Step 3 (P2) of the test-suite pruning requirement across the 11 targeted test files under `apps/macos-native/Tests/CueSeekerAppTests/`: remove pure virtual-table UI interaction, style, selection-state, and text-decoration simulation files, strip all `NSWindow`/`NSScrollView`/`SubtitleTableCoordinator`/`CueSeekerHostingView`/`RunLoop`/`NSEvent`/`UIInvalidationProbe`/`ForTesting` harnesses from `SubtitleTableVirtualRowTests.swift` and the retained peripheral suites, and preserve only pure mathematical column-layout, row-height formula, line-wrapping, height-cache, and sparse batch-selection tests. Production files under `apps/macos-native/Sources/` (including `SubtitleTableCoordinator+Testing.swift` and `SubtitleTableRowSelectionState.swift`), unrelated test files, `docs/human/`, and the `--skip` list in `docs/engineering/` remained untouched.

## Summary of Changes

1. **Whole-File Removals (6 files, `-2,316` lines)**:
   - Group 1 pure UI interaction simulation suites (3 files, `-1,924` lines):
     - `SubtitleTableExternalTextSelectionTests.swift` (`-920` lines: cross-row pointer drag selection and hit-testing simulation)
     - `SubtitleTableRowActionMenuTests.swift` (`-702` lines: row context menu and submenu hover/keyboard simulation)
     - `SubtitleTableScrollbarMetricsTests.swift` (`-302` lines: window/scroll-view overlay mouse drag and scroll-wheel simulation)
   - Group 3 pure visual style, box-selection UI state, and text decoration suites (3 files, `-392` lines):
     - `SubtitleTableTagStyleTests.swift` (`-59` lines: tag chip visual insets and `NSColor` hex token checks)
     - `SubtitleTableTextSelectionStateTests.swift` (`-150` lines: table text drag-selection UTF-16 cell-range UI state tests with no independent domain data semantics; TSV/HTML copy integration remains covered in `SubtitleTableClipboardTests.swift`)
     - `SubtitleTextLayoutDecorationTests.swift` (`-183` lines: pixel-aligned hover underlines, pointer hit-testing, hover union rects, and header/body selection-box alignment tests)

2. **Pruned Pure-Logic Suites (5 files, `+906` / `-6,413` diff lines, net `-5,507` file lines)**:
   - `SubtitleTableVirtualRowTests.swift` (`5,454` -> `154` lines, net `-5,300`): removed `AppKit`/`SwiftUI`, `NSWindow`/`NSScrollView`/`SubtitleTableCoordinator`/`CueSeekerHostingView`/`RunLoop`/`NSEvent`/`NSPasteboard`/`NSImage`/`UIInvalidationProbe` tests, all `ForTesting` probe-counter assertions, all test fixture helpers, and the duplicated `SubtitleVirtualRowHeightCache` test (already covered in `SubtitleTableCueGeometryTests.swift`); retained the 6 pure `SubtitleTableColumnLayout` minimum-width, weighted redistribution, narrow expansion, hidden-column exclusion, wide-document ratio, and `rowMeasurementLayoutKey` tests under `@Suite struct SubtitleTableVirtualRowTests`.
   - `SubtitleTableCueGeometryTests.swift` (`305` -> `255` lines, net `-50`): replaced `AppKit` with `CoreGraphics`, removed `subtitleCueTypographyVisuallyCentersGlyphsInsideFixedLineHeights` (visual glyph centering and selection-box rects) and UI hover-padding/font-token checks (`redesignTableCellHoverPaddingY`, `fontSize`, `fontWeight`), consolidated the documented height constants (`48`, `12`, `4`, `24`, `20`) into `subtitleCueGeometryUsesDocumentedHeightConstants`, and grouped all 11 pure row-height (`max(48, H_max + 24)`), hard/wrapped visual line-count, and sparse `SubtitleVirtualRowHeightCache` tests under `@Suite struct SubtitleTableCueGeometryTests`.
   - `SubtitleTableRowHeightCacheTests.swift` (`244` -> `247` lines, net `+3`): verified zero `ForTesting` or UI dependencies, replaced `AppKit` with `CoreGraphics`, and grouped all 8 cache hit/miss, column-width/content/identity invalidation, prune, retain, and sparse row-index tests under `@Suite struct SubtitleTableRowHeightCacheTests`.
   - `SubtitleTextLayoutTests.swift` (`231` -> `73` lines, net `-158`): removed redundant short-text uncapped duplicate, UTF-16 pointer hit-testing and `selectionRects` tests, font/color visual hierarchy checks, and 5-digit index centering checks; retained uncapped multi-line body height (`maximumNumberOfLines == 0`) and fixed `20pt` per-line stacking across hard line breaks and soft-wrapped lines under `@Suite @MainActor struct SubtitleTextLayoutTests`.
   - `TableSandboxRowSelectionStateTests.swift` (`319` -> `317` lines, net `-2`): removed all 5 `trackedIndexCountForTesting` backdoor assertions and grouped all 20 pure `TableViewportAnchor` and `TableSandboxRowSelectionState` toggle, select-all, range, shift-click, clamp, shift, and unselectable-row tests under `@Suite struct TableSandboxRowSelectionStateTests`.

## Verification

- **Headless full test-target build (after final test edit)**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: `Build complete! (34.36s)` with exit code `0` and zero warnings in the 5 retained test files.
- **Sequential targeted headless pure-logic test execution (after final test edit, zero windows)**:
  - Executed `swift test --package-path apps/macos-native --no-parallel --filter <Suite>` individually for all 5 retained Step 3 suites (`47` of `47` tests passed):
    - `SubtitleTableVirtualRowTests`: `6` of `6` passed (`0.002s`)
    - `SubtitleTableCueGeometryTests`: `11` of `11` passed (`0.110s`)
    - `SubtitleTableRowHeightCacheTests`: `8` of `8` passed (`0.001s`)
    - `SubtitleTextLayoutTests`: `2` of `2` passed (`0.058s`)
    - `TableSandboxRowSelectionStateTests`: `20` of `20` passed (`0.001s`)
  - Related pure-logic table regression check (`SubtitleTableClipboardTests|TableSandboxRowModelStoreTests`): `23` of `23` passed (`0.069s`).
- **Engineering doc language check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-prune-virtual-subtitle-table-window-and-probe-tests.md`.
- **Scope check**:
  - `git diff HEAD -- apps/macos-native/Sources/ docs/human/` returned `0` lines; only the 11 Step 3 test files and this implementation record were changed, yielding a net reduction of `7,823` lines across the 11 test files (`8,869` -> `1,046` lines).

## Outcome

All Step 3 (P2) virtual subtitle table window, event, style, decoration, and `ForTesting` probe simulation tests are removed or pruned down to purely headless column-layout, row-height formula, line-wrapping, height-cache, and batch-selection checks, and both the full test-target build and all targeted pure-logic suites pass silently with zero window popups.
