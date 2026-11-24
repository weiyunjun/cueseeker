# Repository Structure

Status: Active

## 1. Purpose

This document defines the top-level directory layout and file placement boundaries for CueSeeker.

## 2. Repository Layout

```text
CueSeeker/
  apps/
    macos-native/           Active native macOS Swift package (Sources/ & Tests/)
  archive/
    flutter/                Frozen legacy Flutter implementation (read-only reference)
  docs/
    human/
      requirements/         Committed per-change requirement documents
      design/               Human-owned product, data, workbench, playback & UI specs
        Design Index.md
        ui/
        data/
        workbench/
        playback/
    engineering/            Canonical English engineering rule documents (00..10)
      records/              Frozen legacy implementation archive (no new/modified files)
    changelog.md            Milestone and user-visible progress log
  ui/
    prototypes/             Self-contained HTML collaboration prototypes
    references/             Visual reference material
    assets/                 Shared prototype assets
  scripts/                  Build, packaging, media runtime & Git hook verification scripts
```

## 3. Placement & Ownership Rules

- **Active application (`apps/macos-native/`)**: All active macOS Swift targets (`CueSeekerCore`, `CueSeekerPlayback`, `CueSeekerApp`, `SearchBench`, C bridges, and test suites) live here. Keep build outputs scoped to uncommitted build directories.
- **Archived implementation (`archive/flutter/`)**: Read-only historical reference. Never import into active native targets or modify without an explicit archival maintenance requirement.
- **Documentation (`docs/`)**: Governed by `docs/engineering/01_documentation_rules.md`. Temporary multi-step Living Plans stay outside the repository so they never pollute version control.
- **Engineering document set (`docs/engineering/`)**:
  - `00_project_governance.md`
  - `01_documentation_rules.md`
  - `02_git_workflow.md`
  - `03_repository_structure.md`
  - `04_architecture_rules.md`
  - `05_database_rules.md`
  - `06_testing_rules.md`
  - `07_release_rules.md`
  - `08_end_to_end_testing.md`
  - `09_macos_media_runtime_and_packaging.md`
  - `10_url_scheme.md`
- **UI artifacts (`ui/`)**: Local HTML prototypes belong in `ui/prototypes/` (never under `docs/`) and remain subordinate to `docs/human/design/ui/`.
- **Automation scripts (`scripts/`)**: Deterministic build, packaging, and local pre-commit / commit-msg verification scripts (`verify_commit_msg.sh`, `verify_engineering_doc_lang.sh`, `verify_requirement_doc.sh`, and their `test_*` suites). Scripts must never embed hidden product behavior.
- **Uncommitted local artifacts**: Build products, local/debug/release SQLite databases, daily application logs, dependency caches, and temporary Living Plans must never be committed to Git.

## 4. Structural Changes

Adding a new top-level directory, moving major directories, or changing the canonical `docs/engineering/` file set requires explicit owner approval and a matching update to this document and `docs/engineering/00_project_governance.md`.
