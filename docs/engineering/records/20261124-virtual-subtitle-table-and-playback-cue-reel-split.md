# Virtual Subtitle Table and Playback Cue Reel Vertical Split and Bridge Cleanup (Step 5.1)

- **Covering Requirement**: `docs/human/requirements/20261124-Engineering-Virtual Subtitle Table And Playback Cue Reel Vertical Split And Bridge Cleanup.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `shadcn` (`table.tsx`), `@base-ui/react` (`scroll-area/index.parts.mjs`, `ScrollAreaRoot.mjs`, `ScrollAreaViewport.mjs`, `ScrollAreaContent.mjs`)
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Text Selection Rules.md`, `docs/human/design/ui/UI Accessibility Rules.md`, `docs/human/design/ui/UI Components - Controls.md`, `docs/human/design/ui/UI Components - Domain.md`
- **Branch / Baseline**: `main` (starting baseline `24c117c`; standalone requirement commit `dbb47cd`)

## Outcome Summary

Completed Step 5.1 vertically splitting `apps/macos-native/Sources/CueSeekerApp/Shared/SubtitleTable/` and `apps/macos-native/Sources/CueSeekerApp/Playback/SubtitleFocus/` by orthogonal responsibilities ("pure layout/measurement & reflow anchoring", "visible drawing & page-chrome hosting", and "window input, continuous text selection, hover, accessibility & menu bridging") while keeping both virtual engines strictly independent and removing dead compatibility bridges and duplicated frame-driver boilerplate.

### Module 1: `Shared/SubtitleTable/` Split and Bridge Cleanup

1. **Replaced oversized multi-concern files** (`SubtitleTableView.swift` at 1,561 lines, `SubtitleTableCoordinator+Drawing.swift` at 1,180 lines, `SubtitleTableCoordinator+SelectionAndInput.swift` at 1,976 lines deleted, and `SubtitleTableChromeAndHeaderViews.swift` at 972 lines) with single-responsibility directory-local files (~258 to 589 lines):
   - **SwiftUI Bridge & Coordinator Core**:
     - `SubtitleTableView.swift` (384 lines): `SubtitleTableView` SwiftUI `NSViewRepresentable` bridge, `SubtitleTableRowMenuPresentation`, and `SubtitleTableRowMenuHostController`.
     - `SubtitleTableCoordinator.swift` (419 lines): stored coordinator state, lifecycle (`init`/`deinit`, `attach`, `update`), scrollbar/menu bindings, and `toggleAllRowSelection`.
   - **Stateless Measurement, Cell Geometry & Reflow Anchoring**:
     - `SubtitleTableMetricsAndColumns.swift` (338 lines): column layout constants and width descriptors.
     - `SubtitleTableCoordinator+LayoutAndReflow.swift` (575 lines): column layout queries, row/body/tag height caches, row/checkbox geometry, visible row ranges, `DynamicScrollAnchor` capture/restore across width and `showsCueGroup` changes, `resizeDocument`, `reflowVisibleRows`, and scroll jumps.
     - `SubtitleTableCoordinator+CellLayout.swift` (495 lines): stateless `dataCellRect`, `rowActionButtonFrame*`, `cueStateIndicatorRect*`, text/tag fragment layout, `naturalTagLayout`, and content hover rects.
   - **Visible Drawing, Page Chrome Hosting & Partial Dirty Invalidation**:
     - `SubtitleTableCoordinator+Drawing.swift` (559 lines): `drawRows`, `drawRowsNow`, `drawRowBackground`, `drawCellTexts`, `drawIndex`, `drawTextFragments`, `drawCueStateIndicator`, `drawRowActionButton`, `drawTags`, and row/column/selection partial invalidation.
     - `SubtitleTablePageChrome.swift` (448 lines): `SubtitleTablePageChromeViewportView`, `SubtitleTablePageChrome`, `SubtitleTablePageScrollGeometry`, `SubtitleTablePageChromeHostingView`, coordinator `pageChrome` host layout, and `tableOutlineFrameInContainer`.
     - `SubtitleTableChromeAndHeaderViews.swift` (258 lines): `SubtitleTableContainerView`, `SubtitleTableOutlineOverlayView`, `SubtitleTableScrollbarOverlayView`, and `SubtitleVirtualTableDocumentView`.
     - `SubtitleVirtualTableHeaderView.swift` (524 lines): standalone virtual header view preserving `indexCheckboxRect(in:)`.
   - **Window Input, Text Selection, Menus & Accessibility**:
     - `SubtitleTableCoordinator+TextSelection.swift` (332 lines): flow selection coordination and sync/async clipboard copy.
     - `SubtitleTableCoordinator+TextHitTesting.swift` (520 lines): header/body coordinate hit-testing and multi-click selection range resolution.
     - `SubtitleTableCoordinator+Input.swift` (564 lines): occlusion checks, interactive hit tests, mouse down/drag/up, right-click handling, row selection toggles, and window notification handlers.
     - `SubtitleTableCoordinator+HoverAndAccessibility.swift` (589 lines): freeze policy, `PointerShapeProviding`, hover tracking, cue-state `Tooltip`, and `WorkbenchAccessibility` virtual range registration/reveal/activation.
     - `SubtitleTableCoordinator+Menus.swift` (329 lines): cohesive row menu presentation and actions.

