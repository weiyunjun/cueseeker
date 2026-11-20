# Unified Topbar Step 3: Unified Sidebar Container and Horizontal Slide Animation

- **Covering Requirement**: `docs/human/requirements/20261120-UI-Unified Topbar Sidebar Slide Animation And Overlay Right Click Shielding.md` (Step 3 of 4)
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Tokens.md`, `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (Step 2 commit `edda8e9`, Step 1 commit `1deb859`, standalone requirement commit `8473082`)

## Outcome Summary

Completed Step 3 of 4 for the shared unified-topbar requirement, consolidating the wide-window docked sidebar and compact-window overlay sidebar into a single sliding sidebar container positioned directly beneath the `45px` Workbench topbar and clipped within the window bounds. Preserved `AppTopbarLayout`'s `isDockedSidebarVisible`, `functionRegion`, `regionLeadingEdge`, and `rowLeadingInset` logic, preserved the `18d7990` zero-reflow playback enter/exit path (`workbenchLeadingInset` and persistent sidebar mounting across playback presentation in wide mode), left `LibraryCardContextMenuHost.swift`, `WorkbenchPopoverControls.swift`, and `CueSeekerMainWindow.swift` untouched for Step 4, and left Steps 1-2 topbar visuals, `Settings`, and `docs/human/design/` untouched. No new modules, abstractions, or test backdoors were introduced.

### Implementation Steps

1. **Removed Overlay Sidebar Slot from Topbar (`AppTopbarLayout.swift`, `ContentView.swift`)**:
   - Removed the `OverlaySidebarContent` generic parameter, `isOverlaySidebarVisible` property, and `overlaySidebar` slot from `AppTopbarLayout`, sizing `AppTopbarLayout` strictly to `WorkbenchControlMetrics.redesignWorkbenchTopbarHeight` (`45px`) while retaining `isDockedSidebarVisible`, `functionRegion`, `regionLeadingEdge`, `rowLeadingInset`, and `sidebarToggleHandleX` intact.
   - Removed `isOverlaySidebarVisible` and the `overlaySidebar` closure from `AppTopBar` in `ContentView.swift`, keeping `.interfaceSublayer(.overlaySidebar)` on `sidebarToggle`.

2. **Unified Sliding Sidebar Container & Layer Ordering (`ContentView.swift`)**:
   - Added `AppShellLayout.sidebarZIndex = 2` (strictly above `mainWorkspace` at `0` and below `AppTopBar` at `AppShellLayout.topBarZIndex = 3` when `!hidesWorkbenchChrome`, and positioned at `zIndex = 0` beneath playback `mainWorkspace` at `zIndex = 1` with `.opacity(0)`, `.allowsHitTesting(false)`, and `.accessibilityHidden(true)` when `hidesWorkbenchChrome` is `true`).
   - Added `ContentRootView.sidebarContainer(isVisible:isOverlay:hidesWorkbenchChrome:)` mounted for `isSidebarContainerVisible = isWorkbenchDockedSidebarVisible || isOverlaySidebarVisible`, padded top by `AppShellLayout.topBarHeight`, framed to `AppShellLayout.sidebarWidth` inside a full-width `.clipped()` container, and animated uniformly with `.transition(.move(edge: .leading))` without `.opacity` ghosting (driven by the existing `0.18s` `easeInOut` transaction in `toggleWorkbenchSidebarVisibilityFromUser()`).
   - Preserved `mainWorkspace(workbenchLeadingInset: isWorkbenchDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0, workbenchTopInset: AppShellLayout.topBarHeight)` and kept wide-window `AppSidebar` mounted across playback enter/exit (`18d7990` zero-reflow path).

3. **Overlay Chrome & Occlusion Region Lifecycle (`ContentView.swift`)**:
   - Applied the trailing `1px` `WorkbenchRedesignColors.borderMuted` divider and `WorkbenchRedesignColors.shadowPopover` shadow conditionally inside `sidebarContainer` only when `isOverlaySidebarVisible` is `true`, keeping `AppSidebar` structural identity stable across `840px` width crossings.
   - Kept `.interfaceSublayer(.overlaySidebar)` on the sidebar view and placed `WindowOcclusionRegionProbe(isActive: isOverlay, interfaceLayers: appState.interfaceLayers)` inside the persistent `sidebarContainer` wrapper so `"overlaySidebar"` occlusion is cleared immediately whenever `isOverlaySidebarVisible` becomes `false` (collapsing the overlay sidebar, crossing the `840px` threshold into docked mode, or entering playback).

## Verification

- `swift build --package-path apps/macos-native`: passed (`Build complete! (5.61s)`).
- `swift test --package-path apps/macos-native --no-parallel --filter "WorkbenchLayoutStateTests|WorkbenchAccessibilityStateTests|WorkbenchInvalidationTests|PlaybackPresentationTransitionTests|PlaybackReturnContextTests"`: 25 of 26 tests passed (`WorkbenchLayoutStateTests`: 3 passed; `WorkbenchAccessibilityStateTests`: 4 passed; `WorkbenchInvalidationTests`: 8 passed; `PlaybackPresentationTransitionTests`: 9 passed; `PlaybackReturnContextTests`: 1 passed, 1 pre-existing failure).
  - Observed pre-existing failure in `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench()` (`PlaybackReturnContextTests.swift:63`): expects `app.workbenchLayout.route.history == [.search, .recent]`, while fresh `WorkbenchLayoutState` instances default their initial route to `.file` (`[.file, .recent]`). Left `PlaybackReturnContextTests.swift` untouched per Step 3 boundaries.
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-ui-unified-topbar-step3-unified-sidebar-slide-animation.md`: passed.
