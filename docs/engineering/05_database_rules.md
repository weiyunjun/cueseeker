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
  - Version `0` creates the complete current schema (`69`).
  - **Minimum supported migration baseline is Schema `33`**. Versions `33..68` migrate deterministically in ascending order to Schema `69` (including recent derived/lazy additions such as `67` `ass_event_offset_indexes`, `68` `idx_subtitle_cue_lines_subtitle_file`, and `69` nullable `video_files.hdr_metadata` with lazy index-time backfill).
  - Historical native schemas `1..32` and archived Flutter databases are unsupported; any version `< 33` (except `0`) or `> 69` must fail cleanly without mutating `user_version` or silently deleting the file. Do not retain legacy `1..32` migration SQL or hidden runtime compatibility fallbacks.
- **Change process**: Every schema update requires a committed requirement under `docs/human/requirements/` (plus `docs/human/design/data/Data.md` sync when durable data meaning changes, and an ADR if destructive to user data), transactional/idempotent runner semantics, and automated tests covering both fresh creation (`0 -> latest`) and forward migration (`previous -> latest`).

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