2. **Removed Dead Bridges**:
   - Removed 16 unused constants from `SubtitleTableMetrics` (`dateAddedColumnWidth`, `timeColumnWidth`, `nameColumnWidth`, `languageColumnWidth`, `indexTrailingInset`, `rowVerticalInset`, `headerHorizontalInset`, `indexHeaderHorizontalInset`, `cornerRadius`, `estimatedRowHeight`, `tagHeight`, `tagHorizontalInset`, `scrollbarSize`, `scrollbarInset`, `scrollbarMinThumbLength`, `scrollbarHitSlop`) while keeping test-referenced `SubtitleTableMetrics.headerHeight` and `SubtitleVirtualTableHeaderView.indexCheckboxRect(in:)`.
   - Removed write-only `hoveredCueTextRow`, `updateHoveredCueTextRow`, `Coordinator.textDragThreshold`, `cellFullText(row:column:)`, `textForLanguageColumn(row:)`, and `scheduleResizeAfterDrawing()`.
   - Removed unreachable hover drawing/layout branches (`drawContentHoverBackground`, constant-false `isHovered` parameter on `drawTags`, `tagContentHoverRect`, and dead language tag hover branch).
   - Removed unused row-index forwarding wrappers in `SubtitleTableCoordinator+Menus.swift` (`performRowAction(_:row:)`, `copyRow(_:)`, `copyCueGroup(_:)`, `copyCellText(row:columnID:)`, `openSubtitleFile(row:)`).

### Module 2: `Playback/SubtitleFocus/` Split, Shared Frame Driver & Bridge Cleanup

1. **Replaced oversized multi-concern files** (`PlaybackSubtitleFocusReel.swift` at 1,558 lines and `PlaybackSubtitleFocusReelDocumentView.swift` at 1,360 lines) with cohesive orthogonal files (~299 to 579 lines for all split files):
   - `PlaybackSubtitleFocusReel.swift` (503 lines): `PlaybackSubtitleFocusReelRepresentable`, `PlaybackSubtitleFocusReelNSView`, `PlaybackSelectedTextMenuPresentation`, `PlaybackSelectedTextMenuHostController`, and `PlaybackSubtitleFocusReelContainerView` window-copy registry and selected-text menu anchoring/actions.
   - `PlaybackSubtitleFocusReelContainerView.swift` (485 lines): container core state, lifecycle, snapshot monotonicity guards, invalidation, document geometry synchronization, `PlaybackSubtitleFocusNativeScrollView`, and `PlaybackSubtitleFocusNativeScrollbarView`.
   - `PlaybackSubtitleFocusReelContainerView+ScrollAndMotion.swift` (579 lines): keyboard navigation animation, custom scrollbar dragging, `NSEvent` scroll-wheel monitoring and settle state machine, and motion gating.
   - `PlaybackSubtitleFocusReelDocumentView.swift` (525 lines): document core state, thin `NSView` overrides delegating to extensions, `updateContent`/`updateCollageSelection`/`updateLocalLayout`/`invalidate`, `resolveLocalPlacementsIfNeeded`, `fractionalOrdinal(afterMovingBy:from:)`, and `visibleCueCenterCapacity`.
   - `PlaybackSubtitleFocusReelDocumentView+DrawingAndFocus.swift` (451 lines): `PlaybackCueTimelineRowLayout`, `PlaybackCueTimelineLayout`, `PlaybackCollageCheckboxDrawing`, `CueFocusAnimation`, `drawContent(in:)`, `drawRowDirectly`, and timeline/collage geometry helpers.
   - `PlaybackSubtitleFocusReelDocumentView+TextSelection.swift` (363 lines): single-cue text drag selection, `PointerShapeProviding`, `handleDocumentMouseDown`/`Dragged`/`Up`, `firstEnteredLineBand`, and `selectedText`.
   - `PlaybackSubtitleFocusWheelAccumulator.swift` (400 lines): extracted shared `@MainActor final class PlaybackReelFrameDriver` (macOS 14+ 120Hz `CADisplayLink` with 120Hz `Timer` fallback) shared by `PlaybackSubtitleFocusReelPositionAnimator` and `CueFocusAnimation`.
   - `PlaybackVirtualReelContracts.swift` (299 lines) & `PlaybackCueResult.swift` (649 lines): preserved `PlaybackPlaylistReelAdapter` and `PlaybackVirtualReelItemPlacement` contracts untouched.

