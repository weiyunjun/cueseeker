# Git Workflow

Status: Draft

## 1. Purpose

This document defines Git workflow rules for CueSeeker.

Git history should preserve meaningful project stages and make active macOS
development reviewable.

## 2. Repository State

The repository has already been initialized for the native rewrite.

Known baseline:

- Baseline commit: `064fa30 Baseline Flutter implementation`
- Baseline tag: `flutter-baseline`
- Archive commit: `b7db6de Archive: move Flutter implementation under archive/flutter`
- Active branch: `main`

Rules:

- The archived Flutter implementation must remain available under `archive/flutter/`.
- Active native macOS work is based on `main`.
- The previous `native-macos-rewrite` branch is retired and must not be used
  for new work.
- The previous `ui/restructure` branch is retired after its accepted work moved
  into `main`; it must not be used for new work.
- Do not rewrite the baseline or archive history.

## 3. Branching Rules

The stable integration branch is:

```text
main
```

Small, tightly scoped changes may be committed directly on `main` when the
owner explicitly asks for the modification and the change is low risk.
Major features, risky UI work, long-lived experiments, and work that benefits
from review isolation should start from `main` on a feature branch.

Feature branch naming:

```text
feature/<short-topic>
```

Examples:

```text
feature/anki-export
feature/search-polish
feature/playback-export
```

Rules:

- Create feature branches from the current `main`.
- Keep feature branch commits small and reviewable.
- Merge or otherwise integrate accepted feature work back to `main` before
  treating it as stable project direction.
- Delete retired or completed local feature branches after their useful work is
  integrated or explicitly abandoned.
- Do not create `git worktree`s or per-session `claude/*` branches for normal
  ongoing development. Any worktrees or `claude/*` branches left by earlier
  tooling are legacy, are not part of the current workflow, and may be removed.
- Do not mix unrelated documentation, architecture, database, UI, and playback changes in one large commit.
- Keep experimental work behind proposals or ADRs before it becomes stable implementation.

## 3.1 Remote Synchronization Rules

Local Git commits and GitHub remote pushes are explicitly decoupled:

Rules:

- Every accepted modification must be committed locally to preserve granular,
  reviewable history and requirement traceability.
- Do not push to the remote GitHub repository automatically or on every single local commit.
- Pushing to GitHub is reserved for meaningful milestones, version releases,
  or explicit manual synchronization by the repository owner.
- The AI is strictly prohibited from running `git push` or interacting with remote
  repositories unless explicitly instructed by the owner.

## 4. Commit Granularity

Commits should represent understandable project steps.

Recommended commit boundaries:

- Initialize documentation structure.
- Freeze Flutter baseline.
- Archive Flutter implementation.
- Establish engineering rules.
- Create native macOS app shell.
- Implement local subtitle scanning.
- Implement SRT parsing.
- Implement SQLite schema and migrations.
- Implement FTS search.
- Implement local video timestamp playback.
- Implement macOS experience polish.
- Implement Shiori and personal learning flow.

Rules:

- Avoid arbitrary file-batch commits.
- Avoid mixing mechanical formatting with behavior changes.
- Commit documentation changes separately when they define rules for later implementation.
- Tests should be committed with the implementation they verify when practical.

## 4.1 Complexity Checks

During solution alignment (before drafting requirements):

- State the expected change scope in plain language, including the existing
  places to modify, approximate scale, and whether any new standalone module or
  abstraction is proposed, so over-designed approaches are caught early.

Before implementation:

- Apply the minimum sufficient design rules in
  `docs/engineering/04_architecture_rules.md`.
- Identify the smallest required file set and reuse existing mechanisms where
  possible. Do not introduce a new standalone framework, generalized engine,
  manager layer, or redundant intermediate model without explicit approval.
- If the change adds an abstraction, cache, state source, asynchronous
  lifecycle, or combines independent concerns, report the complexity and a
  smaller or phased alternative before editing.

During acceptance and iterative tuning:

- When an acceptance issue or edge case surfaces, first inspect whether the
  previous edit took a roundabout path or introduced redundant state. Prefer
  simplifying by deleting excess branches and unwinding over-wrapped structures
  rather than stacking extra state flags or patches onto tangled logic.

