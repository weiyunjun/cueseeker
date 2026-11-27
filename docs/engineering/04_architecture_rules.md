# Architecture Rules

Status: Active

## 1. Purpose

This document defines the canonical architecture, module ownership, frontend layering, playback, file-access, diagnostic, and security constraints for the native macOS implementation of CueSeeker. Stable product meaning and UI specifications belong in `docs/human/design/`.

## 2. Architecture Principles & Shared-Core Boundary

### 2.1 Core Principles

- Preserve accepted product and UI behavior (`docs/human/design/`) while keeping module boundaries clean and independently testable.
- Prefer native macOS capabilities (`SwiftUI` + `AppKit` bridges, `CoreText`, `VideoToolbox`, `AVAudioEngine`) wherever they satisfy product requirements cleanly.
- Keep persistent state local in `SQLite` (`FTS5`) and environment-isolated `Application Support` directories unless a future requirement explicitly changes storage scope.
- Record hard-to-reverse platform, runtime, sandboxing, or schema decisions in engineering rules and ADRs before implementation depends on them.

### 2.2 Paused Rust Shared-Core Boundary (`CueSeekerCore` vs. Platform Layers)

- CueSeeker keeps native UI shells per platform while isolating cross-platform product semantics so macOS and a future Windows app do not reimplement domain rules separately.
- **Rust shared-core migration remains paused**. Do **not** add Rust crates, FFI bridges, fixtures, shadow-mode runners, or cross-language scaffolding unless the project owner explicitly restarts shared-core migration.
- While macOS leads in Swift, classify every change upfront and enforce strict target separation:
  1. **Product semantics (`CueSeekerCore`)**: Database bootstrap/migrations, local & remote folder indexing, `.srt`/`.ass` parsing, subtitle-to-video matching, literal/normalized Search & FTS validation, `Library` & `Excerpt` domain rules, `Cue` identity/tombstone resolution, Anki/deep-link payload rules, and pure playback boundary math (such as cue auto-pause timestamps and compaction thresholds).
  2. **Platform presentation & orchestration (`CueSeekerApp`)**: Window/input/accessibility primitives, design-system components, declarative SwiftUI/AppKit views, per-domain observable stores, and thin cross-domain routing.
  3. **Media execution (`CueSeekerPlayback` & C bridges)**: Media demux/decode, video/audio rendering, `libass` overlay rendering, timeline scrubbing, fullscreen space lifecycle, and native resource release. `CueSeekerPlayback` must never own Search, Library, Excerpt, or SQLite queries.

### 2.3 Minimum Sufficient Design (Occam's Razor)

- Use the smallest change set, fewest types, and fewest states that satisfy the covering requirement.
- Prohibitions on hardcoding and private special-case implementations require product and visual consistency with `docs/human/design/` (no undocumented magic numbers or ad-hoc interaction exceptions) — they do **not** justify building heavy generalized frameworks, manager layers, or redundant intermediate models. Prefer design tokens, native AppKit/SwiftUI defaults, and small shared functions.
- Delete superseded files, adapters, forwarding wrappers, and dead branches in the **same commit** that replaces them. Permanent pass-through facades are forbidden.
- Production code must never expose test-only properties, unit-test artificial delay switches, reset hooks, or probe counters (excluding the `#if DEBUG`-only `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` manual-acceptance task delay documented in `docs/engineering/08_end_to_end_testing.md`, which is compiled out of Release builds).

## 3. Target Platform & Application Stack

- **Platform**: macOS (`arm64`), minimum deployment target **`macOS 13.0 Ventura`** (`apps/macos-native/Package.swift`). Raising the minimum macOS version (for example, to adopt macOS 14 `@Observable`) requires explicit owner approval, an ADR, and synchronized engineering doc updates before code relies on it.
- **Accepted ADRs**:
  - **ADR-0002**: Swift, SwiftUI + AppKit bridges, Swift Package Manager, and project-owned SQLite + FTS5 persistence.
  - **ADR-0004**: App Sandbox disabled for local development and direct-distribution builds.
  - **ADR-0007**: Project-owned native playback backend (`FFmpeg` + `VideoToolbox` + `AVSampleBufferDisplayLayer` + `AVAudioEngine`); `libmpv` is excluded.
  - **ADR-0009**: `libass` (`CoreText` system-font provider) as the single active source-faithful ASS playback renderer.
  - **ADR-0011**: Main-window video-only presentation using AppKit native fullscreen callbacks for playback fullscreen.
  - **ADR-0014**: Single authoritative in-memory `Cue` content store keyed by `CueID`, with `Excerpt` persistence modeled strictly as lightweight relations.

## 4. Database & Domain Store Boundaries

### 4.1 Database Domain Ownership (`CueSeekerCore`)

