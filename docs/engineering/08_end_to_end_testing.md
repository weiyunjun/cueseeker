# End-to-End Testing & Debug Controller Protocol

Status: Active

## 1. Purpose & Execution Boundary

This document defines the opt-in Debug in-app E2E controller contract (`--cueseeker-debug-e2e`), the Debug task-start delay switch (`CUESEEKER_DEBUG_TASK_DELAY_SECONDS`) for manual edge-case acceptance, and the human log-handoff protocol for runtime-sensitive investigations.

**Collaboration boundary**: By default, end-to-end UI and playback verification is performed by the human owner. Unless explicitly instructed by the user in the current turn, the AI must **never** launch GUI windows, invoke screen capture, or drive desktop/in-app E2E sessions autonomously. If a task genuinely requires extending automated E2E coverage, stop and point it out to the user first.

## 2. Debug In-App UI Controller (`--cueseeker-debug-e2e`)

Compiled exclusively in `DEBUG` builds and inert during normal launches, the controller starts only when launched from a PTY with `--cueseeker-debug-e2e` (macOS 14+; macOS 14.4+ uses current-process `ScreenCaptureKit` capture without Screen Recording prompts):

```bash
cd apps/macos-native
swift run CueSeeker --cueseeker-debug-e2e
```

### 2.1 Scene Coordinate & `sceneID` Contract

1. Wait for the startup record:
   ```text
   CUESEEKER_E2E {"artifactDirectory":"...","sceneID":"...-0","status":"ready","windows":[...]}
   ```
2. Coordinates use logical points relative to `(0, 0)` at the upper-left corner of the union of all visible CueSeeker windows (`order: 0` is frontmost; all windows must reside on one display). Every response includes `pointerVisible` (`false` while the playback page hides the OS cursor).
3. Every mutating command requires the latest `sceneID` and returns a fresh `sceneID`; stale `sceneID`s, out-of-bounds points, or layout mismatches fail without posting events. Never use screenshots to locate controls or recalculate coordinates.

### 2.2 Supported JSON-Line Commands

```json
{"action":"inspect"}
{"action":"capture","name":"after-known-click"}
{"action":"click","x":80,"y":155,"sceneID":"current-scene-id"}
{"action":"rightClick","x":80,"y":155,"sceneID":"current-scene-id"}
{"action":"mouseMove","x":80,"y":155,"sceneID":"current-scene-id"}
{"action":"mouseDown","x":80,"y":155,"sceneID":"current-scene-id"}
{"action":"mouseDrag","x":240,"y":155,"sceneID":"current-scene-id"}
{"action":"mouseUp","x":240,"y":155,"sceneID":"current-scene-id"}
{"action":"scroll","x":80,"y":420,"deltaY":-3,"sceneID":"current-scene-id"}
{"action":"keyPress","key":"enter","modifiers":[],"sceneID":"current-scene-id"}
{"action":"setWidth","width":1100,"sceneID":"current-scene-id"}
```

- **`inspect` / `capture`**: `inspect` returns scene metadata without writing an image; `capture` verifies `ScreenCaptureKit` resolved every visible CueSeeker window and writes the WindowServer-composed PNG under `artifactDirectory` (never falling back to view reconstruction or external screenshot tools).
- **`click` / `rightClick`**: Resolves the frontmost CueSeeker window at `(x, y)` and posts an AppKit mouse down/up pair with normal window activation.
- **`mouseDown` / `mouseDrag` / `mouseUp`**: Posts a separable left-drag sequence (`mouseDown` activates; `mouseDrag`/`mouseUp` do not reorder windows; out-of-order steps fail with `invalidDragSequence`).
- **`mouseMove`**: Posts an AppKit `mouseMoved` event without moving the hardware cursor (note: views relying on real OS cursor position rather than event-location hit testing remain manual hover checks).
- **`scroll`**: Posts one discrete line-based AppKit scroll-wheel event (`deltaY > 0` up, `deltaY < 0` down).
- **`keyPress`**: Posts a non-repeating key-down/key-up pair (`letters`, `digits`, `enter`, `escape`, `tab`, `space`, arrow keys; modifiers `command`, `option`, `control`, `shift`, `function`) to the active CueSeeker key window without posting system-wide events.
- **`setWidth`**: Resizes the main window width within AppKit min/max bounds and returns effective `windowWidth`.

## 3. Debug Task-Start Delay for Manual Edge-Case Acceptance (`CUESEEKER_DEBUG_TASK_DELAY_SECONDS`)

Compiled exclusively in `DEBUG` builds and omitted from `Release` binaries, setting `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` to a finite positive number of seconds holds every started `TaskQueueStore` task (`Add Folder`, `Index All`, `Index`, `Remove Folder`, `Export to Anki`, `Rename Files`, and `Rename Folder`) in `In Progress` before executing its work so concurrent UI interactions, cancellations, and route-invalidation edge cases can be verified manually:

```bash
cd apps/macos-native && CUESEEKER_DEBUG_TASK_DELAY_SECONDS=15 swift run CueSeeker
```

Unset, zero, negative, non-numeric, or non-finite values add zero delay. Cancelling a removable task during the delay aborts immediately without running the task body or repeating the delay during rollback, and pre-start refusals fail immediately without waiting.

## 4. Manual Log Handoff & Standing Runtime Checks

When user-run runtime log evidence is needed during debugging or performance validation:

1. **Daily `AppLogger` slice**: Specify exact reproduction steps and ask the user for the timestamped slice from `~/Library/Application Support/CueSeeker/logs/{debug,release}/cueseeker-YYYY-MM-DD.log` covering the start action through `2s` after completion (checking for unexpected errors or `Main thread stall detected` `>= 200ms` entries). Avoid noisy system-wide `log stream` dumps.
2. **Search workflow gate**: After `SearchBench --headless-cold` (`docs/engineering/06_testing_rules.md` Section 4) passes, validate visible Search responsiveness in order across `大丈夫` (no scroll, open first Cue) -> `今日` (3 viewport scrolls, open Cue) -> `の` (6 viewport scrolls, verify smooth paging, exact counts, and zero stale rows).
3. **Dock window list**: Verify Dock icon right-click lists `CueSeeker` (across both Workbench and Playback states) plus `Settings` only while the Settings window is open, with the checkmark tracking the current key window.
