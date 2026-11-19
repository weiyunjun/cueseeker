# 2026-11-19 Unified Card and Table Menu Positioning and Boundary Inset

- **Covering Requirement**: `docs/human/requirements/20261119-UI-Unified Card And Table Menu Positioning And Boundary Inset.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/01_documentation_rules.md`
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Index.md`
  - `docs/human/design/ui/UI Design Rules.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Tokens.md`
  - `docs/human/design/ui/UI Components - Controls.md`
  - `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (prior baseline `1c39769`, requirement commit `a9de9ce`)

## Outcome Summary

Implemented unified card and table menu positioning, unified `8px` (`WorkbenchControlMetrics.redesignSpacing2`) boundary inset, full-page visible boundaries for table row menus and submenus in `Search` and `Excerpt` detail views, and shrink-to-fit scrolling fallback for File and Task card menus without adding standalone frameworks or managers.

### 1. Shared Menu and Submenu Placement

- Updated `apps/macos-native/Sources/CueSeekerApp/Shared/MenuPlacement.swift`:
  - Unified trailing horizontal mirror flip (`anchor.maxX - menuSize.width >= minX`) for both `0x0` right-click anchors and rectangular button anchors instead of limiting trailing flip to point anchors.
  - Added horizontal side-avoidance with gap (`anchor.maxX + gap` first, then `anchor.minX - gap - menuSize.width` if needed) when vertical edge clamping causes a button-anchored menu (`anchor.width > 0 && anchor.width < menuSize.width`) to overlap its trigger button vertically.
  - Audited other `MenuPlacement.openingFrame` callers across Settings, Playback chrome, Cue footer, Search toolbar, and Cover Summary cards to confirm compatibility.
- Updated `apps/macos-native/Sources/CueSeekerApp/Shared/MenuSubmenu.swift`:
  - Added `edgeInset: CGFloat = 0` to `MenuSubmenuGeometry.frame`, keeping default `0` behavior unchanged for existing callers such as `PlaybackChromeMoreMenu` while clamping both axes and shrinking submenu height within inset container bounds.

### 2. Unified 8px Inset and Shrink-to-Fit on Card Menus

- Updated `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchControls/WorkbenchPopoverControls.swift` to support `maximumHeight` on `WorkbenchCardMenuState` and `WorkbenchCardMenuPopover`, forwarding it to `WorkbenchPopoverPanel`.
- Updated `apps/macos-native/Sources/CueSeekerApp/Library/LibraryCardContextMenuHost.swift` to pass `edgeInset: WorkbenchControlMetrics.redesignSpacing2` (`8px`).
- Updated `apps/macos-native/Sources/CueSeekerApp/Library/WorkbenchFileView.swift` and `apps/macos-native/Sources/CueSeekerApp/Tasks/TaskPanel.swift`:
  - Extracted shared `openMenu(...)` helpers for card button and context menus.
  - Removed manual right-aligned `anchorForPlacement` overrides and passed real `anchorFrame` bounds.
  - Enabled `shrinksToFit: true` with two-pass measurement (`measuredMenuSize(for:maximumHeight:)`) and forwarded `maximumHeight` to card menu popovers while passing `edgeInset: WorkbenchControlMetrics.redesignSpacing2`.

### 3. Full-Page Table Row Menu and Submenu Boundaries

- Updated `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableMenuAndCheckboxViews.swift` to add `onLayoutSizeChange` in `SubtitleTableMenuClipView.layout()` when bounds size changes.
- Updated `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableView.swift` to add `SubtitleTablePageMenuOverlay`, `@Environment(\.subtitleTablePageMenuOverlay)` coordinator binding, and detach cleanup in `dismantleNSView`.
- Updated `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/SubtitleTableCoordinator+Menus.swift` to draw and position table row primary menus and submenus inside `menuBoundaryView` via `menuSpaceRect(fromContainerRect:)` and `menuAnchorFrameInMenuSpace(_:)` using `edgeInset: WorkbenchControlMetrics.redesignSpacing2` for both `MenuPlacement.openingFrame` and `MenuSubmenuGeometry.frame`, keeping `MenuGate`, `noteMenuPointer`, keyboard navigation, wheel freeze, and translation following aligned in the same coordinate space.
- Updated `apps/macos-native/Sources/CueSeekerApp/Shared/WorkbenchSchemaSearch/SchemaWorkbenchSearchShell.swift` to mount `SchemaWorkbenchTableMenuOverlay` above page content and page scrollbars inside the root `GeometryReader` `ZStack` and inject `.environment(\.subtitleTablePageMenuOverlay, pageMenuOverlay)`.

### 4. Pure-Logic Unit Tests

- Added `apps/macos-native/Tests/CueSeekerAppTests/MenuPlacementTests.swift` covering four-quadrant button vs point mirror flip parity, narrow-window right-column alignment, vertical-slide button side-avoidance (right and left sides plus point-anchor unchanged behavior), `shrinksToFit` and wide-anchor behavior, and `MenuSubmenuGeometry.frame` with `edgeInset: 8` and default `0`.

## Verification

- `swift build --package-path apps/macos-native`: passed (`Build complete!`).
- `swift test --package-path apps/macos-native --filter "MenuPlacementTests"`: passed (`5 tests passed after 0.001 seconds`).
- `swift test --package-path apps/macos-native --filter "MenuPlacementTests|SubtitleTableCueGeometryTests|SubtitleTableRowHeightCacheTests|SubtitleTableVirtualRowTests|SubtitleTableClipboardTests|TaskQueueStoreTests|FileRouteNavigationTests|ExcerptPresentationTests|WorkbenchPageScrollbarTests"`: passed (`97 tests passed after 0.498 seconds`).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-unified-card-and-table-menu-positioning-and-boundary-inset.md`: passed.
