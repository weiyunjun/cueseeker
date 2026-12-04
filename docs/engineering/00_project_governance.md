# CueSeeker Project Governance

Status: Active

## 1. Purpose

This document is the top-level governance index for CueSeeker. It defines authoritative ownership boundaries and routes detailed engineering rules to their single canonical rule files so rules are never duplicated across documents.

## 2. Core Governance Principles

- **Human-owned product truth**: Stable product behavior, UI specifications, data meaning, and workflows belong exclusively in `docs/human/design/`.
- **Traceable incremental changes**: Every repository change outside `docs/human/` must be covered by a committed requirement document under `docs/human/requirements/` that records only the requested delta and acceptance criteria.
- **Single-source engineering rules**: Stable engineering, architecture, database, testing, and release constraints belong in their canonical file under `docs/engineering/`. Each rule is defined once and referenced elsewhere.
- **Expensive decisions require explicit approval**: Minimum macOS baseline raises, any database schema upgrade or downgrade (whether additive or destructive), sandboxing/entitlement changes, and native runtime dependency changes require explicit owner approval before finalizing requirements and documented updates before implementation.
- **Small, verifiable steps**: Prefer minimal sufficient changes, immediate removal of superseded code in the same commit, and clean single-line requirement-linked Git commits.

## 3. Canonical Rule Map

| Topic | Canonical Document | Scope Summary |
| --- | --- | --- |
| Documentation & Collaboration Hierarchy | `docs/engineering/01_documentation_rules.md` | Four-layer non-duplicating information hierarchy, language rules, requirement format & pre-commit validation, `docs/human/` role-scoped write rules, frozen legacy `records/`, and changelog triggers. |
| Git & AI Collaboration Workflow | `docs/engineering/02_git_workflow.md` | Branching (`main`), local-only commits (no `git push`), single-line Conventional Commit hook, complexity & subtraction checks, session roles (`Plan` / `Execution` / `Review`), and verified bug-reporting rules. |
| Repository Layout | `docs/engineering/03_repository_structure.md` | Directory boundaries across `apps/macos-native/`, `archive/flutter/`, `docs/`, `ui/`, and `scripts/`. |
| Architecture & Module Boundaries | `docs/engineering/04_architecture_rules.md` | Four-layer macOS frontend architecture, seven domain stores + thin `AppCoordinator`, paused Rust shared-core boundary (`CueSeekerCore`), native playback (`FFmpeg` + `libass`), logging, and security rules. |
| Database & Schema Governance | `docs/engineering/05_database_rules.md` | SQLite + FTS5 storage paths, WAL/locking rules, storage compaction, supported schema baseline and current version, and upgrade/downgrade governance. |
| Testing & Performance Gates | `docs/engineering/06_testing_rules.md` | Pure-logic headless testing boundary, zero window-flashing test execution, `SearchBench` cold benchmark gates, and manual E2E division of labor. |
| Release & Packaging | `docs/engineering/07_release_rules.md` & `docs/engineering/09_macos_media_runtime_and_packaging.md` | Versioning, signing, notarization, App Sandbox policy, bundled `FFmpeg`/`libass` runtime layout, and bundle verification. |
| Debug In-App E2E Protocol | `docs/engineering/08_end_to_end_testing.md` | Opt-in `--cueseeker-debug-e2e` controller contract and active runtime verification procedures. |
| URL Scheme | `docs/engineering/10_url_scheme.md` | `cueseeker://` deep-link commands, cue routing, and Markdown link serialization. |

## 4. Conflict Resolution Order

1. `docs/human/` is the highest product and requirement authority. If engineering docs, source comments, prototypes, or implementation assumptions conflict with `docs/human/`, stop and report the conflict to the owner.
2. When two documents under `docs/human/` disagree without explicit precedence, the document with the newer Git commit timestamp governs.
3. When two files under `docs/engineering/` disagree, resolve and deduplicate them in favor of the canonical document in Section 3 before relying on either rule.

## 5. Current Strategic Priorities

1. Keep `docs/human/design/` accurate as the concise record of accepted product and UI behavior, recording only deltas in `docs/human/requirements/`.
2. Preserve clean frontend and domain boundaries (`CueSeekerCore` pure product semantics, per-domain stores, and thin cross-domain `AppCoordinator`) with zero speculative frameworks.
3. Keep Rust shared-core implementation paused: maintain the `CueSeekerCore` extraction boundary in Swift without adding Rust crates, FFI bridges, fixtures, or shadow-mode scaffolding unless explicitly restarted by the owner.
