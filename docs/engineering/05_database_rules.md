# Database Rules

Status: Active

## 1. Purpose

This document defines SQLite storage, connection concurrency, maintenance, schema versioning, FTS5 search, and indexing consistency rules for CueSeeker. Stable product entity semantics belong in `docs/human/design/data/Data.md` and `docs/human/design/data/Cue Parsing.md`.

## 2. Storage Isolation & Concurrency

### 2.1 File Locations

- Production and development databases are strictly isolated by build configuration and must never live inside the Git repository or user media folders:
  - **Release**: `~/Library/Application Support/CueSeeker/release/CueSeeker.sqlite` (alongside `Covers/` and remote subtitle caches).
  - **Debug**: `~/Library/Application Support/CueSeeker/debug/CueSeeker.sqlite`.
  - **Automated tests**: Per-process temporary directories cleaned up on exit; tests must never touch `release/` or `debug/`.

### 2.2 WAL Mode, Locking & Connection Ownership

- Production connections use `WAL` journal mode with a non-zero `busy_timeout` so concurrent reads (`Search`, `Library` hydration, `Excerpt` queries, playback subtitle/segment reads) never fail with transient `database is locked` errors.
- SQLite write transactions have a single serialized owner (`CueSeekerCore`). Scope indexing transactions tightly around SQL batch writes — never hold write transactions open across filesystem walks, subtitle parsing, network I/O, or media probing.
- Write-heavy actions (such as folder indexing or manual compaction) cancel or isolate active app-owned background readers where practical to avoid self-inflicted lock contention.

### 2.3 Storage Telemetry & Manual Compaction

- Expose main database size, WAL/SHM sizes, page/freelist counts, used bytes, and reclaimable freelist ratio (`>= 100 MiB` and `>= 25%` recommendation threshold).
- Manual compaction checkpoints WAL, verifies available disk space, runs `VACUUM` only when indexing/search/library tasks are idle, checkpoints WAL again, and surfaces any failure cleanly to the UI.

## 3. Schema Versioning & Migration Discipline

- **Mechanism**: SQLite `PRAGMA user_version`.
- **Supported baseline**:
  - Version `0` creates the complete current schema (`74`).
  - **Minimum supported migration baseline is Schema `70`**. Legacy pre-`70` migrations were collapsed into Schema `70`; Schema `70` migrates deterministically to Schema `71` (adding `task_records.is_unread INTEGER NOT NULL DEFAULT 0`), Schema `71` migrates deterministically to Schema `72` (adding local volume identity columns `volume_mount_point`, `volume_fs_type`, and `volume_uuid` to `library_root_folders`, plus `task_records.video_count INTEGER NOT NULL DEFAULT 0` and `task_records.folder_count INTEGER NOT NULL DEFAULT 0`), Schema `72` migrates deterministically to Schema `73` (idempotently adding `task_records.folder_count` if missing and adding nullable `task_records.change_details TEXT` for persisted `Index` / `Add Folder` change path details), and Schema `73` migrates deterministically to Schema `74` (idempotently adding `excerpt_lists.edited_at TEXT NOT NULL DEFAULT ''` and backfilling existing rows with the later of each list's `created_at` and its latest excerpt's `created_at`).
  - **Permanent production baseline (Schema `72`)**: Schema `72` is the first permanent production compatibility baseline for official release. Every future application release after launch must permanently preserve lossless forward migration chains starting from Schema `72` onward.
  - Historical native schemas `1..69` and archived Flutter databases are unsupported; any version `< 70` (except `0`) or `> 74` must fail cleanly without mutating `user_version` or silently deleting the file. Do not retain legacy pre-`70` migration SQL or hidden runtime compatibility fallbacks.
- **Change governance (upgrades & downgrades)**:
  - **Mandatory pre-requirement confirmation**: Any database schema upgrade or downgrade (whether additive or destructive) requires explicit owner confirmation **before finalizing requirements**. Never silently bump or lower `PRAGMA user_version` inside a seemingly UI-only or feature change.
  - **Explicit requirement declaration**: The covering requirement under `docs/human/requirements/` must explicitly declare that the change upgrades or downgrades the database schema and state its compatibility impact on older client builds (in product-level prose, without leaking SQL/code internals).
  - **Explicit commit declaration**: Any implementation commit that changes the database schema version must explicitly state the version direction and numbers in its English commit summary (for example, `upgrade database schema 70 to 71` or `downgrade database schema 71 to 70`).
  - **Baseline sync, safety & tests**: Every schema upgrade or downgrade must update this section's current version and supported baseline in the same change cycle (plus `docs/human/design/data/Data.md` when durable data meaning changes, and an ADR if destructive to user data), preserve transactional/idempotent runner semantics, and include automated tests covering fresh creation (`0 -> latest`) and version migration (`previous -> latest`).

## 4. Durable User State vs. Rebuildable Derived Data

- **Durable user state** (must survive reindexing, folder removal/re-add, and path rebinding):
  - Configured local and remote folders (`WebDAV`, `SMB`, `FTP`, `NFS`) and custom user cover overrides (bound to stable `FolderID` / media identity).
  - `Library` watch status and playback resume positions (updated only by `Library` / `Recent` playback, never overwritten by `Search` or `Excerpt` playback).
  - `Excerpt` lists and `Excerpt` relations (`ShioriID`, `CueID`, `list_id`, `created_at` — storing relation references rather than duplicated Cue text snapshots, and preserving tombstoned/unavailable states when source files disappear).
- **Rebuildable derived index data** (recreated from source media and `.srt`/`.ass` files during indexing):
  - Indexed folders/videos/subtitles, subtitle-to-video matches, `Cue` groups and `Cue` lines (`start_ms`, `end_ms`, source order), `FTS5` tables, `Library` presentation snapshots, media native compatibility profiles (keyed by media path + size + mtime), `ASS` complexity-aware render segments, and `ASS` packed event byte-offset indexes (note: deprecated `Schema 7` external font-resource manifests must never be written or read by active code).

## 5. FTS5 Search & Indexing Consistency

- **Recall vs. precision**: `FTS5` indexes segmented CJK and Japanese kana (hiragana, katakana, halfwidth katakana) plus Latin tokens at the cue-group level for fast recall, while `CueSeekerCore` validates every returned `Cue` at the individual line level so terms split only across separate lines never produce false matches.
- **Deterministic ordering & scoping**: Results are strictly scoped to currently configured folders (returning empty when no folders are configured) and ordered deterministically by `Library` block rank, subtitle rank, and `start_ms`.
- **Startup & refresh reconciliation**: Startup, folder removal, in-app rename, and incremental reindexing reconcile derived rows, `FTS5` entries, and `Library` snapshots atomically so stale rows from deleted or removed files never leak into `Search` or `Library`.