- Expose narrow domain-specific database interfaces rather than a monolithic god-database object.
- Run schema creation and forward migration exclusively during database bootstrap. Feature readers must never create or migrate production databases.
- Maintain a single serialized write owner for SQLite write transactions; read-heavy feature work uses concurrent WAL reader sessions with non-zero busy timeouts.
- `CueSeekerPlayback` receives resolved subtitle file/segment data, never a SQLite path or connection.

### 4.2 Authoritative Cue & Excerpt Data Flow

- Source `.srt` and `.ass` files remain the source of truth for subtitle content; SQLite is a local index plus durable user state (`Excerpt` lists/relations, `Library` watch/resume history, folder configs, and custom cover overrides).
- Individual `Cue` lines are the canonical product identity across Search, Excerpt, URL deep links, and playback actions. Exact-timestamp ASS `Cue Group` lines are derived context projections that never alter result counts, primary `CueID` identity, selection, or action targets.
- `CueContentStore` holds one shared in-memory `Cue` representation keyed by `CueID`; Workbench and Playback views project over this shared collection without duplicating full result payloads.
- `Library` presentation rows are persisted snapshots materialized during indexing or explicit refresh, hydrated directly at startup without regrouping or resorting subtitle/video joins on the UI path.
- Successful playback suspension for modal presentation flushes pending `Library` playback-history writes immediately so `Recent` and `Library` projections stay current; app termination and main-window close await queued history writes without UI invalidation.

## 5. Four-Layer Native Frontend Architecture (`CueSeekerApp`)

`CueSeekerApp` is structured into four strict layers aligned with `docs/human/design/ui/UI Index.md`:

1. **Layer 1 — Window Input & Modal Barrier Kernel**:
   - Both `CueSeekerWindow` instances (Main Window and independent Settings Window) run an isomorphic input pipeline: a single root `.activeAlways` tracking area on `CueSeekerHostingView`, physical `0.5pt` movement gating (`PointerDisplacementGate`), single-point Leave-then-Enter hover and `AppPointerShape` cursor derivation, timestamped `TooltipDelayGroupState`, and single-owner press capture (`PointerHoverSession`) with zero `NSEvent.pressedMouseButtons` polling.
   - Exposed areas of unfocused CueSeeker windows support hover, tooltips, and `acceptsFirstMouse` single-click actions verified against WindowServer topmost window ownership, yielding global cursor ownership cleanly when external apps are active.
   - Spatial occlusion (such as compact-window `Overlay` `Sidebar`) and modal layer freezing are resolved centrally through `InterfaceLayerRegistry` rather than per-view boolean flags.
   - All `.keyDown`, `performKeyEquivalent`, and normalized `GameController` (DualSense) inputs pass through one window-level barrier: shortcut-recorder priority capture -> synchronous IME `hasMarkedText()` protection -> top-to-bottom active layer routing (`Blocking MenuGate` -> `stackedDialog` -> `dialog` -> `Command Panel` -> `Playback Overlay` -> `Playback Stage / Workbench Page / Settings Category`), peeling active accessibility focus rings before closing layers, exiting batch selection, or exiting fullscreen.

2. **Layer 2 — Self-Contained Headless Interaction Primitives**:
   - **Menus & Popovers**: Unified single-layer and two-level submenu host (`View.workbenchPopover` + `MenuGate` + `MenuPlacement`), supporting viewport-bounded dropdown sizing, initial checked-item centering, submenu safe-triangle hover, and inert secondary-click stability.
   - **Read-Only Text Selection & Editable Inputs**: Per-window isolated read-only `FlowSelection` unifying static page text and normal-mode `SubtitleTable` cells without `firstResponder` hijacking; native AppKit single-line/secure/multiline text inputs with per-window focus/selection retention, precise same-window blur vs. titlebar/scrollbar/right-click retention boundaries, full IME composition isolation, integer `WorkbenchNumberField.DraftState`, and zero SwiftUI `@FocusState` glue.
   - **Scrolling & Hybrid Accessibility Focus**: Shared `WorkbenchScrollView` and `WorkbenchAccessibilityCoordinator` combining mounted leaf `NSView` probes (on-demand geometry snapshot sorting and $O(1)$ old/new ring redraw) with lightweight ordered range descriptors for lazy grids and tens-of-thousands-row virtual tables, gated by viewport-intersection checks on keyboard/controller activation.

3. **Layer 3 — Design-System Standard Components (`C-01` ~ `C-13`)**:
   - Components encapsulate `UI Tokens.md` colors, typography, pressed/selected whitelists, outer focus rings, `24pt` optical ink dialog insets, two-line row baselines, and first-screen cover-ready anti-flash gating so feature pages carry zero pixel-offset patches.

