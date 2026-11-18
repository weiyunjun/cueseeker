# 2026-11-18 Step 2 Collapse of Legacy Database Schema Migrations (v33-v69)

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Database Domain Wrapper And Remote Protocol Boilerplate Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-step commit `146bc75`)

## Scope

Execute only Step 2 of the database domain cleanup requirement across `apps/macos-native/Sources/CueSeekerCore/` and `apps/macos-native/Tests/CueSeekerCoreTests/`: collapse all development-era incremental schema migrations from versions 33 through 69 and their dedicated helper logic, keep schema version 70 and its DDL unchanged, reject any non-0 and non-70 schema version via `DatabaseBootstrapError.unsupportedSchemaVersion(found:supported:)`, and prune obsolete schema upgrade tests without touching `docs/human/` or Steps 3-5.

## Summary of Changes

1. **Removed Development-Era Schema Migrations (v33-v69)**:
   - Deleted `apps/macos-native/Sources/CueSeekerCore/DatabaseBootstrap+Migrations.swift` (`1330` lines removed).
   - Simplified `apps/macos-native/Sources/CueSeekerCore/DatabaseBootstrap.swift`:
     - Preserved `DatabaseBootstrap.currentSchemaVersion = 70` and every v70 table, column, index, FTS5 virtual table, and reference integrity trigger SQL byte-for-byte.
     - Updated `prepareSchema(on:)` so `previousVersion == 70` logs verification and returns `false`, `previousVersion == 0` creates the full v70 schema in a write transaction and sets `PRAGMA user_version = 70` returning `true`, and every other version logs an error and throws `DatabaseBootstrapError.unsupportedSchemaVersion(found: previousVersion, supported: 70)`.
     - Removed `columnNames(of:in:)` and replaced `cueReferenceIntegrityTriggerSQL(excerptTable:)` with the parameterless static property `cueReferenceIntegrityTriggerSQL` targeting `excerpts`.
   - Removed orphaned migration-only helpers across `CueSeekerCore`:
     - `apps/macos-native/Sources/CueSeekerCore/SearchFTSRows.swift`: removed `rebuild(on:)`.
     - `apps/macos-native/Sources/CueSeekerCore/CueLineLanguages.swift`: removed `rebuild(on:)`, `storedDetections(forSubtitleFileID:on:)`, and `storedCueGroupLanguages(forSubtitleFileID:on:)`.
     - `apps/macos-native/Sources/CueSeekerCore/SubtitleDisplayTitleResolver.swift`: removed `refreshSearchOrderDisplayTitles(on:)`.
     - `apps/macos-native/Sources/CueSeekerCore/CueFacetCountCache.swift`: removed the pre-schema-50 `PRAGMA table_info(subtitle_search_order_rows)` migration guard in `rebuildFolders(on:)`.

2. **Pruned Legacy Migration Tests and Preserved Core Bootstrap Verification**:
   - `apps/macos-native/Tests/CueSeekerCoreTests/DatabaseBootstrapTests.swift`: removed the 24 incremental v33-v69 upgrade tests and legacy fixture SQL (`cueTombstoneFixtureSchemaSQL`, `identityEraFixtureSchemaSQL`). Kept fresh v70 creation (`createsFreshDatabaseAtCurrentSchemaVersion`), idempotent reopening (`currentSchemaValidationDoesNotMutateStoredData`), read-only connection checks, legacy table omission checks, schema column/index/WAL checks, added direct v70 trigger protection test `freshSchemaReferenceIntegrityTriggersProtectReferencedCuesAndTombstones`, and expanded unsupported version rejection checks to cover `32`, `33`, `69`, and `71`.
   - `apps/macos-native/Tests/CueSeekerCoreTests/DatabaseTestSupport.swift`: removed unused `preSchema47ExcerptTablesSQL`.
   - `apps/macos-native/Tests/CueSeekerCoreTests/CueFacetCountCacheTests.swift`: replaced `schema39MigrationBackfillsFacetCountsWithoutStartupRebuilds` with `currentSchemaValidationDoesNotRebuildFacetCounts` checking v70 startup preservation directly.
   - `apps/macos-native/Tests/CueSeekerCoreTests/ExcerptDatabaseTests.swift`: updated `freshBootstrapCreatesZeroListsWhileUpgradePreservesExistingLists` to `freshBootstrapCreatesZeroListsAndReopeningPreservesExistingLists` without rewriting `PRAGMA user_version = 65`.
   - `apps/macos-native/Tests/CueSeekerCoreTests/SubtitleDisplayTitleResolverTests.swift`: removed `upgradeNamesVideosAndRealignsStoredTitles` (schema 53 migration test) while preserving `subtitlesTakeTheirVideosDisplayTitle`.

## Verification

- **Build and `DatabaseBootstrapTests` Suite**:
  - Command: `swift build --package-path apps/macos-native && swift build --package-path apps/macos-native --product SearchBench && swift test --package-path apps/macos-native --filter DatabaseBootstrapTests`
  - Result: Builds exited `0` (`CueSeeker`, `SearchBench`, and `CueSeekerNativePackageTests` built cleanly); `12` of `12` `DatabaseBootstrapTests` passed in `0.059s`.
- **Database Pure-Logic Test Filter**:
  - Command: `swift build --package-path apps/macos-native && swift test --package-path apps/macos-native --no-parallel --filter "DatabaseBootstrapTests|DatabaseMaintenanceTests|IndexedContentDatabaseTests|IndexingDatabaseTests|LibraryDatabaseTests|IndexPathIdentityTests|FileDetailDatabaseTests|PlaybackSubtitleDatabaseTests|SubtitleFocusTests|SearchDatabaseTests|ExcerptDatabaseTests|SubtitleLanguageDatabaseTests|SubtitleDisplayTitleResolverTests|CueFacetCountCacheTests|TaskRecordDatabaseTests"`
  - Result: `191` Swift Testing tests ran (`190` passed in `2.707s`; `1` pre-existing failure already present on `146bc75` and `99edc77`: `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts`).
- **Full Headless Sweep (Skipping Windowed `DebugE2EControllerTests`)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests`
  - Result: `24` of `24` XCTest cases passed (`CASSRenderingProbeTests`, `DebugInteractionLatencyProbeTests`, `FileSizeFormatterTests`, `0.034s`); `1053` Swift Testing tests ran (`1044` passed in `45.274s`, `10` issues across the exact `9` unmodified pre-existing failing tests present on `146bc75`: `LibraryFolderAdditionTests` `3` tests / `4` issues, `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` `1` issue, `PlaybackPlaylistSourceTests` `3` tests / `3` issues, `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench` `1` issue, `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts` `1` issue).
- **Engineering Documentation Language Check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-collapse-legacy-database-schema-migrations.md`.

## Outcome

Step 2 is complete: all development-era schema migrations (v33-v69) and their dedicated helpers and upgrade tests are removed (`11` modified/deleted code/test files plus this record, `84` insertions and `3465` deletions in code/tests before adding this record), `DatabaseBootstrap` keeps schema 70 DDL intact while rejecting unsupported versions, all builds succeed, and headless pure-logic tests show zero regressions against `146bc75`.
