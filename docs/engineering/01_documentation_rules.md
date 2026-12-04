# Documentation Rules

Status: Active

## 1. Purpose

This document is the single canonical source for CueSeeker's documentation structure, four-layer collaboration hierarchy, language rules, requirement validation, `docs/human/` write permissions, legacy records freeze, and changelog policy.

## 2. Four-Layer Collaboration Information Hierarchy

To prevent context bloat, instruction dilution, and cross-file drift, project rules and task instructions are partitioned across four non-overlapping carriers. Never copy long blocks verbatim from one layer into another:

| Layer | Version Control | Canonical Role & Non-Duplication Boundary |
| --- | --- | --- |
| **1. Standing Authority** (`docs/human/design/`, `docs/engineering/`, global agent config) | Tracked in Git (except machine-global agent config) | Long-lived product truth, UI/component/layout specs, and standing engineering rules. Define each rule once in its canonical file and cross-reference elsewhere. |
| **2. Temporary Living Plan** (created on demand for multi-step coupled work; omitted for small standalone tasks) | **Outside Git** | Ephemeral cross-step ledger holding shared phase guardrails, cross-step non-overlap contracts, current baseline 7-character Git short hash, and `<= 3`-line (`<= 150`-char) completed summaries (delete completed to-do contracts immediately to prevent bloat). Mandatory read-only context for `Execution` sessions when present. |
| **3. Requirement Document** (`docs/human/requirements/`) | Tracked in Git | Concise per-task change delta, explicit out-of-scope / anti-regression boundaries, compact state tables (prefer tables whenever 3+ states or regions interact), and minimal observable acceptance checks. Reference `docs/human/design/` instead of restating unchanged behavior. |
| **4. Execution Session Prompt** (ephemeral cross-session handoff) | **Outside Git** | Required reading paths plus task-specific guidance unsuitable for open-source requirements and not already stated in a Temporary Living Plan — specifically the four execution anchors defined in `docs/engineering/02_git_workflow.md` Section 7.2. |

## 3. Documentation Structure & Authority

```text
docs/
  human/
    requirements/
    design/
      Design Index.md
      ui/
      data/
      workbench/
      playback/
  engineering/
    00_project_governance.md ... 10_url_scheme.md
    records/          (frozen legacy archive; no new or modified files)
  changelog.md
```

- **`docs/human/design/`**: Authoritative source for stabilized post-acceptance product meaning, workflows, UI rules, tokens, components (`C-xx`), and layouts (`L-xx`). `Design Index.md` routes across `ui/`, `data/`, `workbench/`, and `playback/`. For any UI task, read `docs/human/design/ui/UI Index.md`, `UI Design Rules.md`, and `UI Interaction Rules.md` first, then load only the specific component/layout/token files involved.
- **`docs/human/requirements/`**: Historical and current change requests. Every repository change outside `docs/human/` requires its own committed requirement document.
- **`docs/engineering/`**: Standing engineering, architecture, database, testing, packaging, and workflow constraints.
- **`docs/engineering/records/` (Retired & Frozen)**: Product design documents, requirement documents, and requirement-linked Git commits provide complete design and implementation traceability. Creating or modifying files under `docs/engineering/records/` is abolished (enforced by `scripts/verify_engineering_doc_lang.sh`). Existing committed files remain untouched as legacy archive and are never a rule source.
- **`docs/changelog.md`**: Milestone-level and user-visible project progress.

## 4. Documentation Language

All AI-maintained repository documentation outside `docs/human/` (`docs/engineering/*.md`, `docs/changelog.md`, and release notes) must be written in English:

- Bare Chinese/CJK headings, section titles,prose, and full-width punctuation are forbidden even when chat discussions and requirements are in Chinese.
- Literal non-English UI strings, external titles, or search query examples may appear only when wrapped in fenced code blocks, inline backticks (`` `...` ``), or ASCII quotes (`"..."` or `'...'`).
- Enforced on staged changes via `.git/hooks/pre-commit` running `scripts/verify_engineering_doc_lang.sh` (tested by `scripts/test_verify_engineering_doc_lang.sh`).

Documents under `docs/human/` use the owner's chosen language (Chinese by default).

## 5. Role-Scoped `docs/human/` Write Rules

