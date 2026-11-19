# 2026-11-19 Dynamic Localization for Task Error Logs

- **Covering Requirement**: `docs/human/requirements/20261119-Bug-Dynamic Localization For Task Error Logs.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/05_database_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Referenced Design Documents**:
  - `docs/human/design/workbench/Settings and Localization.md`
  - `docs/human/design/workbench/Library and File.md`
  - `docs/human/design/ui/UI Layouts - Workbench.md`
- **Branch / Baseline**: `main` (prior baseline `e907712`, requirement commit `1b7713e`)

## Outcome Summary

Implemented dynamic runtime localization for incomplete task error messages in `TaskPanel` (`TaskHistoryCard`) and `TaskDetailDialog` (`Failure Reason`) without changing SQLite schema version `70`.

### Implementation Steps

1. **Core Typed Errors (`CueSeekerCore`)**:
   - Added `LocalizedError` English descriptions to `SubtitleFileScanningError` and `VideoMatchingError`.
   - Updated `SubtitleIndexingError.incomplete` to carry `Stage` (`.libraryScan` / `.videoMatching`) and `Cause` (wrapping scanning, video matching, WebDAV/SMB/FTP/NFS errors, or raw fallback text) while preserving `Equatable`, `Sendable`, and English `LocalizedError`.
2. **Task Error Payload Codec & Propagation (`CueSeekerApp`)**:
   - Added `TaskErrorPayload` and `TaskErrorCodec` (`apps/macos-native/Sources/CueSeekerApp/Tasks/TaskErrorCodec.swift`) using synthesized `Codable` JSON (`cueSeekerTaskError = 1`, `key`, `args: [String]?`), recursive nested-argument decoding (`depth < 4`), template format validation before calling `String(format:)`, and safe verbatim fallback for legacy plain text, brace-prefixed text, unknown versions/keys, or mismatched placeholders.
   - Updated `AppCoordinator+Indexing.swift` (`LibraryTaskFailure` enum) and `AppCoordinator+LibraryRename.swift` to throw structured errors instead of pre-flattened `L(...)` strings.
   - Updated `TaskQueueStore.swift` to encode all failure paths (`cancelled`, `interrupted` in `markUnfinishedTasksIncomplete`, export, rename, indexing, folder removal, database not initialized) while logging readable English via `TaskErrorCodec.englishText(for:)` in `AppLogger`.
3. **UI Rendering & Localization Resources**:
   - Updated `TaskPanel.swift` (`TaskHistoryCard` and `TaskDetailDialog`) to render `record.displayErrorMessage` dynamically on `AppLocalizationStore` / `.cueSeekerAppLanguageChanged` updates.
   - Added 16 new keys across `en.lproj`, `zh-Hans.lproj`, and `zh-Hant.lproj` `Localizable.strings` covering indexing stages, local scan/matching failures, shared remote protocol errors, WebDAV HTTP/response errors, and NFS access denial.

## Verification

- `swift build --package-path apps/macos-native`: passed.
- `swift test --package-path apps/macos-native --no-parallel --filter "TaskRecordDatabaseTests|TaskQueueStoreTests|SubtitleIndexerTests|AppLocalizationTests"`: passed (90 tests).
- `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261119-dynamic-localization-for-task-error-logs.md`: passed.