2. **Removed Dead Bridges**:
   - Removed unused `PlaybackSubtitleFocusReelContainerView.hasUncoveredSelection`, `PlaybackCollageCheckboxDrawing.image` and `.color`, unused `PlaybackVirtualReelDocumentView` typealias, and `PlaybackCueResultLayoutPlan.primaryFirstVisualLine`.
   - Collapsed `PlaybackVirtualReelContentAdapter` to the single 6-argument `drawItem(at:isSelected:selectionProgress:isEnabled:selectedTextRange:in:)` requirement, removing the redundant 5-argument requirement and circular default extensions.

## Verification

- `swift build --package-path apps/macos-native`: passed with exit code `0`.
- `swift test --package-path apps/macos-native --filter "SubtitleTableVirtualRowTests|SubtitleTableCueGeometryTests|SubtitleTableRowHeightCacheTests|SubtitleTextLayoutTests|SubtitleTableClipboardTests|PlaybackPlaylistReelAdapterTests|PlaybackSubtitleFocusLayoutTests|PlaybackSubtitleFocusKeyboardActionTests|WorkbenchAccessibilityStateTests"`: `Test run with 79 tests passed` (`0` failures).
- `swift test --package-path apps/macos-native --filter "SubtitleTableVirtualRowTests|SubtitleTableCueGeometryTests|SubtitleTableRowHeightCacheTests|SubtitleTextLayoutTests|SubtitleTableClipboardTests|PlaybackPlaylistReelAdapterTests|PlaybackSubtitleFocusLayoutTests|PlaybackPlaylistSourceTests|PlaybackSubtitleFocusKeyboardActionTests|WorkbenchAccessibilityStateTests"`: 86 tests passed and 3 pre-existing failures in `PlaybackPlaylistSourceTests` (`searchPlaybackPlaylistTracksAndRetainsItsWorkbenchResultRun`, `searchPlaybackPlaylistUsesTheFilteredResults`, `excerptPlaybackPlaylistReadsWorkbenchScopeOrderDirectly`, verified unchanged from `24c117c` where `AppCoordinator+PlaybackPlaylist.swift` checks `isCueInLibrary` against an empty temporary SQLite store).
- `SearchBench --headless-cold` (5-round true-cold release benchmark against user release database):
  - `大丈夫` (1468 results, 499 files): End-to-End 1st Screen Avg `161.24 ms` (Backend `56.47 ms`), Full Complete Avg `271.90 ms` (Backend `167.13 ms`).
  - `今日` (2304 results, 499 files): End-to-End 1st Screen Avg `162.71 ms` (Backend `59.26 ms`), Full Complete Avg `302.02 ms` (Backend `198.57 ms`).
  - `の` (77784 results, 638 files): End-to-End 1st Screen Avg `142.94 ms` (Backend `39.52 ms`), Full Complete Avg `569.93 ms` (Backend `466.51 ms`).
- `./scripts/verify_engineering_doc_lang.sh`: verified clean exit code `0`.
