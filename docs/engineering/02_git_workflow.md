# Git & AI Collaboration Workflow

Status: Active

## 1. Purpose

This document is the canonical source for Git branch discipline, local commit traceability, complexity control, multi-session collaboration (`Plan` / `Execution` / `Review`), execution prompt construction, and source-verified bug reporting. Documentation hierarchy, language rules, and `docs/human/` write permissions are defined in `docs/engineering/01_documentation_rules.md`.

## 2. Branching & Local-Only Commits

- **Active branch**: `main` is the active integration branch (historical `flutter-baseline` tag and `archive/flutter/` remain read-only archive; retired branches `native-macos-rewrite`, `ui/restructure`, and legacy `claude/*` worktrees must not be reused).
- **Strict branch discipline**: Never create or switch Git branches unless explicitly instructed by the user or specified in the `# 版本` field of the covering requirement.
- **Local commits vs. remote push**: Commit every accepted requirement, code change, and post-acceptance design update locally for granular traceability. **The AI is strictly prohibited from running `git push` or mutating remote repositories**; remote synchronization is performed manually by the repository owner.
- **Mandatory 7-character short hash reporting**: Whenever any Git commit is created during a turn, explicitly report both the **before-modification** and **after-modification** Git versions as **7-character short hashes**.

## 3. Safety & Commit Granularity

- Never run destructive commands (`git reset --hard`, `git clean -fd`, `git checkout -- .`, history rewrites) without explicit user instruction.
- Always inspect `git status` before staging so unrelated working-tree edits are never swept into a commit.
- Commit requirement documents standalone (`docs:`) before committing dependent implementation changes, and commit post-acceptance `docs/human/design/` updates standalone (`docs:`). Include pure-logic unit tests in the same commit as the implementation they verify.

## 4. Commit Message Format (`verify_commit_msg.sh`)

Every commit must use a **single-line pure printable English ASCII** Conventional Commit ending with the single covering requirement path in parentheses:

```text
<type>: <concise multi-word summary> (docs/human/requirements/<requirement>.md)
```

- **Allowed `<type>` prefixes** (lowercase only; scoped prefixes like `feat(ui):` and uppercase prefixes like `Docs:` are forbidden): `feat`, `fix`, `docs`, `refactor`, `perf`, `style`, `test`, `build`, `ci`, `chore`, `revert`.
- **`<summary>`**: Concise multi-word English phrase (single-word summaries like `update` or `fix` and embedded `docs/human/` paths inside `<summary>` are forbidden).
- **Single trailing requirement path**: Even when committing `docs/human/design/` or `docs/engineering/` updates, cite only `(docs/human/requirements/<requirement>.md)` with no leading `/` and no multiple paths; the referenced requirement file must exist in the repository.
- Enforced locally by `.git/hooks/commit-msg` delegating to `scripts/verify_commit_msg.sh` (tested by `scripts/test_verify_commit_msg.sh`).

## 5. Traceability Rules

- Every modification outside `docs/human/` (source code, tests, scripts, build configs, `docs/engineering/`, `docs/changelog.md`) must be covered by its own committed current requirement under `docs/human/requirements/`.
- Never reuse an older requirement to justify a new regression fix, follow-up feature, dependency change, or scope expansion.
- `docs/engineering/records/` is retired and frozen (`docs/engineering/01_documentation_rules.md` Section 3); do not create or update implementation record files.

## 6. Complexity Control & Pre-Commit Subtraction Pass

