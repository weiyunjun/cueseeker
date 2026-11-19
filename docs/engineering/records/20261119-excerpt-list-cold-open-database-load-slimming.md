# 2026-11-19 Excerpt List Cold Open Database Load Slimming

- **Covering Requirement**: `docs/human/requirements/20261119-Performance-Excerpt List Cold Open Database Load Slimming.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/Data.md`
  - `docs/human/design/workbench/Excerpt and Export.md`
  - `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (prior baseline `a23e0c8`, requirement commit `76ac1e6`)

## Outcome Summary

Consolidated `ExcerptDatabase.excerptResidentSnapshot(listID:)` in `apps/macos-native/Sources/CueSeekerCore/ExcerptDatabase.swift` into a single `database.withReadTransaction` read pass on the existing SQLite connection without adding two-stage first-screen loading or modifying `ExcerptStore` or `Search` code. Eliminated the redundant second `CueContentDatabase(path:)` connection, the discarded `ORDER BY sf.subtitle_path` temp sort, the per-row correlated `GROUP_CONCAT` and `subtitle_search_order_rows` subqueries, and duplicate full-list reads in `recentExcerptListSummaries()` and `reconcileRecentExcerptPlayback(forListID:)`.

### Implementation Steps

1. **Single-Transaction Snapshot Query & Deduplicated Batch Enrichment (`ExcerptDatabase.swift`)**:
   - Replaced the multi-connection, 7-query pipeline in `excerptResidentSnapshot(listID:)` with a single `database.withReadTransaction` block.
   - Added `loadSnapshotRows(listID:)` querying `excerpts s` in `s.created_at ASC, s.id ASC` order (backed by `idx_excerpts_list_order`) with `LEFT JOIN` lookups across `subtitle_cue_lines`, `cue_tombstones`, `subtitle_files`, `subtitle_cue_groups`, `subtitle_video_matches`, `video_files`, `library_watch_states`, and `cue_change_notices`.
   - Added deduplicated batch lookups on the same connection:
     - `displayTitlesBySubtitleFileID(for:)` batches `subtitle_search_order_rows` by unique `subtitle_file_id` and selects the first entry per `subtitle_file_id` ordered by `updated_at DESC, subtitle_path ASC`, preserving fallback to `cue_tombstones.display_title` and `video_files.video_name`.
     - `cueGroupDataByID(for:)` batches `subtitle_cue_lines` only for multi-line groups (`g.line_count != 1`) ordered by `display_order ASC, event_index ASC, id ASC`; single-line groups reuse `row.content` directly with `primaryGroupIndex == 0`.
     - Valid entries decode `l.language_mask` via `CueLineLanguages.languages(forMask:)` and batch-fallback to `CueLineLanguages.languages(forCueIDs:on:)` only when `(languageMask & 0x3F) == 0`.
   - Assembled `relations`, `resolvedExcerpts`, `cueContents`, and `CueFacetSnapshot` in a single pass, matching baseline behavior for `cue_missing`, `subtitle_missing`, `video_missing`, `library_unavailable`, `contentChange`, `timeRange`, `durationMilliseconds`, `characterWidth`, and `watchState`.
   - Updated `recentExcerptListSummaries()` and `reconcileRecentExcerptPlayback(forListID:)` to reuse `loadSnapshotRows(listID:)` and a 1-row `SELECT 1 ... LIMIT 1` validity check instead of calling the correlated-subquery `excerpts(listID:)` sort path.
   - Removed the now-unused `ExcerptDatabase.path` stored property.

2. **Focused SQLite Pure-Logic Unit Tests (`ExcerptDatabaseTests.swift`)**:
   - Added `excerptResidentSnapshotHandlesEmptyMultiLineGroupsChangeNoticesLanguageMaskFallbackAndFacets()` verifying empty database/empty list/missing list handling, multi-line ASS cue group ordering and `primaryGroupIndex`, single-line fast path, `cue_change_notices`, `language_mask` decoding vs. `subtitle_cue_line_languages` fallback and `.unknown` default, watch states, and `CueFacetSnapshot` distribution counts.
   - Added `excerptResidentSnapshotPreservesTombstoneReasonsAndDisplayTitleFallbacks()` verifying `cue_missing`, `video_missing`, `subtitle_missing`, and `library_unavailable` tombstones, `cue_missing` `.unwatched` watch-state facet parity, `subtitle_search_order_rows` tie-breaking (`updated_at DESC, subtitle_path ASC`), and fallback to tombstone `display_title` and `video_files.video_name`.

## Verification

- `swift build --package-path apps/macos-native`: passed (`0` errors).
- `swift test --package-path apps/macos-native --no-parallel --filter "ExcerptDatabaseTests|ExcerptPresentation"`: passed (`31` tests in `0.890s`, `0` failures).
- `swift test --package-path apps/macos-native --no-parallel --filter "ExcerptLifecycleAndInvalidItemsTests|CueContentStoreTests|ExcerptListEditorTests|PlaybackEntryAndExcerptNavigationTests|PlaybackExcerptOverlayTests"`: passed (`37` tests in `0.701s`, `0` failures).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-excerpt-list-cold-open-database-load-slimming.md`: verified prior to commit.
