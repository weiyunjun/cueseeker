# 2026-11-19 Control Press Text Selection Boundary and Hijack Cleanup

- **Covering Requirement**: `docs/human/requirements/20261119-UI-Control Press Text Selection Boundary And Hijack Cleanup.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Index.md`
  - `docs/human/design/ui/UI Text Selection Rules.md`
  - `docs/human/design/ui/UI Interaction Rules.md`
  - `docs/human/design/ui/UI Design Rules.md`
- **Branch / Baseline**: `main` (prior code baseline `ec59dae`, requirement commit `a0013c4`)

## Outcome Summary

Removed the legacy mid-press control-to-text-selection hijack and `NSSwitch` rollback machinery, unified interactive-control text-selection exclusion at the press boundary (`Step 1 of 4`), tightened `SubtitleTable` header/index/action/selection-mode boundaries without breaking clicks, and achieved a net reduction of `348` lines of production Swift code (`200` insertions, `548` deletions across `17` files).

### Implementation Steps

1. **Removed Legacy Control-Hijack & Modal Tracking Redirection**:
   - `CueSeekerMainWindow.swift`: removed `TrackedControlMouseSession`, `trackedControlSession`, `lastHandledModalTrackingEventIdentity`, `modalTrackingEventMonitor`, `beginTrackedControlMouseSessionIfNeeded(for:)`, `endTrackedControlMouseSession()`, `restoreCancelledTrackedSwitchStateIfNeeded()`, `evaluateTrackedControlModalEvent(_:)`, `cancelTrackedControlInSession(_:)`, custom `trackEvents` / `nextEvent` overrides, and `.redirect` handling in `sendEvent(_:)`.
   - `SubtitleTableExternalTextSelection.swift`: removed `offscreenMouseLocation`, `offscreenMouseEvent(from:type:locationInWindow:)`, and `cancelOriginatingControlPress(hitView:control:in:triggerEvent:)`, and replaced `enclosingEnabledControl(of:)` with `enclosingControl(of:)` so disabled `NSControl` instances are included.
   - `WorkbenchStaticTextSelectionCoordinator.swift`: removed `WindowMouseEventDisposition.redirect`, `armedHitView`, `armedControl`, `externalDragDisposition(for:type:hadArmedControl:)`, and all mid-drag control cancellation calls, and added `SubtitleVirtualTableHeaderView` to `isInsideDedicatedTextSelectionSurface(_:)`.
   - `AppDelegate.swift` and `HoverEffectModifier.swift`: removed `Notification.Name.cueSeekerCancelControlPress` and the `.onReceive` listener in `PressableButtonStyle`.

2. **Unified Interactive Control Press Exclusion Without Full-Tree Downward Traversal**:
   - Upgraded `CueSeekerNativeDragRegionView` in `SubtitleTableExternalTextSelection.swift` to register weakly in `NSHashTable<CueSeekerNativeDragRegionView>.weakObjects()`, check `interfaceLayers` / `interfaceLayerContext` coverage and point occlusion (`!layerContext.isCovered`, `isCovered`, `isPointOccluded`), `CALayer` / `NSView` visibility and opacity thresholds, ancestor scroll/mask clipping bounds, and opaque `WorkbenchSelectableTextClipViewport` sibling occlusion.
   - Added `View.cueSeekerInteractiveControl(isActive:)` and attached it across shared button styles (`StaticButtonStyle`, `PressableButtonStyle`, `LibraryOverviewCardSurface`, `LibraryOverviewCardButtonStyle`, `PlaybackChromeMenuButtonStyle`, `PlaybackCueQueueToggleButtonStyle`, `PlaybackCueQueueStepperIconButtonStyle`, `PlaybackChromeIconButtonStyle`, and `PlaybackSpeedChromeButtonStyle`) as well as non-`Button` interactive hotspots (`WorkbenchFileView` and `RemoteFolderDialogSharedViews` trailing breadcrumb nodes, `SettingsAboutCategory` external-link icon container while preserving unified outer hover/underline behavior, and `PlaybackCollageEditor` preview/checklist panes in `PlaybackSubtitleFocusOverlay.swift`).
   - Updated `SubtitleTableTextSelectionHitTesting.ownsDragOrTextInputGesture(_:atWindowPoint:in:)` to keep `WorkbenchSelectableTextNSView` priority intact, query `CueSeekerNativeDragRegionView.containsActiveRegion(atWindowPoint:in:)`, and uniformly intercept `NSControl` (enabled and disabled), `WorkbenchSingleLineContainerOverlayView`, `WorkbenchTextAreaContainerView`, `PlaybackCollagePreviewScrollContainerView`, `NSScroller`, and `TableScrollbarOverlayView`, without intercepting `File` episode row or `Task` card whitespace.

