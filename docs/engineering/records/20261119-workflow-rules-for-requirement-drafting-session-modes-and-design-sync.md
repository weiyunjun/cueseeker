# 2026-11-19 Workflow Rules For Requirement Drafting, Session Modes, And Design Sync

## Covering Requirement

- `docs/human/requirements/20261119-Engineering-Workflow Rules For Requirement Drafting Session Modes And Design Sync.md`

## Summary of Steps

1. Updated `docs/engineering/01_documentation_rules.md` (`### 4.1 Human-Owned Design and Requirements`):
   - Documented the requirement filename format (`YYYYMMDD-<Category>-<English Title>.md`) and enforced concise requirement-only scope excluding engineering rules, implementation plans, code symbols, and machine-local paths.
   - Documented that `docs/human/design/` captures stabilized post-acceptance product/UI outcomes rather than development guides, requiring explicit reporting when pure performance or internal changes need no design update and minimal product-level updates when behavior changes.
2. Updated `docs/engineering/02_git_workflow.md` (`## 11. AI Assistant Interaction Rules`):
   - Enforced the two-block requirement output convention (`text` fenced code block with bare filename only, never replaced by Markdown headings or inline code, plus `markdown` fenced code block with concise requirement content only).
   - Formalized the three session collaboration modes (`Plan`, `Execution`, `Review`), defaulting to `Plan + Review` separated from `Execution` unless explicitly switched to three-way separation or 3-in-1 combined execution.
   - Required explicit confirmation from the user whenever the user requests requirement output without stating whether to keep a single execution or split into serial steps or serial requirements, prohibiting forced splitting.
   - Standardized the mandatory five-item `Execution` session prompt checklist and serial multi-session variants (single requirement split into `N` steps vs. `N` sequential independent requirements), including prerequisite tracking, anti-ahead boundaries, headless testing rules, and commit/hash reporting.
   - Extended the post-acceptance `docs/human/` sync rule to check and explicitly report pure performance/refactor exemptions first before proposing minimal product-level diffs with labels outside and verbatim lines inside separate fenced code blocks.
3. Synchronized the machine-local global `GEMINI.md` workflow rules with the updated repository engineering rules.

## Verification & Outcome

- Ran `scripts/verify_engineering_doc_lang.sh` on `docs/engineering/01_documentation_rules.md`, `docs/engineering/02_git_workflow.md`, and `docs/engineering/records/20261119-workflow-rules-for-requirement-drafting-session-modes-and-design-sync.md` (passed with zero violations).
- Checked `git status` and `git diff` to confirm only `docs/engineering/01_documentation_rules.md`, `docs/engineering/02_git_workflow.md`, and this implementation record are modified in the repository, with zero modifications to production source code, tests, or `docs/human/`.
- Outcome matches all acceptance criteria in the covering requirement document.
