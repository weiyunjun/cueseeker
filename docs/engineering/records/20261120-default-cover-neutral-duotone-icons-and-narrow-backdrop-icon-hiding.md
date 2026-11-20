# Default Cover Neutral Duotone Icons and Narrow Backdrop Icon Hiding

- **Covering Requirement**: `docs/human/requirements/20261120-UI-Default Cover Neutral Duotone Icons And Narrow Backdrop Icon Hiding.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Tokens.md`, `docs/human/design/ui/UI Components - Domain.md`, `docs/human/design/ui/Icon Registry.md`, `docs/human/design/ui/Empty State Icon Registry.md`
- **Branch / Baseline**: `main` (baseline `e858fed`, standalone requirement commit `fe7b52a`)

## Outcome Summary

Replaced the legacy 57pt stroked fallback cover icons across video, folder, and excerpt-list default covers with 56pt neutral duotone shapes reusing the existing 256x256 duotone geometry and new Library Media placeholder tokens, and hid default cover placeholder icons in `CoverSummaryCard` narrow backdrop form without splitting `cover()`'s SwiftUI view identity across the `664px` threshold. No standalone framework, manager layer, or test backdoor was added, and no files under `docs/human/` were edited.

### Implementation Steps

1. **Design Tokens & Deprecated Stroke Cleanup (`WorkbenchControlMetrics.swift`, `WorkbenchRedesignTokens.swift`, `AppIcon.swift`)**:
   - Replaced `redesignCoverPlaceholderIconSize = 57` in `WorkbenchControlMetrics.swift` with `redesignLibraryCoverPlaceholderIconSize: CGFloat = 56` (`--size-library-cover-placeholder-icon`).
   - Added `libraryCoverPlaceholderIconBase` (Light `#6B7280` alpha `0.16` / Dark `#FFFFFF` alpha `0.09`), `libraryCoverPlaceholderIconMid` (Light `#6B7280` alpha `0.24` / Dark `#FFFFFF` alpha `0.14`), and `libraryCoverPlaceholderIconForeground` (Light `#6B7280` alpha `0.36` / Dark `#FFFFFF` alpha `0.24`) under `WorkbenchRedesignColors.NS` and `WorkbenchRedesignColors`, leaving `libraryCoverPlaceholderBg` unchanged.
   - Confirmed no remaining callers render stroked icons at 57pt and removed the obsolete `57: 2.50` entry from `AppIconLineWidth.bySize` in `AppIcon.swift`.

2. **Neutral Duotone Cover Placeholder Icon Rendering (`AppIcon.swift`, `LibraryOverviewComponents.swift`, `LibraryCoverViews.swift`, `WorkbenchLibraryView.swift`, `LibraryEditCoverDialog.swift`, `ExcerptListCoverView.swift`)**:
   - Added `AppCoverPlaceholderIcon` (`.video`, `.folder`, `.excerpt`) and `AppCoverPlaceholderIconView` in `AppIcon.swift`, reusing `AccentDuotoneMediaRectShape` + `AccentDuotonePlayTriangleShape` (`.video`), `AccentDuotoneFolderTabShape` + `AccentDuotoneFolderBodyShape` (`.folder`), and `AccentDuotoneExcerptBookmarkShape` (`.excerpt`) at 56pt with the new placeholder color tokens.
   - Added shared `LibraryDefaultCoverPlaceholderView` in `LibraryOverviewComponents.swift` so `LibraryCachedCoverImage` and `ExcerptListCoverView` share one default-cover surface implementation without duplicated code.
   - Added `placeholderIcon: AppCoverPlaceholderIcon = .video` to `LibraryCachedCoverImage` and wired `.video` for `LibraryCoverWithProgress` and `LibraryEditCoverDialog` (`session.target == .video`), `.folder` for `LibraryCoverWithBadge`, `WorkbenchLibraryView` Folder Detail `CoverSummaryCard`, and `LibraryEditCoverDialog` (`session.target == .folder`), and `.excerpt` for `ExcerptListCoverView`.

3. **Narrow `Backdrop Form` Placeholder Icon Hiding (`LibraryOverviewComponents.swift`, `CoverSummaryCard.swift`)**:
   - Added `EnvironmentValues.hidesCoverPlaceholderIcon` (default `false`) in `LibraryOverviewComponents.swift` and read it inside `LibraryDefaultCoverPlaceholderView` so default covers omit `AppCoverPlaceholderIconView` while preserving `libraryCoverPlaceholderBg`.
   - Passed `.environment(\.hidesCoverPlaceholderIcon, layout.form == .backdrop)` unconditionally on `cover()` inside `CoverSummaryCard`, keeping `cover()`'s single SwiftUI view identity intact across `Split Form` / `Backdrop Form` transitions at `664px` so already decoded covers neither rebuild nor flicker.

## Verification

- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261120-default-cover-neutral-duotone-icons-and-narrow-backdrop-icon-hiding.md`: passed.
- `swift build --package-path apps/macos-native`: passed (`Build complete! (13.10s)`).
- `swift test --package-path apps/macos-native --filter "AppIconAssetTests|LibraryCoverProgressPresentationTests|LibraryCoverEditingWorkflowTests|LibraryCoverCropGeometryTests"`: passed (11 tests passed, 0 failures).
- `swift test --package-path apps/macos-native --filter "SchemaWorkbenchCountSummaryTests|ExcerptLifecycleAndInvalidItemsTests|LibraryCoverImagePipelineTests"`: passed (34 tests passed, 0 failures).