3. **Tightened Subtitle Table Selection Start Boundaries**:
   - `SubtitleTableView.swift` & `SubtitleTableCoordinator+SelectionAndInput.swift`: removed `requiresSelectableDataRegionEntry`, `startWindowPoint` drag redirection on `.rowCheckbox` / `.rowActionButton`, and `CueState` indicator drag-to-selection entry, and stopped body `#`/index-column clicks (`point.x < layout.indexRect.maxX`) before multi-click or text-selection initialization while keeping row checkboxes, `...` menus, Select Mode row toggling, and normal-mode data-column whitespace/text selection intact.
   - `SubtitleTableChromeAndHeaderViews.swift`: updated `shouldRouteTextSelectionMouseDown(at:excluding:)` to reject Selection Mode, always exclude header `indexRect` (`#` slot), and use `enclosingControl(of:)` while keeping header `#` checkbox clicks routed to `indexHeaderHost`.

## Verification

- `swift build --package-path apps/macos-native`: passed (`0` errors, zero warnings across all `17` modified files).
- `swift test --package-path apps/macos-native --no-parallel --filter "SubtitleTableClipboardTests|SubtitleTableCueGeometryTests|SubtitleTableVirtualRowTests|SubtitleTextLayoutTests|TableSandboxRowSelectionStateTests"`: `53` tests passed in `0.107s`, `0` failures.
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-control-press-text-selection-boundary-and-hijack-cleanup.md`: verified English documentation compliance prior to commit.

## Follow-up Boundary Fixes (Baseline `edcb7b7`)

Fixed two Step 1 text-selection boundary regressions across `5` production Swift files (`38` insertions, `10` deletions, net `+28` lines) without touching excluded Steps `2`-`4` files or `docs/human/`:

1. **`Excerpt` Detail `Cover Summary` Whitespace Drag Entry & Frozen Popover Underlay Guard**:
   - `WorkbenchStaticTextSelectionCoordinator.swift`: updated `isInsideDedicatedTextSelectionSurface(_:atWindowPoint:)` to accept `windowPoint` and return `true` for `SubtitleVirtualTableDocumentView` only when `documentView.coordinator?.currentTableBodyVisibleRect.contains(documentView.convert(windowPoint, from: nil)) == true`, allowing presses in the scroll canvas spacer behind `Cover Summary` and the pinned toolbar to arm `externalArmedSession`.
   - `SubtitleTableChromeAndHeaderViews.swift`: moved first-responder claiming inside `if coordinator?.handleMouseDown(...) == true` in `SubtitleVirtualTableDocumentView.mouseDown(with:)` and `if coordinator?.handleHeaderMouseDown(...) == true` in `SubtitleTableHeaderTextOverlayView.mouseDown(with:)`, while skipping `cancelPendingTextInteraction()` during synchronous header-body responder handoff on the same coordinator so `CueSeekerWindow.makeFirstResponder` no longer clears `externalArmedSession` on `Cover Summary` cover-image/whitespace clicks or drops header-to-body interactions.
   - `SubtitleTableExternalTextSelection.swift`: added `!layerContext.isFrozen` checks to `CueSeekerNativeDragRegion.effectivelyActive` and `CueSeekerNativeDragRegionView.contains(windowPoint:)` (preserving `isCovered` and `isPointOccluded`, without querying `resolvedLayers?.isFrozen` so open-menu items remain unblocked) so frozen `Cover Summary` buttons under an open `Description Detail Popover` do not intercept blank-padding drag selection inside the popover.

2. **Breadcrumb Separator & Gap Drag-Selection Exclusion**:
   - `WorkbenchFileView.swift` (`breadcrumbRow`) & `RemoteFolderDialogSharedViews.swift` (`RemoteFolderBreadcrumbBar`): moved `.cueSeekerInteractiveControl()` from the trailing `Text(node.title)` onto the enclosing breadcrumb `HStack` before `.frame(maxWidth: .infinity, alignment: .leading)`, covering ancestor nodes, `caret-right` separators, inter-item gaps, and the trailing current-directory node without covering trailing row whitespace.

### Follow-up Verification

- `swift build --package-path apps/macos-native`: passed (`0` errors, `0` warnings across all `5` modified files; pre-existing Swift 6 concurrency and linker duplicate-rpath warnings outside the change set unchanged).
- `swift test --package-path apps/macos-native --no-parallel --filter "SubtitleTableClipboardTests|SubtitleTableCueGeometryTests|SubtitleTableVirtualRowTests|SubtitleTextLayoutTests|TableSandboxRowSelectionStateTests"`: `53` tests passed in `0.112s`, `0` failures.
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-control-press-text-selection-boundary-and-hijack-cleanup.md`: verified English documentation compliance prior to commit.
