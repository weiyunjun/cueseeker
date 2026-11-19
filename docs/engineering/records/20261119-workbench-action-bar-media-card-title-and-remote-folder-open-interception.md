# 2026-11-19 Workbench Action Bar Alignment, Media Card Two-Line Title, and Remote Folder Open Interception

- **Covering Requirement**: `docs/human/requirements/20261119-UI-Workbench Action Bar Alignment Media Card Two-Line Title And Remote Folder Open Interception.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/ui/UI Index.md`
  - `docs/human/design/ui/UI Components - Controls.md`
  - `docs/human/design/ui/UI Components - Domain.md`
  - `docs/human/design/ui/UI Layouts - Workbench.md`
  - `docs/human/design/ui/UI Layouts - Playback.md`
  - `docs/human/design/ui/Toast Usage Registry.md`
- **Branch / Baseline**: `main` (prior baseline `a196867`, requirement commit `31cb1c1`)

## Outcome Summary

Implemented all five UI alignment, copy, card title wrapping/alignment, and remote folder open interception items directly in existing views, layout helpers, toast registry definitions, localization strings, and coordinator entry points without introducing extra abstractions.

### Implementation Steps

1. **Select Mode `Exit Selection` Neutral Button (`SchemaWorkbenchSearchShell.swift`)**:
   - Replaced `WorkbenchDestructiveButton` with neutral `WorkbenchButton` (`C-03.1 Button / Neutral`) for `table.exit_select` while retaining the `.signOut` icon, tooltip, accessibility focus binding, and right-aligned toolbar layout.
2. **Workbench Action Bar Right Alignment & Narrow Wrap Expansion**:
   - Updated `WorkbenchOverviewActionBarLayout` (`LibraryOverviewComponents.swift`) used by Library Level 1 and Excerpt Level 1 so single-row layouts right-align `statusSubview` flush to `bounds.maxX`, and wrapped two-row layouts remove the `preferredSearchWidth` cap (`expandedSearchWidth = max(minSearchWidth, availableForSearch)`) so the search field expands to fill row 1 left of the rightmost flush button while keeping `statusSubview` left-aligned on row 2.
   - Updated `WorkbenchFileView.statusAndActionRow` (`WorkbenchFileView.swift`) to place `Spacer(minLength: WorkbenchControlMetrics.redesignSpacing4)` between `actionRow` (with `.layoutPriority(1)`) and `statusIndicator` inside an `HStack(spacing: 0)`, right-aligning `statusIndicator` with at least `--spacing-4` (`16px`) separation while leaving Level 1 zero-folder centered status untouched.
   - Updated `WorkbenchSelectableText.swift` (`WorkbenchSelectableTextSizingLayout` and `WorkbenchSelectableTextNSView`) so single-line truncated selectable labels measure via `NSLayoutManager` (`measuredSingleLineNaturalWidth`, `measuredSingleLineTruncatedContainerWidth`) instead of SwiftUI hidden `Text`, eliminating AppKit tail-truncation slack gaps and keeping truncated status text plus icon flush right while preserving selection and click-to-open task detail interaction. Also unified callers onto the 5-parameter `measuredSingleLineWidth` helper.
3. **Excerpt Level 2 Detail Copy (`cues`)**:
   - Updated `table.excerpt_count.one`, `table.excerpt_count.other`, `excerpt.table.search_placeholder`, `filter_dialog.show_excerpts.one`, and `filter_dialog.show_excerpts.other` in `en.lproj`, `zh-Hans.lproj`, and `zh-Hant.lproj` `Localizable.strings` to `"1 cue"` / `"%d cues"`, `"Search cues"`, and `"Show 1 cue"` / `"Show %d cues"` (`"1 条台词"` / `"%d 条台词"`, `"搜索台词"`, `"显示 1 条台词"` / `"显示 %d 条台词"` and `"1 條台詞"` / `"%d 條台詞"`, `"搜尋台詞"`, `"顯示 1 條台詞"` / `"顯示 %d 條台詞"`).
   - Updated affected assertions in `SchemaWorkbenchCountSummaryTests.swift` and `SettingsStoreSearchTests.swift`.
4. **Media Card Two-Line Title & Per-Row Equal Height Alignment**:
   - Added `LibraryMediaCardTitleLayout` (`LibraryOverviewComponents.swift`) to compute deterministic 1-to-2-line per-row maximum title height at 14px Semibold (`redesignFontSizeLibraryTitle`) for a row's titles and `coverWidth`, injected via `\.mediaCardRowTitleHeight`.
   - Updated `LibraryOverviewGrid`, `LibraryVideoCard`, `LibraryOverviewCardContent` (`LibraryMediaCards.swift`, `LibraryOverviewComponents.swift`), `CompleteLibraryFolderGrid`, `RecentWatchingGrid`, `LibraryVideoCardGrid`, `CompleteLibraryEpisodeGrid`, and `ExcerptListCardGrid` (`ExcerptListCardGrid.swift`) so card titles render `.lineLimit(2)` with `.truncationMode(.tail)`, `.topLeading` alignment, equalized row title height when any card wraps to two lines, and no wasted vertical space when a row has only single-line titles. Kept `ExcerptListCard` description at `.lineLimit(1)`.
5. **Remote Folder Open Interception & Toast Feedback**:
   - Added `LibraryToastRequest.remoteFolderOpenUnsupported` (`Toast.swift`, `scenarioID: "library.folder.remote_open_unsupported"`, `.warning`, `ToastDuration.alert` 3s) backed by `toast.library.remote_folder_open_unsupported` (`"Only local folders can be opened"`, `"仅支持打开本地文件夹"`, `"僅支援開啟本機資料夾"`).
   - Retained `Open Folder` and `Open Subtitle Folder` menu items and intercepted `path.isRemoteMediaPath` with the warning toast in `AppCoordinator.openFolder(atPath:)` (`AppCoordinator+Library.swift`), `AppCoordinator.revealFile(atPath:)` (`AppCoordinator+Playback.swift`), `WorkbenchSearchView.swift` and `WorkbenchExcerptTableView.swift` (`onOpenSubtitleFile`), plus a defensive guard on `SubtitleTableView.Actions` default `onOpenSubtitleFile`.
   - Added pure-logic unit tests in `WorkbenchOverviewAndRemoteOpenTests.swift`.

## Verification

- `swift build --package-path apps/macos-native`: passed.
- `swift test --package-path apps/macos-native --no-parallel --filter "WorkbenchOverviewAndRemoteOpenTests|SchemaWorkbenchCountSummaryTests|SettingsStoreSearchTests|AppLocalizationTests"`: passed (`34` Swift Testing tests, `0` failures).
- `swift test --package-path apps/macos-native --no-parallel --filter "ExcerptPresentationTests"`: passed (`7` Swift Testing tests, `0` failures).
- `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests`: `24` XCTest cases passed (`0` failures); `1072` Swift Testing tests ran with `10` pre-existing failures across `9` unrelated tests (`LibraryFolderAdditionTests` x3, `LibraryFolderRemovalTests` x1, `PlaybackPlaylistSourceTests` x3, `PlaybackReturnContextTests` x1, `CueFacetCountCacheTests` x1).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-workbench-action-bar-media-card-title-and-remote-folder-open-interception.md`: run after saving this record.