- **During solution alignment (before drafting requirements)**: State the expected target locations, approximate production code scale, and whether any new standalone module or type is proposed in plain language so over-designed plans are caught upfront.
- **During implementation (Occam's Razor)**: Follow `docs/engineering/04_architecture_rules.md` Section 2.4. Prefer in-place changes, native AppKit/SwiftUI capabilities, design tokens, and small shared helpers; never introduce standalone frameworks, generalized engines, manager layers, or redundant intermediate models without explicit approval.
- **Mandatory pre-commit subtraction pass**: After the first clean build, do **not** commit immediately. Audit `git diff` to: (1) replace hand-rolled state synchronization with native AppKit/SwiftUI default behavior wherever native behavior suffices; (2) inline single-use wrapper structs, forwarding closures, and pass-through methods; and (3) delete superseded files, properties, and dead compatibility branches in the same commit.
- **During acceptance tuning**: When an edge case or defect surfaces during review/acceptance, inspect whether the previous edit took a roundabout path or added redundant state; simplify by removing excess branches before changing logic, never stacking extra boolean flags onto tangled code.
- **Benchmark & build integrity**: If an agreed benchmark (such as `SearchBench`) regresses, stop and report the measurement rather than keeping a negative optimization. Build/dependency changes must preserve existing override semantics and verify actual linked/loaded libraries.

## 7. Session Roles & Non-Duplicating Handoff Protocol

### 7.1 Collaboration Modes & Splitting Confirmation

- **Discussion by default**: Treat every prompt strictly as discussion/analysis unless the user explicitly instructs to modify, implement, create, or commit.
- **Role modes**:
  - **Default (`Plan + Review` separated from `Execution`)**: Current session aligns on the solution, drafts the requirement, outputs ready-to-copy Chinese `Execution` prompt(s), and later reviews the resulting commits and handles post-acceptance design evaluation.
  - **3-Way Separation (`Plan` / `Execution` / `Review`)** or **3-in-1 (Current Session Direct Execution)**: Used when explicitly requested by the user (3-in-1 emits no `Execution` prompt).
  - **Role-scoped `docs/human/` boundary**: Only `Plan` / `Review` sessions may write `docs/human/` files — and strictly after displaying the verbatim code blocks in chat and receiving explicit per-turn user approval (`docs/engineering/01_documentation_rules.md` Section 5). Independent `Execution` sessions remain strictly read-only on `docs/human/`.
- **Mandatory split confirmation**: Never force-split tasks by default. Whenever the user asks to draft a requirement without stating whether to run a single execution, split 1 requirement into `N` serial steps, or split into `N` sequential requirements, briefly confirm the splitting choice first before outputting the final requirement and prompt(s).

### 7.2 Execution Prompt Construction (Layer 4)

Follow the Four-Layer Hierarchy in `docs/engineering/01_documentation_rules.md` Section 2. Write every `Execution` prompt in **Chinese** inside a standalone `text` fenced code block (retaining English only for file paths, code identifiers, CLI commands, and commit messages). Keep prompts focused (`~3,500–5,500` chars) without restating standing `GEMINI.md` / `docs/engineering/` prose or copying paragraphs already written in a Temporary Living Plan or Requirement Document:

1. **Required Reading**: Temporary Living Plan path (read-only, if one exists for the series), relevant `docs/engineering/` sections (`02`, `04`, `06`), cited `docs/human/design/` files, and the target `docs/human/requirements/<requirement>.md` path.
2. **Pre-Edit Git Check**: Verify clean prerequisite baseline hash; if the requirement file is already saved on disk by the user/planner but uncommitted, commit it standalone first (stop if missing; `Execution` session must never edit `docs/human/`).
3. **The Four Task-Specific Execution Anchors**:
   - **Negative anti-overengineering guardrails**: Explicitly forbid known pitfalls for this task (e.g., copying browser async timers/DOM observers into native AppKit, adding shadow caches or unrequested abstractions).
   - **Concrete reuse anchors & mandatory deletion list**: Name the exact existing primitives/stores to reuse, the exact superseded files/methods/enums to delete in the same commit, and the expected net code-line discipline.
   - **External reference paths & headless verification command**: Specify exact reference source files (if applicable) plus `swift build --package-path apps/macos-native` and the exact targeted `--filter` pure-logic `swift test` command (forbidding unfiltered `swift test`, fake windows, and production test backdoors per `docs/engineering/06_testing_rules.md`).
   - **Step boundaries & prerequisites**: State the current baseline short hash and forbid touching files/scope reserved for subsequent steps `k+1..N` (for small standalone tasks without a Living Plan, state the first three anchors concisely in the prompt).
4. **Closing Requirements**: Pre-commit subtraction audit on `git diff`, single-line ASCII commit citing `(docs/human/requirements/<requirement>.md)` (no `docs/engineering/records/` file, no branch switch, no `git push`), and concise Chinese summary reporting before/after 7-character short hashes, diff stats, and build/test results.

For serial multi-step work: 1 shared requirement split into `N` steps outputs 1 filename block + 1 requirement block + `N` numbered prompts (`Step 1/N` commits the requirement if uncommitted; `Steps 2..N` verify it is already committed); `N` independent requirements output each requirement's filename + body + prompt in order. State the handoff cadence (`execute -> review -> next`) briefly outside the code block.

## 8. Communication, Prototypes & Source-Verified Bug Reporting

- **Plain, user-observable communication**: Keep responses concise with **key conclusions in bold**. Explain causes, behavior, and plans through real in-app screens and minimal concrete user actions first; code identifiers and internal state names serve only as supporting locations and must never replace observable UI descriptions or invent convoluted fictional scenarios.
- **Socratic alignment mode**: When the user starts an iterative narrowing discussion, answer each question narrowly with bold conclusions and factual evidence without jumping ahead into unrequested design or code edits.
- **Native-first UI & HTML prototypes**: Active UI implementation is Swift-first against `docs/human/design/ui/` (`UI Index.md`). Self-contained HTML files under `ui/prototypes/` are collaboration/review references only and never override `docs/human/design/ui/` or justify native regressions; if the user supplies an HTML draft, confirm prototype-first vs. Swift-first intent when ambiguous.
- **Source-verified bug reporting (all stages: alignment, debugging, discussion, and Code Review)**:
  1. **Verify real UI entry points & design specs first**: Cross-check source code (exact labels, controls, menus, shortcuts) and `docs/human/design/` before reporting any suspected bug or collateral issue. Drop unreachable theoretical branches; never frame existing compliant behavior as a bug (label it as an anti-regression invariant); and state duplicate-code consolidation plainly as cleanup rather than inventing bugs to justify refactoring.
  2. **Mandatory 3-part plain-language reproduction & human confirmation gate**: Present any suspected bug strictly as **(1) one-sentence screen symptom + (2) exact `1 -> 2 -> 3` in-app UI/pointer/key reproduction steps + (3) expected vs. actual behavior**. During Code Review, output only those three parts and stop for human verification before proposing a fix or prompt; during alignment/discussion, list any collateral suspected bugs separately for human reproduction first and never fold unconfirmed items into requirement scope.
  3. **Align on root cause & subtraction fix after confirmation**: Once the user confirms reproduction, explain plainly why it happened and the minimal fix location/approach, generating a fix prompt or editing code only after explicit user approval.