Before commit:

- Inspect the diff and remove changes that are not required by the accepted
  requirement, including redundant models, forwarding layers, and replaced
  paths introduced or superseded by the change.
- If the actual scope is materially larger than the implementation estimate,
  stop and report it before committing.

## 5. Commit Message Format

Use single-line pure English (ASCII) Conventional Commit messages with mandatory
requirement traceability in trailing parentheses.

Format:

```text
<type>: <summary> (docs/human/requirements/<requirement>.md)
```

Examples:

```text
docs: add settings about page requirement (docs/human/requirements/20261115-Feature-Settings About Page.md)
feat: add settings about page and release update check (docs/human/requirements/20261115-Feature-Settings About Page.md)
fix: fallback debug icon on settings about page (docs/human/requirements/20261115-Feature-Settings About Page.md)
docs: sync settings about page design spec (docs/human/requirements/20261115-Feature-Settings About Page.md)
chore: enforce strict single-line conventional commit hook (docs/human/requirements/20261115-Engineering-Conventional Commit Format And Strict Single-Line Requirement Hook.md)
```

Rules:

- Every commit message must be a single line of printable English ASCII
  characters. Multi-line commit bodies, Chinese characters, and full-width
  punctuation are forbidden (aside from Git's `#` comment lines during editing).
- `<type>` must be one of the allowed lowercase prefixes: `feat`, `fix`, `docs`,
  `refactor`, `perf`, `style`, `test`, `build`, `ci`, `chore`, `revert`.
  Scoped prefixes such as `feat(ui):` and uppercase area prefixes such as
  `Docs:` or `UI:` are forbidden.
- `<summary>` must be a concise multi-word imperative or descriptive English
  phrase. Do not use single-word vague summaries such as `update`, `fix`, or
  `changes`, and do not embed bare `docs/human/` paths inside `<summary>`.
- Whether a commit modifies code or documentation (including adding/updating a
  requirement, syncing `docs/human/design/` after acceptance, or updating
  engineering rules) must be expressed by `<type>` and `<summary>`.
- Trailing parentheses must contain the single relative requirement path
  `(docs/human/requirements/<requirement>.md)` without a leading `/`, without
  `docs/human/design/` or other non-requirement paths, and without multiple
  joined paths, and the referenced requirement file must exist in the
  repository.
- Local validation is enforced via `.git/hooks/commit-msg` delegating to
  `scripts/verify_commit_msg.sh` (tested by `scripts/test_verify_commit_msg.sh`).
  Historical commits prior to this rule remain unchanged.

## 6. Safety Rules

Destructive Git operations must not be run unless explicitly requested.

Do not run by default:

```bash
git reset --hard
git clean -fd
git checkout -- .
```

Rules:

- Do not discard user changes.
- Do not rewrite shared or meaningful history without explicit approval.
- Before committing, inspect `git status` and include only intended files.
- If unrelated files are modified, leave them untouched unless the user asks otherwise.

## 7. Tag Rules

Tags should mark meaningful project points.

Existing required tag:

```text
flutter-baseline
```

Future tag candidates:

- First native macOS shell.
- M1 minimal local loop.
- M2 macOS experience polish.
- M3 Shiori and personal learning flow.

Rules:

- Use tags for meaningful milestones, not every minor change.
- Release tags must align with `docs/engineering/07_release_rules.md` after release rules are active.
- Do not move existing milestone tags without explicit approval.

## 8. Changelog Relationship

Git commits and changelog entries serve different purposes.

Rules:

- Git records concrete file changes.
- `docs/changelog.md` records milestone-level progress.
- Each completed milestone must update the changelog.
- Small internal commits do not need individual changelog entries unless they change user-visible behavior or milestone status.
- Before committing, check whether the change triggers the changelog rules in `docs/engineering/01_documentation_rules.md`.
- When a changelog update is required, include it in the same commit or change set that completes the milestone, accepts the rule, or prepares the release.
- Multiple related small commits may be represented by one changelog entry when they form a single meaningful outcome.

## 9. Documentation Before Implementation

When a technical or product rule is missing, add or update documentation before relying on implementation assumptions.

Rules:

- Every new change must have its own committed requirement under
  `docs/human/requirements/`. When stable behavior or workflow is already
  defined, the requirement should cite the relevant document under
  `docs/human/design/` and describe only the requested delta.
- Product behavior changes must remain aligned with the relevant human-owned
  design under `docs/human/design/`.
- Engineering process or architecture changes must update engineering documents.

## 10. Implementation Traceability

Every new change outside `docs/human/` must be traceable to its own committed
human-maintained requirement document. Stabilized design documents provide the
authoritative behavior and workflow context but do not replace the requirement
for the current change.

This is a project rule for human ownership and review, not only an AI assistant
rule.

Rules:

- Changes outside `docs/human/` include application source, tests, scripts,
  prototypes, build files, configuration files, engineering documents, changelog
  entries, and AI-maintained process records.
- Before a change outside `docs/human/` is implemented or accepted, the
  responsible human owner must create or update the current requirement under
  `docs/human/requirements/`. The requirement should cite the relevant
  stabilized document under `docs/human/design/` when one exists.
- The covering requirement and any necessary design update must be committed
  before the AI modifies files outside `docs/human/`. Uncommitted human-owned
  documents may be reviewed or discussed, but they do not authorize dependent
  AI-maintained documentation or code changes.
- Requirement documents record historical change or implementation requests.
  They should reference rather than restate stable design when possible.
  Design/planning documents record stabilized product content, expected
  behavior, accepted workflows, and decisions that should remain consistent
  across requests.
- If no current human-owned requirement covers a requested change outside
  `docs/human/`, the missing requirement is a process blocker. The human owner
  should create or update it before the change proceeds.
- When a requirement changes, the human-owned document must be updated before
  dependent AI-maintained documentation or code changes proceed.
- The AI must not satisfy this requirement by editing `docs/human/`. It may
  only report that the required human-owned documentation is missing or propose
  text outside `docs/human/` for the human owner to apply manually.
- Each AI-performed change outside `docs/human/` must create or update an
  English implementation record under `docs/engineering/records/` that cites the
  relevant human-owned document and records the steps taken, verification
  performed, and whether the result matched expectations. All AI-maintained
  documentation outside `docs/human/` (`docs/engineering/`, `docs/engineering/records/`,
  and `docs/changelog.md`) must be written in English; literal non-English UI
  strings, external titles, or query examples must be enclosed in fenced code
  blocks, inline backticks, or ASCII quotes rather than written bare in headings
  or prose (enforced on staged `docs/engineering/` and `docs/changelog.md` files
  by `.git/hooks/pre-commit` delegating to `scripts/verify_engineering_doc_lang.sh`,
  tested by `scripts/test_verify_engineering_doc_lang.sh`).
- Every commit — whether changing code, engineering documentation, a
  requirement document, or `docs/human/design/` specifications — must be a
  single line ending with the single covering requirement path in parentheses:
  `(docs/human/requirements/<requirement>.md)`. Do not append `docs/human/design/`
  or multiple paths in the commit message; express whether the commit is a code
  or documentation change through `<type>` and `<summary>`.

## 11. AI Assistant Interaction Rules

Rules:

- For every code modification, the AI must explicitly state both the before-modification version and the after-modification version to the user to prevent them from having to scroll through chat history. All Git Hashes MUST be represented in their short hash format (typically 7 characters).
- For every documentation or code modification outside `docs/human/`, the AI
  must confirm that a committed current human-owned requirement covers the
  change before editing and must use any design document it cites as the stable
  product authority.
- Unless the user provides an explicit instruction to modify code, all user prompts must be treated as discussion or proposal requests. The AI is strictly prohibited from modifying code without explicit permission.
- The AI is strictly prohibited from executing `git push` or pushing commits to remote repositories. Pushing to GitHub is reserved for the human repository owner at milestone or release boundaries.
- Human-owned documentation lives under `docs/human/`. It is the
  authoritative human-maintained documentation area for requirements, design,
  planning, product meaning, and stable human decisions.
- The AI must never create, edit, rename, move, delete, format, or otherwise
  modify files under `docs/human/` at any time. This prohibition still applies
  if a user asks the AI to update a human-owned document. In that case, the AI
  may only provide proposed text, review notes, or a suggested change for the
  human owner to apply manually.
- When the AI proposes edits to a human-owned document after acceptance, it must
  first evaluate whether product behavior, UI, interaction boundaries, data
  meaning, or accepted workflows actually changed; if the change is strictly a
  performance optimization or internal refactor that preserves existing rules,
  the AI must state explicitly that no `docs/human/` modification is needed and
  why. When edits are needed, make minimal product-level updates excluding
  engineering implementation details, and present each change on its own: the
  target file/section as plain text (or readable link), followed by standalone
  before/after labels outside code blocks, and verbatim before/after document
  lines each in its own fenced code block so every block can be copied and
  searched as-is.
- Requirement documents under `docs/human/requirements/` record historical
  change requests or implementation requests. Design and planning documents
  under `docs/human/design/` record stabilized product content and expected
  behavior.
- When drafting a requirement document for `docs/human/requirements/`, the AI
  must name it `YYYYMMDD-<Category>-<English Title>.md` (`Feature`, `Bug`,
  `UI`, `Performance`, `Engineering`, `Docs`) and always output two separate
  fenced code blocks: first a `text` fenced code block containing only the bare
  filename without directory paths or numbering (never substituting plain
  headings or inline code), and second a `markdown` fenced code block containing
  only the concise requirement content (version, related design, requirement
  description, and acceptance criteria), without engineering rules,
  implementation plans, code identifiers, or machine-local paths.
- Session collaboration roles distinguish `Plan` (alignment and requirement
  drafting), `Execution` (implementation, verification, records, and commits),
  and `Review` (Code Review, acceptance checks, and post-acceptance design sync):
  - Unless the user explicitly states otherwise, the default mode after
    alignment is **`Plan + Review` separated from `Execution`**: when the user
    asks to output a requirement document, the current session outputs the
    requirement block(s) and automatically appends ready-to-copy `Execution`
    session prompt(s), then waits to perform Code Review on the resulting
    execution commits.
  - When explicitly requested by the user, switch to full 3-way separation
    (`Plan`, `Execution`, and `Review` in separate sessions) or 3-in-1
    (`Plan + Execution + Review` in the current session, outputting no separate
    `Execution` prompt).
  - Never force-split a task by default. Whenever the user requests
    requirement output without explicitly stating whether to keep a single
    execution or split into serial steps or serial requirements, the AI must
    briefly confirm the splitting choice first regardless of task size before
    emitting the final requirement and prompt(s).
- Every generated `Execution` session prompt must be enclosed in its own `text`
  fenced code block and include five mandatory items: (1) required reading
  (`docs/engineering/02_git_workflow.md` Section 11,
  `docs/engineering/04_architecture_rules.md` Section 2.4 and relevant domain
  sections, `docs/engineering/06_testing_rules.md`, cited `docs/human/design/`
  files, and the target `docs/human/requirements/` path); (2) pre-edit `git
  status` check (commit the user-saved requirement file standalone if
  untracked/modified, stop immediately and remind the user if missing, and never
  create/edit/overwrite `docs/human/`); (3) explicit implementation scope and
  non-overlap boundaries; (4) Occam's Razor and headless testing guardrails
  (`swift build --package-path apps/macos-native` for intermediate checks,
  targeted pure-logic `--filter` runs only, no unfiltered `swift test`, no
  synthetic window harnesses or production test backdoors); and (5) closing
  requirements (English record in `docs/engineering/records/` passing
  `scripts/verify_engineering_doc_lang.sh`, single-line ASCII commit citing
  `(docs/human/requirements/<requirement>.md)`, no `git push` or branch
  switching/creation, and reporting before/after 7-character Git short hashes,
  change scale, and build/test results).
- When serial multi-session execution is chosen, adapt the output explicitly by
  split shape:
  - For one shared requirement split into `N` serial steps: output 1 filename
    block, 1 requirement body block, and `N` numbered `Execution` prompts
    (`Step 1/N` to `Step N/N`), where Step 1 standalone-commits the requirement
    file and Steps `2..N` verify the requirement is already committed in Git.
  - For `N` sequential independent requirements: output each item `1..N` in
    order with its own filename block, requirement body block, and `Execution`
    prompt block, where each Step `k` standalone-commits its own requirement `k`.
  - Each serial prompt `k` must state its prerequisite (prior steps/requirements
    `1..k-1` committed and reviewed/accepted), strictly forbid implementing work
    belonging to subsequent steps/requirements `k+1..N`, and summarize the
    serial execution/review handoff sequence outside the code block.
- When `docs/human/` conflicts with AI-maintained documentation,
  implementation assumptions, source comments, or code names, the AI must treat
  `docs/human/` as the stronger product/documentation authority, report the
  conflict, and ask for alignment before relying on the conflicting lower
  authority source.
- `docs/human/` is the highest-priority rule source. Where it conflicts with any
  other source, `docs/human/` decides.
- When one human-owned document contradicts itself, the AI must stop and report
  the conflict. It must not pick one reading and continue.
- When two human-owned documents disagree and neither states which one applies,
  the more recently modified document decides. The deciding date is the
  document's last Git commit time, not the date in its file name.
- If a human-owned document is ambiguous, incomplete, or hard for the AI to
  understand, the AI must report the unclear point and ask for clarification or
  suggest explanatory text outside `docs/human/`. It must not silently reinterpret
  or directly fix the human-owned document.
- If the current human-owned requirement or a necessary design update is
  missing or uncommitted, the AI must report the blocker. It may help review or
  commit human-owned documentation when explicitly asked, but it must not
  modify files outside `docs/human/` until the covering requirement and any
  necessary design update are committed.
- The AI must not use an older human-owned requirement as authority for a new
  regression fix, same-area follow-up, build behavior change, runtime dependency
  change, or scope expansion unless that older document explicitly covers the
  requested work. New regressions and new implementation requests require their
  own current human-owned requirement before dependent changes proceed.
- Build and dependency fixes must preserve existing build override semantics
  unless the human-owned requirement explicitly asks to change them. If a fix
  changes compiler include paths, linker search paths, runtime library roots, or
  fallback dependency selection, verification must check the actual linked or
  loaded dependency, not only that compilation succeeds.
- For every AI-performed change outside `docs/human/`, the AI must create or
  update a matching implementation record under `docs/engineering/records/`
  written strictly in English. The record must identify the relevant
  `docs/human/` document and summarize the implementation steps, verification,
  and outcome. All AI-maintained documents outside `docs/human/` (including
  `docs/engineering/` rules, `docs/engineering/records/` implementation records,
  and `docs/changelog.md`) forbid Chinese headings, section titles, and
  narrative prose even when the covering requirement and chat discussion are in
  Chinese; any literal non-English UI copy, external source title, or query
  example must be wrapped in fenced code blocks, inline backticks (`` `...` ``),
  or ASCII quotes (`"..."` or `'...'`), enforced locally by `.git/hooks/pre-commit`
  (`scripts/verify_engineering_doc_lang.sh`).
- When committing, the AI must format every commit message as a single pure
  English ASCII line `<type>: <summary> (docs/human/requirements/<requirement>.md)`
  following Section 5. Even when committing updates to `docs/human/design/` or
  engineering documents, the trailing parentheses must cite only the single
  covering requirement file under `docs/human/requirements/`.
- Unless the user explicitly asks for a detailed explanation, AI responses
  should be concise and clear, with the most important conclusions emphasized in
  bold so the answer is easy to scan.
- When explaining a bug, regression, fix plan, or implementation approach, the
  AI must use outcome-oriented engineering communication before naming code
  symbols. The explanation should answer, as applicable: why the bug happened,
  what mechanism the fix uses, how the change prevents recurrence, whether the
  approach conflicts with existing design direction, and which execution steps
  are needed with the purpose of each step.
- Code identifiers, file paths, function names, variable names, line numbers,
  and internal state or mechanism jargon are supporting evidence only. They must
  never replace plain user-observable interface symptoms and real minimal UI
  action examples, must not pad simple actions with convoluted fictional
  backstories, and should normally appear after the human-readable summary
  unless the user explicitly asks only for code locations.
- When an implementation step has an agreed benchmark or acceptance metric, and
  the measured result is a regression or does not support the stated goal, the
  AI must stop and report the result before continuing to the next step. It
  must not silently reinterpret the step as a success, layer on an unapproved
  mitigation, or continue the sequence as if the benchmark had passed.
- If benchmark data shows that a change is a negative optimization, the default
  follow-up is to revert or disable that change and document the result. Keeping
  the negative change requires explicit user approval and a documented reason
  separate from the failed performance goal.
- When the user explicitly starts a Socratic architecture alignment session,
  the AI should treat the session as iterative discovery, not implementation.
  The user leads with repeated narrowing questions, and the AI should answer
  each question narrowly, emphasize the key conclusion in bold, state known
  evidence and uncertainty, and avoid expanding into unrelated architecture
  explanation unless asked.
- During a Socratic architecture alignment session, the AI may inspect existing
  project documents and source code to answer factual questions, but must not
  modify files unless the user explicitly changes the session into a
  modification request.
- During a Socratic architecture alignment session, the AI should preserve
  continuity across questions by connecting each answer to the current narrowed
  topic and by surfacing the next most useful distinction only when it helps the
  user choose the following question.
- During the active native UI restructure, App interface implementation is
  Swift-first: after the user explicitly approves App implementation, the AI
  may update native SwiftUI/AppKit code before updating HTML prototypes.
- HTML prototypes under `ui/prototypes/` are reference and review artifacts,
  not the source of truth for active native UI implementation. The accepted
  human-owned UI design under `docs/human/design/ui/` and accepted Swift
  implementation are authoritative.
- The AI must not regress native App behavior just to match static HTML
  prototype data, layout shortcuts, or browser-only implementation details.
- If the user provides an original HTML draft, the AI must confirm whether the
  user wants prototype-first visual alignment or Swift-first implementation.
  The default workflow remains Swift-first unless the user explicitly asks for
  prototype-first work.
- HTML prototypes should be self-contained files with bundled CSS and
  JavaScript unless a documented complex-prototype reason justifies splitting
  assets.
- HTML prototypes should include basic interaction states such as disclosure,
  expansion, menu or popover examples, selected states, hover feedback, pressed
  states, and disabled states where relevant. They do not need to implement real
  product behavior such as video playback, indexing, database access, or
  file-system access.
- Complex UI may be split across multiple focused HTML prototypes when one
  prototype would be difficult to review or edit.
- If an HTML prototype conflicts with the current implemented UI design or
  documented product direction, the AI must explicitly confirm the intended
  direction with the user before implementing the conflicting interpretation.
- Rust shared-core implementation is currently paused. When modifying macOS
  code, the AI must preserve the future shared-core boundary from
  `docs/engineering/04_architecture_rules.md`: product semantics belong in
  `CueSeekerCore` or another isolated product-domain module, SwiftUI/AppKit
  owns presentation and platform interaction, and native playback owns media
  execution only.
- The AI must not add Rust shared-core scaffold, fixtures, FFI, shadow-mode
  code, or production replacement unless the user explicitly restarts the
  shared-core migration.
- Before implementing a new macOS feature, the AI must classify the feature as
  product semantics, platform UI/UX, platform integration, or playback
  execution, and keep durable product meaning out of SwiftUI views, AppKit
  bridges, and native playback classes.
- During solution alignment, the AI must state the expected change scope (target
  locations, rough scale, and whether any new standalone module or abstraction
  is needed) before drafting requirements. During acceptance tuning, the AI must
  audit and simplify roundabout logic or redundant state before adding changes,
  and must never stack state flags onto over-complicated code.
- Automated tests written by the AI are strictly scoped to deterministic pure
  logic (pure data calculation, subtitle parsing, search matching, database
  persistence/migrations, and UI-independent domain rules) on core paths and key
  boundaries. Changes to windows, pointer hover, cursor shapes, menus/popups,
  visual text centering/typography, or video/subtitle frame presentation default
  to build verification, zero regressions in relevant headless/pure-logic test
  suites, and user E2E acceptance without adding new simulated UI or playback
  tests unless explicitly requested. The AI must never build fake windows/view
  hierarchies or synthetic mouse/keyboard events in unit tests, and must never
  add test-only properties, artificial delay switches, reset entry points, or
  probe counters to production code.
- Automated test execution must never flash windows on screen or steal desktop
  focus during development while keeping legacy test files untouched:
  intermediate compile checks must use `swift build --package-path apps/macos-native`,
  and `swift test` runs (including test commands written into cross-session
  implementation prompts) must either `--filter` targeted headless/pure-logic
  test suites or explicitly `--skip` legacy window-popping suites
  (`DebugE2EControllerTests`). Unfiltered `swift test` must never be run
  by default unless explicitly requested by the user.
- Across all collaboration stages (solution alignment, root-cause investigation,
  approach discussion, and Code Review), before reporting any suspected bug or
  collateral unexposed defect, the AI must verify exact UI labels, controls,
  menu items, and shortcut definitions in source code and cross-check the latest
  design and interaction documents under `docs/human/design/` to confirm the
  behavior is not an established product rule. Theoretical branches unreachable
  through ordinary in-app interaction must be dropped directly; the AI must
  never work backward from code-branch differences to fabricate hypothetical UI
  operation sequences, must never frame currently working behavior as an active
  bug (anti-regression constraints must be explicitly labeled as existing
  working behavior), and must never invent bugs to justify refactoring
  (consolidating duplicated logic must be stated plainly as code cleanup). Every
  suspected bug must be presented strictly in concise plain language using the
  three-part format: a one-sentence symptom on the specific screen, concrete UI
  reproduction steps (exact screen, control, and key/pointer actions), and
  expected vs. actual behavior, without internal state or mechanism jargon.
  During Code Review, output must present only those three parts and stop for
  human verification without generating a fix prompt or editing code; during
  solution alignment or approach discussion, any collateral suspected bugs
  beyond the confirmed primary issue must likewise be listed separately with
  concrete reproduction steps for human verification first, and must never be
  included in requirement scope or used to expand change scope before the user
  confirms reproduction. After human confirmation, the AI must first explain in
  plain language why behavior previously worked (or the root cause), how the
  issue arises, and the proposed fix scope/approach, outputting a fix prompt or
  applying edits only after alignment and explicit user instruction.

## The Solution

Four principles in one file that directly address these issues:

| Principle | Addresses |
|-----------|-----------|
| **Think Before Coding** | Wrong assumptions, hidden confusion, missing tradeoffs |
| **Simplicity First** | Overcomplication, bloated abstractions |
| **Surgical Changes** | Orthogonal edits, touching code you shouldn't |
| **Goal-Driven Execution** | Verifiable success criteria matched to pure-logic vs UI/playback boundaries |

## The Four Principles in Detail

### 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

LLMs often pick an interpretation silently and run with it. This principle forces explicit reasoning:

- **State assumptions explicitly** — If uncertain, ask rather than guess
- **Present multiple interpretations** — Don't pick silently when ambiguity exists
- **Push back when warranted** — If a simpler approach exists, say so
- **Stop when confused** — Name what's unclear and ask for clarification

### 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

Combat the tendency toward overengineering:

- No features beyond what was asked
- No abstractions for single-use code
- No "flexibility" or "configurability" that wasn't requested
- No error handling for impossible scenarios
- If 200 lines could be 50, rewrite it

**The test:** Would a senior engineer say this is overcomplicated? If yes, simplify.

### 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:

- Don't "improve" adjacent code, comments, or formatting
- Don't refactor things that aren't broken
- Match existing style, even if you'd do it differently
- If you notice unrelated dead code, mention it — don't delete it

When your changes create orphans:

- Remove imports/variables/functions that YOUR changes made unused
- Don't remove pre-existing dead code unless asked

**The test:** Every changed line should trace directly to the user's request.

### 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform imperative tasks into verifiable goals:

| Instead of... | Transform to... |
|--------------|-----------------|
| "Add validation" | "Write pure-logic tests for invalid inputs, then make them pass" |
| "Fix a pure-logic / parser / DB bug" | "Write a concise pure-logic test that reproduces it, then make it pass" |
| "Fix a UI / hover / typography / playback presentation issue" | "Verify build + relevant headless pure-logic tests pass with zero window popups or regressions, then hand off for user E2E acceptance (no synthetic UI/playback test harnesses)" |
| "Refactor X" | "Ensure build and existing tests pass before and after" |

For multi-step tasks, state a brief plan:

```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let the LLM loop independently. Weak criteria ("make it work") require constant clarification.