Human ownership of `docs/human/` is enforced by mandatory pre-display and explicit per-turn owner approval, split by session role:

1. **`Plan` and `Review` Sessions (Conditional Write After Explicit Approval)**:
   - **Requirements (`docs/human/requirements/`)**: Must first display the complete requirement in chat using two separate fenced code blocks — first a `text` block containing only the bare filename `YYYYMMDD-<Category>-<English Title>.md`, and second a `markdown` block containing the full requirement body. Only after the user explicitly approves creating or updating the requirement in a subsequent message may the `Plan` session write that exact verbatim content to disk and create a standalone `docs:` commit.
   - **Design Specifications (`docs/human/design/`)**: Pure refactors or performance optimizations that preserve documented product and UI behavior require **no** `docs/human/design/` edits (state this explicitly after acceptance). When accepted product or UI rules change, wait until user acceptance is complete, then display each proposed minimal product-level edit in chat (target file/section and standalone before/after labels outside code blocks, with verbatim before-text and verbatim after-text in separate fenced code blocks). Only after the user explicitly approves applying those edits may the `Plan` / `Review` session edit the target file(s) with the exact approved text and create a standalone `docs:` commit.
2. **Independent `Execution` Sessions (Strictly Read-Only)**:
   - Coding `Execution` sessions must **never** create, edit, overwrite, rename, or delete any file under `docs/human/` under any circumstances. If a required requirement file is missing or uncommitted, check `git status`: standalone-commit an already-saved requirement file if authorized by the prompt, or stop immediately and report the blocker.

## 6. Requirement Document Format & Pre-Commit Validation

Every newly staged or modified file under `docs/human/requirements/` is validated automatically by `.git/hooks/pre-commit` delegating to `scripts/verify_requirement_doc.sh` (tested by `scripts/test_verify_requirement_doc.sh`; historical committed requirements remain untouched):

1. **Filename**: Must live directly under `docs/human/requirements/` and match `YYYYMMDD-<Category>-<English Title>.md`, where `YYYYMMDD` is a valid calendar date, `<Category>` is one of `Feature`, `Bug`, `UI`, `Performance`, `Engineering`, or `Docs`, and `<English Title>` uses printable ASCII letters, digits, single spaces, or hyphens.
2. **Exact Section Skeleton**: Must contain these four level-1 headings in exact order, each with a non-empty body and no leading content before `# 版本`:
   - `# 版本` (target branch, e.g., `main`)
   - `# 关联设计` (existing `docs/human/design/...md` paths, or explicit `无` / `None` when no product/UI design applies)
   - `# 需求描述` (concise delta, explicit non-overlap / anti-regression boundaries, and compact tables when 3+ states/regions cross; whenever a change upgrades or downgrades the database schema, explicitly declare it and its older-client compatibility impact per `docs/engineering/05_database_rules.md` Section 3; do not copy unchanged `docs/human/design/` sections)
   - `# 验收标准` (concise observable UI/behavioral verification steps without repeating `# 需求描述` prose verbatim)
3. **Design Path Integrity**: Every `docs/human/design/...md` path cited in `# 关联设计` must exist in the repository.
4. **Forbidden Leakage**: Requirement bodies must never contain machine-local paths (`/Users/`, `/Volumes/`, `file://`, `~/`, `$HOME`), build/test/Git CLI commands (`swift build`, `swift test`, `git commit`, etc.), engineering doc or agent config paths (`docs/engineering/`, `GEMINI.md`), external library internal symbol references, or application source paths and code file suffixes (`apps/macos-native`, `Sources/`, `Tests/`, `.swift`, `.rs`, `.h`, `.c`, `.m`, `.sh`, `.py`).

## 7. Changelog Policy

`docs/changelog.md` records milestone outcomes and meaningful user-visible or architectural changes under `Unreleased` until tagged for release:

- **Update when**: A milestone completes or changes status; user-visible workflows, product scope, or documented acceptance rules materially change; a major architecture, schema, sandboxing, or release rule is adopted; or preparing a release tag.
- **Skip when**: Internal refactors, code/doc slimming with unchanged product behavior, pure formatting/wording cleanup, test-only maintenance, or transient work in progress.
