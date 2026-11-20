# Unified Topbar Step 2: Workbench Unified Topbar, Button States, and Page Top Padding

- **Covering Requirement**: `docs/human/requirements/20261120-UI-Unified Topbar Sidebar Slide Animation And Overlay Right Click Shielding.md` (Step 2 of 4)
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Tokens.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Components - Domain.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (Step 1 commit `1deb859`, standalone requirement commit `8473082`)

## Outcome Summary

Completed Step 2 of 4 for the shared unified-topbar requirement, covering the Workbench static topbar height and color unification, fixed `Sidebar Toggle` placement, overlay-surface tri-state interaction colors across topbar controls and `TaskCountBadge`, `12px` top page padding alignment, and minimum sidebar top offset below the `45px` topbar. Preserved `functionRegion`, `regionLeadingEdge`, and `rowLeadingInset` horizontal alignment rules, left sidebar slide-animation unification for Step 3, left card right-click shielding in `CueSeekerMainWindow.swift` for Step 4, and left Step 1 playback changes, `Settings`, and `docs/human/design/` untouched. No new modules, abstractions, or test backdoors were introduced.

### Implementation Steps

1. **Workbench Topbar Height, Surface Color, and Page Top Padding Tokens (`WorkbenchControlMetrics.swift`, `WorkbenchRedesignTokens.swift`)**:
   - Updated `WorkbenchControlMetrics.redesignWorkbenchTopbarHeight` from `54` to `45` so `AppShellLayout.topBarHeight` matches `redesignWindowControlsBandHeight` and `redesignAppTopbarHeight`.
   - Updated `WorkbenchControlMetrics.redesignWorkbenchPageTopPadding` and `WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding` from `redesignSpacing1` (`4`) to `redesignSpacing3` (`12`) to align the top of Workbench page content and Cover Summary detail pages with `redesignAppSidebarVerticalPadding` (`12`).
   - Updated `WorkbenchRedesignColors.NS.appTopbarBg` from Light `#FFFFFF` / Dark `#1C1C1F` to Light `#F6F7F9` / Dark `#111113`, matching `appSidebarBg`.

2. **Unified Workbench Topbar and Fixed `Sidebar Toggle` (`AppTopbarLayout.swift`, `ContentView.swift`)**:
   - Removed the docked-sidebar split-background overlay inside `AppTopbarLayout.topbarBand` so the `45px` topbar renders as a full-width continuous bar in `appTopbarBg`.
   - Fixed `AppTopbarLayout.sidebarToggleHandleX` to the collapsed leading position (`isAppFullscreen ? AppShellLayout.modeControlsOuterPadding : AppShellLayout.collapsedLeadingToggleX`), keeping `Sidebar Toggle` stationary and vertically centered in the `45px` band while preserving `functionRegion`, `regionLeadingEdge`, and `rowLeadingInset` behavior untouched.
   - Updated `sidebarToggle`, `backButton`, `forwardButton`, and `TopbarAppEntries` inside `AppTopBar` (`ContentView.swift`) to use `WorkbenchRedesignColors.overlaySurfaceShortcutButtonHoverBg` and `overlaySurfaceShortcutButtonPressedBg`, and configured `TopbarAppEntries` with `overlaySurfaceKeycapBg`, `overlaySurfaceKeycapHoverBg`, and `overlaySurfaceKeycapPressedBg` for tri-state `TaskCountBadge` styling.

3. **Minimum Sidebar Top Offset Adaptation (`ContentView.swift`, `AppTopbarLayout.swift`)**:
   - Changed `AppSidebar` top padding from `redesignWindowControlsBandHeight + redesignAppSidebarVerticalPadding` to `redesignAppSidebarVerticalPadding` (`12`).
   - Offset both the wide-window `AppSidebar` in `ContentRootView` and the compact-window `overlaySidebar` in `AppTopbarLayout` downward by `.padding(.top, AppShellLayout.topBarHeight)` (`45`), and removed the redundant top `TitlebarBackgroundView` overlay from `AppTopBar`'s `overlaySidebar` slot without altering sidebar mounting or transition behavior.

## Verification

- `swift build --package-path apps/macos-native`: passed (`Build complete! (11.91s)`).
- `swift test --package-path apps/macos-native --no-parallel --filter "WorkbenchLayoutStateTests|WorkbenchAccessibilityStateTests|WorkbenchInvalidationTests|TaskQueueStoreTests"`: 52 of 52 tests passed (`TaskQueueStoreTests`: 37 passed; `WorkbenchAccessibilityStateTests`: 4 passed; `WorkbenchInvalidationTests`: 8 passed; `WorkbenchLayoutStateTests`: 3 passed).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-ui-unified-topbar-step2-workbench-unified-topbar-and-page-padding.md`: passed.
