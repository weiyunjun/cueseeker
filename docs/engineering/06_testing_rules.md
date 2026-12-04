# Testing & Performance Gates

Status: Active

## 1. Purpose

This document defines automated pure-logic testing boundaries, headless test execution rules, `SearchBench` performance gates, and the division between automated verification and human end-to-end acceptance.

## 2. Automated Testing Boundary & Zero-Backdoor Rules

1. **Pure-logic scope only**: AI-authored automated tests are strictly limited to deterministic, UI-independent logic — pure data calculations, `.srt`/`.ass` subtitle parsing, video-to-subtitle matching, `SQLite`/`FTS5` persistence and schema migrations (`0 -> latest` and supported baseline `-> latest` per `docs/engineering/05_database_rules.md` Section 3), `CueSeekerCore` domain rules, and URL/export serialization on core paths and key edge cases (never permuting UI entry points).
2. **No simulated UI or playback tests by default**: Changes to windows, pointer hover, cursor shapes, menus/popovers, optical text centering/typography, accessibility focus rings, or video/subtitle presentation default to build verification (`swift build`), zero regressions in relevant headless pure-logic suites, and human end-to-end acceptance.
3. **Zero fake windows & zero production backdoors**: Never construct fake `NSWindow` / view hierarchies or synthesize mouse/keyboard events inside unit tests, and never add test-only properties, unit-test artificial delay switches, reset hooks, or probe counters to production code (excluding the `#if DEBUG`-only `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` manual-acceptance task delay documented in `docs/engineering/08_end_to_end_testing.md`).
4. **Headless, silent test execution (no window flashing)**:
   - Use `swift build --package-path apps/macos-native` for intermediate compile and type checks.
   - Run `swift test --package-path apps/macos-native` strictly with targeted `--filter <PureLogicSuite>` (or `--skip DebugE2EControllerTests`), keeping legacy test files intact without running unfiltered `swift test` unless explicitly requested by the user.
   - Any test instantiating a media player must mute audio output (`volume = 0`); test runs must never emit sound or touch `~/Library/Application Support/CueSeeker/{debug,release}/`.

## 3. Core Pure-Logic Coverage Expectations

- **Subtitle parsing & matching**: Valid and malformed `.srt` and `.ass` files (`[Events]` custom `Format:` order, `Comment` exclusion, override-tag stripping, `\N` line breaks, vector drawing `\p` exclusion from search text, exact-timestamp `Cue Group` grouping without tolerance merging), Finder-like natural ordering, and complete-basename-first video matching with single-suffix fallback.
- **Database & search semantics**: Isolated temporary SQLite databases verifying fresh schema creation, forward migrations preserving durable `Library` history and `Excerpt` relations, individual-`Cue` line-level query validation (rejecting cross-line-only matches), kana/CJK/literal matching, facet count aggregation, and folder-removal/reindex reconciliation.
- **ASS preparation & pure geometry math**: Pure-logic coverage for font-alias script rewriting, `>= 256 KB` complexity-aware ASS segment windowing and algorithm-version invalidation, unchanged-frame crop reuse, dynamic table row-height math (`max(48, H_max + 24)`), and pure scroll/selection state machines.

## 4. Search Optimization Gate (`SearchBench`)

Search performance changes must be benchmark-led and verified headlessly without opening app windows:

- **Standard command**:
  ```bash
  swift run --package-path apps/macos-native -c release SearchBench "$HOME/Library/Application Support/CueSeeker/release/CueSeeker.sqlite" --headless-cold
  ```
- **True-cold protocol**: 5 round-robin cycles across `大丈夫` -> `今日` -> `の`, copying an uncached DB snapshot (`F_NOCACHE=1` before write) and opening read-only with `directIO: true` (`F_NOCACHE=1`, `F_RDAHEAD=0`, `PRAGMA mmap_size = 0`), exercising the full 100ms debounce, FTS5 streaming, `CueContentStore` installation, `CueFacetSnapshot` aggregation, and table row-store assembly.
- **Reference baseline (1.0 GB DB, Schema 55, 76,817 `の` cues)**:

| Query | Results | Files | E2E 1st Screen Avg | E2E Full Avg | Pure Backend 1st Avg | Pure Backend Full Avg (`DB` + `MainActor`) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `大丈夫` | 1,462 | 498 | **128.29 ms** | **158.43 ms** | **24.56 ms** | **54.69 ms** (`54.08` + `0.62`) |
| `今日` | 2,300 | 497 | **138.91 ms** | **187.28 ms** | **34.60 ms** | **82.97 ms** (`82.03` + `0.94`) |
| `の` | 76,817 | 637 | **129.64 ms** | **653.14 ms** | **25.89 ms** | **549.40 ms** (`503.00` + `46.40`) |

- If a targeted metric regresses, stop and report the measurement; revert or disable negative optimizations unless explicitly approved by the owner with a documented rationale.

## 5. Playback & Runtime Acceptance Principles

- **Unsandboxed measurement**: Playback memory (private resident / physical footprint), decode latency, read-ahead stall unity (audio, video, and subtitles pausing together), and modal keyframe scrubbing must be evaluated outside execution sandboxes and validated perceptually by the user.
- **ASS fidelity**: Verify `libass` rendering against system-installed fonts (including CoreText CJK name aliasing such as `方正准圆_GBK` -> `FZZhunYuan-M02`), non-blocking video open/seek before ASS preparation completes, and clean overlay alignment across windowed and native fullscreen playback.
- **Regression policy**: Add concise pure-logic unit tests only when a bug lies in deterministic domain/parser/database logic; verify UI, input, layout, and playback presentation fixes via clean builds, headless pure-logic regression checks, and user E2E acceptance.