4. **Layer 4 — Declarative Feature Pages & Scoped Domain Stores (`L-01` ~ `L-09`)**:
   - Feature state and single-domain workflows live in domain stores (`SettingsStore`, `IndexingStore`, `WorkbenchLayoutState`, `ExcerptStore`, `LibraryStore`, `SearchStore`, `PlaybackStore`, `TaskQueueStore`, plus scoped dialog/visibility centers).
   - `AppCoordinator` is restricted to thin cross-domain routing (startup wiring, deep links, opening playback across domains, and post-index/rename cross-store reconciliation) and must **never** expose cross-store computed properties to SwiftUI views. Root chrome/dialog/toast hosts subscribe only to narrow visibility or dialog centers so playback ticks, search typing, and sidebar motion never trigger broad tree invalidations.

### 5.1 Virtual Table vs. Playback Cue Reel Separation

- `SubtitleTable` (multi-column grid, dynamic row height `max(48, H_max + 24)` where Cue block `H_max = 24P + 20S + 4G` and text columns `= 20L`, top-row first-visual-line reflow anchor) and `PlaybackSubtitleFocusReel` (single-column timeline across `Current`, `Cue Playlist`, `Command Panel Search`, and `Collage`, visible-glyph first-line marker alignment, centered Focus Anchor with head-first oversized clamping) have distinct geometric contracts. Keep each split internally into stateless measurement, visible drawing, and input/selection wiring without forcing them into a shared virtual-list framework.

### 5.2 Shared Feature Ownership in Playback Surfaces

- `Playback` layers full-window over the live Workbench without destroying Workbench state; window-size-animating transitions (fullscreen and titlebar zoom) serialize via AppKit's actual `animationResizeTime(_:)` rather than guessed delays.
- `Playback Overlay` (`Current`, `Playlist`, `Collage`) and `Command Panel` (`Root`, `Recent Videos`, `Recent Excerpt Lists`, `Search Results`) observe the authoritative `SearchStore`, `LibraryStore`, and `ExcerptStore` directly rather than creating parallel database readers, filter states, or result copies.

## 6. File Access, Remote Protocols & Sandboxing

- App Sandbox is disabled (ADR-0004). Never scan folders the user has not explicitly added.
- Restrict local and remote (`WebDAV`, `SMB`, `FTP`, `NFS`) scanning strictly to supported video files and `.srt`/`.ass` subtitle files. Ignore sidecar fonts, loose images, archives, text files, and embedded media-container font/image attachments.
- Preserve standard macOS file panels without force-killing system helper processes, while avoiding unnecessary QuickLook/Finder helper spawning during launch, search, settings navigation, or playback.

## 7. Native Playback & `libass` Subtitle Architecture

- **Media pipeline**: `FFmpeg` demuxing, `VideoToolbox` hardware decode with `FFmpeg` (`libdav1d` for AV1) software fallback, native display (`AVSampleBufferDisplayLayer` / Metal path), and `AVAudioEngine` output.
- **Session read-ahead & modal scrubbing**: Path-based local and network sources share one session-scoped compressed-packet queue (`0s` startup waterline, `10s` steady target, `64 MB` cap, cleared on close/seek). Active timeline scrubbing suspends session read-ahead and updates video via an isolated keyframe-only scrub path until mouse release commits the final seek.
- **Fullscreen**: Playback fullscreen uses the main window's native AppKit fullscreen lifecycle callbacks while keeping the singleton native render container in place (never creating a second fullscreen `NSWindow` or calling `flushAndRemoveImage` during transitions).
- **Source-faithful ASS rendering**: `libass` uses CoreText system-installed fonts exclusively (never scanning sidecar font folders or container attachments) and runs asynchronously off the click-to-open/seek path. Unchanged static ASS intervals reuse cached cropped layer contents, and `.ass` files `>= 256 KB` precompute complexity-aware render segments (`5–60s` windows keyed by algorithm version and file fingerprint) during indexing.

## 8. Diagnostics, Credentials & Dependencies

- **Diagnostics**: Structured daily logs live under `~/Library/Application Support/CueSeeker/logs/{debug,release}/` via `AppLogger`, with `200ms` active run-loop stall detection (`DebugInteractionLatencyProbe`) gated behind `AppDiagnosticTelemetryCollectionMode.current` (Debug by default). Never store logs inside user media folders, and never re-introduce `CUESEEKER_PERF*` flags, view render counters, or automatic `/usr/bin/sample` spawns.
- **Credentials**: Never write passwords, tokens, or auth headers to plain-text files, Git-tracked files, or logs; store remote folder credentials in macOS Keychain.
- **Dependencies & ADRs**: Introduce third-party or bundled native dependencies conservatively with explicit license and signing review (`docs/engineering/09_macos_media_runtime_and_packaging.md`). Any playback backend swap, sandboxing activation, destructive schema change, remote sync service, or minimum macOS version bump requires an ADR before implementation.
